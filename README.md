# st0x.deploy

Deployment and extension contracts for
[rain.vats](https://github.com/rainlanguage/rain.vats) that are domain-specific
for st0x. Implements RWA tokenization with receipt vaults wrapped in
ERC4626-compatible vaults for DeFi integration.

## Prerequisites

- [Nix](https://nixos.org/) (provides Foundry and all dependencies)

## Getting Started

```shell
nix develop
forge build
forge test
```

Fork tests require `RPC_URL_BASE_FORK` in `.env`.

## Architecture

```
                      ┌──────────────────────────────────────┐
                      │         StoxUnifiedDeployer          │
                      │  (atomically deploys vault + wrap)   │
                      └─────────────┬────────────────────────┘
                                    │ deploys pair
                ┌───────────────────┴───────────────────┐
                ▼                                       ▼
┌──────────────────────────┐          ┌──────────────────────────────┐
│    StoxReceiptVault      │          │   StoxWrappedTokenVault      │
│ (OffchainAssetReceipt    │◄─────────│   (ERC4626 wrapper)          │
│  Vault + rebase)         │ wraps    │   captures rebases in price  │
└──────────┬───────────────┘          └──────────────────────────────┘
           │ issues                           ▲
           ▼                                  │ beacon proxy
┌──────────────────────────┐   ┌──────────────────────────────┐
│      StoxReceipt         │   │ StoxWrappedTokenVaultBeacon   │
│  (ERC1155 + rebase)      │   │ (UpgradeableBeacon)           │
└──────────────────────────┘   └──────────────────────────────┘
           │
           │ delegatecall
           ▼
┌──────────────────────────┐
│ StoxCorporateActionsFacet│
│ (diamond facet)          │
│ ICorporateActionsV1      │
└──────────────────────────┘
           │ (facet + concrete contracts use)
┌──────────┴─────────────────────────────────────────────┐
│                    src/lib/                             │
│  Corporate-actions core                                 │
│    LibCorporateAction     — linked list + storage       │
│    LibCorporateActionNode — traversal with filters      │
│    LibStockSplit          — validation + decode         │
│                                                         │
│  Rebase math / migration                                │
│    LibRebase              — share-side lazy migration   │
│    LibReceiptRebase       — receipt-side lazy migration │
│    LibRebaseMath          — shared multiplier primitive │
│    LibTotalSupply         — per-cursor pot accounting   │
│                                                         │
│  Namespaced storage access                              │
│    LibERC20Storage        — OZ ERC20 slot access        │
│    LibERC1155Storage      — OZ ERC1155 slot access      │
│    LibCorporateActionReceipt — receipt cursor storage   │
│    LibStoxTokenConfig     — listing facts from init     │
│    LibInitializableStorage — OZ Initializable slot      │
│                                                         │
│  Production deploy constants                            │
│    LibProdDeployV1 / V2 / V2BaseOverrides / V3          │
│    LibProdTokensBase                                    │
└────────────────────────────────────────────────────────┘
```

### Token Topology (per deposit)

| Contract                | Standard | Purpose                                  |
| ----------------------- | -------- | ---------------------------------------- |
| `StoxReceipt`           | ERC-1155 | Proof of deposit, receipt-id granularity |
| `StoxReceiptVault`      | ERC-20   | Fungible vault shares, rebase-aware      |
| `StoxWrappedTokenVault` | ERC-4626 | Wraps shares, captures rebases in price  |

### Corporate Actions

The corporate actions system adds stock split support via a diamond facet that
is delegatecalled by the vault. Key design choices:

- **No stored status** — an action is complete when
  `effectiveTime <= block.timestamp`
- **Lazy migration** — balances rasterize on first interaction after a split
- **Sequential precision** — each multiplier truncates independently (no
  cumulative product)
- **Per-cursor pots** — `totalSupply` improves precision as accounts migrate

See `ICorporateActionsV1` NatSpec for the full external API and integrator
guidance, and `docs/GLOSSARY.md` for domain terms.

### Mint weighting

`ST0xOrchestrator` charges its mint-cap buckets with the value a Rainlang
weighting puts on each mint, evaluated over the signed context the minter
supplies. Governance installs the weighting with `setMintWeighting`; the
orchestrator holds no opinion on what it is.

## Operational scripts

Scripts under `script/` that produce off-chain artifacts (Safe Tx Builder JSON,
signer briefs) live alongside the deploy contracts but are run manually rather
than as part of CI deploys. Each runs a full on-chain pre-flight, simulates the
post-state, emits the artifact, and logs the canonical hash that signers must
verify.

### Worked example: the multisig threshold migration

`script/20260619-migrate-multisig-threshold.s.sol` bumps the
`STOX_TOKEN_OWNER_SAFE` threshold from 1-of-4 to 3-of-4 against the current
4-owner roster. The script's pre-flight asserts, in one call into
`LibSafeInvariants.assertAllChecks`, the pinned Safe v1.4.1 proxy codehash,
singleton + bytecode, version, absence of modules and guard, fallback handler,
uniform `owner()` across every production receipt vault returned by
`LibTokenOwnership.productionReceiptVaults()` (13 vaults), the expected owner
set, and the expected pre-migration threshold (`= 1`). Only after that bundle
passes does it simulate `changeThreshold(3)` via `vm.prank`, re-run the same
bundle against the post-state with the new threshold argument, and emit the Tx
Builder JSON.

The migration is applied on Base and recorded under
`LibStoxMigrations.MULTISIG_THRESHOLD`, so `run()` reverts
`MultisigThresholdAlreadyApplied()`. The script stays as the migration's record.

Verify a Tx Builder JSON artifact against the live Safe:

```shell
BASE_RPC_URL=https://base-rpc.publicnode.com \
  forge script script/20260619-migrate-multisig-threshold.s.sol \
  --rpc-url base \
  --sig 'verify(string)' \
  out/safe-threshold-migration.json
```

A successful `verify` exits silently. Any pre-flight or artifact-mismatch
failure surfaces a typed error (`SafeThresholdMismatch`,
`ReceiptVaultOwnerMismatch`, `VerifyMismatch`, etc.) that pinpoints the drift.

### Receipt vault V3 upgrade

The receipt vault beacon points at the V3 implementation (corporate actions).
The beacon is owned by the governance timelock, so any further upgrade is a
timelock operation (`docs/TIMELOCK.md`).

The post-upgrade behaviour of live tokens is verified by the shadow-fork suite
`test/src/concrete/upgrade/V3UpgradeShadowFork.t.sol`, which applies the upgrade
to a Base head fork and exercises corporate-action fallback routing,
backwards-compatible reads, authoriser and receipt wiring, and certification
against a real on-chain receipt vault.

### Pending migrations in one Safe transaction

`script/ProposePendingBundles.sol` combines every migration a chain has still to
record into the fewest Safe transactions that fit the chain's gas limit, so the
owners sign once per transaction instead of once per migration. Actions →
`manual-propose-pending-bundles` runs it for one network or `all`.

With `propose` checked, the workflow also proposes the verified transactions to
each chain's Safe from the `safe-proposer` environment.

Right after, its `declare` job adds the transactions of every chain whose
proposal succeeded to `planned-safe-txs.json`
(`script/declare-planned-safe-txs.sh`) and opens a pull request to `main`, so
the S01 admin-events exporter treats their executions as planned. The pull
request names any declaration it replaces at the same nonce. GitHub starts no
workflow on a push or pull request a run's token makes: push a commit to its
branch from your own account to run CI, which checks every hash. Owners sign the
proposals at any time, and execute only after that pull request merged and the
exporter publishes `admin_planned_safe_tx` for each transaction. The repository
setting "Allow GitHub Actions to create and approve pull requests" must be on.
If `declare` fails, rerun it with "Re-run failed jobs", or run
`script/declare-planned-safe-txs.sh planned-safe-txs.json <summary.json>...` on
the run's `pending-bundles-<network>` artifacts and open the pull request by
hand.

One-time setup, before the first run with `propose` checked:

- the `safe-proposer` environment, restricted to `main` with required reviewers
  and "Prevent self-reviews" on, holding `SAFE_PROPOSER_PRIVATE_KEY` (the
  proposer key) and `SAFE_API_KEY` (a key from https://developer.safe.global);
- on each chain's Safe, an owner adds the proposer key's address as a proposer
  in the Safe web app (Settings → Setup → Proposers). Safe's documentation of
  the Queue Service's `delegates` endpoint describes the same registration
  through its API;
- the `author` and `verify` jobs read the queue without a key unless the
  repository secret `SAFE_API_READ_KEY` is set. The first dry run confirms the
  Safe services answer keyless reads from the CI runners. If it fails with
  "Keyless read refused or rate-limited by the Safe Queue Service", add a
  read-only Safe API key, not the one in `safe-proposer`, as the repository
  secret `SAFE_API_READ_KEY`: both jobs pass it to `script/safe-queue.sh` as
  `SAFE_API_KEY`, which the script sends to the Safe Queue Service. A run by
  hand sets `SAFE_API_KEY` itself.

## License

LicenseRef-DCL-1.0 (DecentraLicense). REUSE-compliant.
