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

### Declaring a Safe transaction before it is proposed

`planned-safe-txs.json` lists the token-owner Safe transactions the owners
intend to execute. The S01 admin-events exporter reads it from `main` and treats
an execution whose `safeTxHash` it lists as planned: the changes that
transaction makes send a notice instead of a page.

1. Dispatch the script's dry run. Its log prints `Nonce:` and
   `Bundle SafeTxHash:`: the entry's `nonce` and `safeTxHash`. The dry run
   replays the Safe's queue first, so the nonce is the one the transaction
   executes at. The Transaction Builder JSON lists the calls of the bundle:
   - One call: declare that call, with `operation` 0.
   - Two or more calls: the Safe executes one DELEGATECALL to MultiSendCallOnly
     v1.4.1 (`LibSafeTx.bundleTx`). Declare `to`
     `0x9641d764fc13c8B624c04430C7356C1C7C8102e2`, `value` `"0"`, `operation` 1,
     and `data` the `multiSend(bytes)` call over the packed calls (for each
     call: operation, `to`, `value`, data length, data), as
     `LibSafeTx.encodeMultiSend` builds it. A wrong encoding fails step 2
     against the logged hash.
2. In a PR, add it to `transactions` with exactly these keys, each once:
   `chainId`, `safe`, `nonce`, `to`, `value`, `data`, `operation` and
   `safeTxHash`. `chainId`, `nonce` and `operation` are JSON numbers, `value` is
   a decimal string, `data` and `safeTxHash` are lower-case hex, and addresses
   are checksummed. The gas and refund fields are zero, as the Transaction
   Builder proposes them. `test/PlannedSafeTxs.t.sol` fails unless the file is
   in that form, the Safe v1.4.1 code computes that `safeTxHash` from those
   fields at that Safe and chain, the Safe is the chain's token-owner Safe, no
   other entry takes the same nonce on that chain, a DELEGATECALL goes only to
   MultiSendCallOnly v1.4.1 with a `multiSend` payload of whole packed calls,
   and no call to the Safe itself adds a module or a guard, removes a module,
   changes the fallback handler or calls `setup`.
3. Merge, and wait until the exporter publishes `admin_planned_safe_tx` for the
   entry. It reads `main` through GitHub's raw file cache, so this can take
   about 15 minutes.
4. Propose, sign and execute: an owner sends `execTransaction` to the Safe
   directly.

The execution still pages as an unplanned admin change when any of these is
true:

- It runs before step 3, or its fields differ from the entry.
- It is sent through another contract or a relayer that calls the Safe, not as a
  direct `execTransaction` call.
- One of the signatures the Safe checks is not from an owner pinned in
  `expected-state.json`.
- It adds an owner who is not pinned there yet. For an owner addition, pin the
  new owner on `main` first, as for any planned owner change.
- The exporter cannot read the file for more than twice its read interval.

Entries stay in the file after execution. Only one transaction per chain and
nonce can be declared:

- If the nonce moves before execution (another transaction executes first),
  replace the entry's `nonce` and `safeTxHash` in a PR, and wait for step 3
  again.
- To abandon a declaration, remove its entry in a PR, and wait until
  `admin_planned_safe_tx` no longer shows it. If owners already signed it,
  anyone can still execute it at its nonce: consume that nonce with a rejection
  (a transaction to the Safe with no data and value 0), declared the same way.
- When a declared transaction is replaced or rejected at its nonce, the PR that
  declares the replacement removes its entry.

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
