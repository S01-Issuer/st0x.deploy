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

### Authoring several migrations at once

Each migration's pre-flight checks that the root line's head is the migration
before it. So, one at a time, the next bundle can be authored only after the
previous one has executed. `script/20261213-author-migration-chain.s.sol`
removes that wait. It authors every pending migration in one run, so the signers
can sign all of them in one sitting.

On a fork of the chain, after any queued Safe transactions, it takes the
migration that follows the head and runs that script's own `run()`. Then it
applies that bundle to the fork as the Safe and goes on to the next migration.
Each bundle is hashed at the Safe nonce it will execute at: the live nonce, then
the next nonce, and so on. The chain stops at the first migration that cannot be
simulated ahead of time. Two examples are a timelock execute whose delay has not
passed and a binding the registry root has not allowed yet. Everything before
the stop is still written.

Dispatch `Actions → run-script` with `script = 20261213-author-migration-chain`,
`sig = run()`, once per network. The run uploads:

- `<NN>-<script>-<chainId>-nonce<N>.json`, one Safe Transaction Builder JSON per
  migration. `NN` is its place in the chain and `N` is its Safe nonce.
- `migration-chain-<chainId>.json`, the summary. It gives each artifact's
  script, nonce, `safeTxHash` and whether it is only the record. It also gives
  the migration the chain stopped at and its revert data.

The log prints the same list, marks each bundle record-only or acting, and names
the stop. Propose the artifacts in order at the nonces in their names. You can
propose only the first few and leave the rest.

Signatures cannot be withdrawn. So if an artifact fails on chain after later
artifacts have signatures, do not author new bundles at its nonce. First use up
that nonce with a Safe rejection transaction. Then the proposer deletes the old
proposals at the later nonces in Safe{Wallet} or through the Safe Transaction
Service, before any new artifact is proposed: the run executes the queue first,
an old proposal would revert it, and two proposals at one nonce make the queue
fail its checks. Then run the chain again from the next nonce. To author before
the deletion is done, run it locally with `SAFE_QUEUE` unset. Each old signed
artifact meets a head other than its `onto`, and the registry refuses it.

To check all the artifacts before signing, put them and the summary in a
directory under `out/` (Foundry reads files only there) and run:

```shell
BASE_RPC_URL=<rpc> SAFE_QUEUE=<queue file> forge script \
  script/20261213-author-migration-chain.s.sol \
  --rpc-url base \
  --sig 'verify(string)' \
  out/<dir>/migration-chain-8453.json
```

`SAFE_QUEUE` is optional. It is the Safe's queue as the run-script workflow
fetches it. A queued transaction below the first pending artifact executes on
the fork first. A queued transaction at an artifact's nonce must be that
artifact: `verify` hashes its fields and requires that hash to equal both the
queue's `safeTxHash` and the summary's, so it also checks the proposals the
signers see. Every queued transaction must run without gaps from the live nonce
and hash to its `safeTxHash`, or `verify` reverts; those after the last artifact
are not executed or compared. A `SAFE_QUEUE` that names no file reverts.
Artifacts whose nonce the live Safe has passed are skipped, but only if the live
chain records their migrations. If it does not, something else took the nonce,
and `verify` reverts.

`verify` replays the remaining artifacts in order on a fork. Each artifact is
checked by its own script's `verify(string)` against the state the earlier ones
leave. Once the artifacts before artifact k have executed on chain, artifact k
also passes its own script's `verify(string)` against the live chain, as any
single-script artifact does. To stop after a given migration, run
`--sig 'runThrough(string)' <script name>` locally.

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

## License

LicenseRef-DCL-1.0 (DecentraLicense). REUSE-compliant.
