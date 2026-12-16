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

Use it when a chain has several pending migrations, or one, that the owners can
sign together. Use `run-script` for one script you want to author, sign or
execute on its own, for example one that waits for a timelock. A per-script
proposal already queued is executed on the fork first and is not authored again.
The other way round holds only while the chain's Safe Transaction Service lists
the combined proposal: a per-script run reads the queue from that service, this
tool from the Safe Queue Service, and the two do not copy every proposal. A
per-script run that sees the combined proposal refuses a migration it holds, as
the line has moved past it; one that does not see it authors that migration
again at the same nonce. Until both read the queue the same way, do not use
`run-script` on a chain while a combined proposal is queued there.

A migration is pending on a chain when it is on the root line after the head the
chain's registry answers once the Safe's queued transactions have executed on
the fork. Every queued bundle ends in its record, so a migration that is
recorded or already queued is never authored again, and a run with nothing new
authors nothing. The run:

1. reads the Safe's queue with `script/safe-queue.sh` from the Safe Queue
   Service, the queue the Safe web app shows, and refuses unless it is one
   transaction per nonce from the Safe's nonce without a gap, and unless every
   transaction the chain's Safe Transaction Service lists from that nonce is in
   it (the Transaction Service can miss proposals made through the Queue
   Service, but one only it holds can still be executed);
2. executes the queue on a head fork and checks the Safe's owners and threshold
   on their pin, then runs each pending script's own `run()` in line order. It
   keeps the Safe transaction each `run()` executes, returns the fork to the
   state before that `run()` and executes only that transaction, so each script
   sees exactly what the chain will see after the bundles before it, and its
   pre-flight and post-state checks hold as when it is run alone;
3. executes the captured bundles again from the same state as consecutive
   `MultiSendCallOnly` transactions from the Safe's next free nonce, the
   encoding the Transaction Builder uses, and requires every migration recorded,
   the line at the last one, the nonce past the last transaction and the Safe's
   owners and threshold on their pin;
4. writes `out/pending-bundles/<chain id>/part-<k>.json` (Safe Transaction
   Builder JSON) and `summary.json` (Safe, nonces, `safeTxHash`es, migrations in
   each transaction, gas estimates, the queue it was authored on, the commit).

A script whose pre-flight refuses with a custom error, before its Safe
transaction executes, stops authoring there: the scripts before it are still
combined, and the summary and a run warning say "Stopped at" with the script and
its decoded error. A stop at the first pending script authors nothing for that
chain. Any other failure, such as a post-state that does not hold, a Panic, a
reason string or no revert data, is a broken migration: the chain fails and
nothing is authored for it.

A transaction takes the next script's bundle only while the gas estimate of the
two together fits the budget: 90% of the least of the EIP-7825 cap (16,777,216),
the chain's block gas limit and, on HyperEVM only, its small blocks' 3,000,000.
The estimate errs high on the gas the transaction uses; the 10% left covers the
gas limit it needs above that. The fork runs a chain's queue and every
transaction in one forge transaction while recording state diffs, where on chain
each transaction starts cold and clean. The fork may charge any access warm, so
every account and slot is charged its cold access on top. A slot an earlier
execution in the run wrote is dirty on the fork, so a slot the transaction
changes after that is charged the full cost of its first write on chain (20,000
from zero, 2,900 otherwise) less the 100 the fork charged; a slot the
transaction writes first was charged in full by the fork and gets nothing on
top. Every signature is charged as ECDSA, and the calldata at the greater of its
cost and its EIP-7623 floor. When a chain's pending bundles do not fit one
transaction they are split between scripts, never inside one, into transactions
at consecutive nonces. A transaction also takes the next bundle only while its
data stays within 64 KiB, half of what the Safe Queue Service takes for one
proposal. A single script's bundle over the budget or the data limit fails the
chain.

The run uploads the artifact `pending-bundles-<network>` and lists, per chain,
the commit it ran on, each transaction's nonce, `safeTxHash`, gas estimate and
migrations, with a link to the Safe's queue. It proposes nothing: each part is
Safe Transaction Builder JSON, which an owner can load into the Safe web app.

Signers check every part before executing the first: once the first executes,
`verify` no longer matches the later parts. Download the artifact, unzip it into
`out/pending-bundles/`, check out the commit the run page shows, then

```shell
nix develop
forge build script
export ZEROG_RPC_URL=https://evmrpc.0g.ai
DIR=out/pending-bundles/16661   # the chain id
script/safe-queue.sh zerog "$(jq -r .safe "$DIR/summary.json")" out/safe-queue.json
SAFE_QUEUE=out/safe-queue.json forge script script/ProposePendingBundles.sol \
  --rpc-url zerog \
  --sig 'verify(string)' "$DIR"
```

`verify` replays the queue below the first proposal, re-authors every pending
migration from the scripts at this commit against the live chain, rebuilds the
transactions as the summary groups them, and refuses any difference from the
JSON, the summary, or a queued transaction at a proposal's nonce. The hashes the
scripts log between the `PER-SCRIPT AUTHORING` banners are intermediate: do not
sign them. Compare the device with the `SIGN THIS: nonce N, SafeTxHash 0x…`
lines at the end. A local dry run is the same command without `--sig` and the
directory; it rewrites `$DIR`, so unzip the artifact again before `verify`.
`verify` and a dry run rewrite each pending script's own artifact under `out/`.

When the run refuses:

- two proposals at one nonce: whoever the Safe app names as the unwanted one's
  proposer deletes it there ("Delete from the queue"), or the delegate that
  proposed it deletes it through the Queue Service's API, or the owners execute
  one transaction at that nonce, which takes every other one at it out of the
  queue. Rejecting in the Safe app does not remove it: it proposes one more
  transaction at that nonce, which removes the others only once executed;
- a queued transaction sets `safeTxGas`, `baseGas`, `gasPrice`, `gasToken` or
  `refundReceiver`: the queue is replayed with them at zero, so execute or
  delete it first;
- a script refuses ("Stopped at"): rerun once its condition clears, for example
  once its timelock batch is ready;
- the Safe Transaction Service lists a transaction the Queue Service does not:
  rerun in a minute, as each service copies the other's writes within seconds.
  If it stays, its proposer deletes it from the Transaction Service, or the
  owners execute a transaction at its nonce.

A new migration script needs nothing to join the combiner: it is a
`SafeBundleScript` declared on the root line, whose `run()` executes its bundle
through the Safe and returns that transaction's `safeTxHash`.
`ProposePendingBundlesTest` holds every migration after the V5 backfill to that
shape. The combiner keeps the first Safe transaction `run()` executes and
discards anything else `run()` leaves on the fork.

The `author` job reads the queue without a key unless the repository secret
`SAFE_API_READ_KEY` is set. The first run confirms the Safe services answer
keyless reads from the CI runners. If it fails with "Keyless read refused or
rate-limited by the Safe Queue Service", add a read-only Safe API key (from
https://developer.safe.global) as the repository secret `SAFE_API_READ_KEY`: the
job passes it to `script/safe-queue.sh` as `SAFE_API_KEY`, which the script
sends to the Safe Queue Service. A run by hand sets `SAFE_API_KEY` itself.

## License

LicenseRef-DCL-1.0 (DecentraLicense). REUSE-compliant.
