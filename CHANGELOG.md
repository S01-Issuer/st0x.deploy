# Changelog

## Deploy requires the governance timelock (RAI-4173)

### Token config and deploy

- **`Deploy.preDeployCheck` refuses a token suite unless the bound receipt
  beacon serves `LibProdDeployCurrent`'s implementation and code and is owned by
  the governance timelock** (`LibBeaconInvariants.assertBeaconInvariants`:
  `BeaconOwnerMismatch`, `BeaconImplementationMismatch`, `BeaconNotDeployed`,
  `BeaconCodehashMismatch`, `BeaconImplNotDeployed`). **It refuses a wrapper
  suite unless the bound wrapper beacon serves `LibProdDeployCurrent`'s
  implementation and is owned by the governance timelock, and the governance
  timelock is in its pinned state** (`BeaconOwnerMismatch`,
  `BeaconImplementationMismatch`, `BeaconImplNotDeployed`). The wrapper beacon
  is a suite dependency, so the broadcaster's dependency check
  (`MissingDependency`, `DependencyChanged`) refuses it with no code or other
  code before the pre-flight runs; the receipt beacon is not, so the pre-flight
  checks its code itself.
- **`Deploy.preDeployCheck` refuses a beacon or token suite unless the
  governance timelock that owns them is in its pinned state**
  (`LibTimelockInvariants.assertTimelockState` with the chain's Safe as
  proposer, so `TimelockNotDeployed`, `TimelockCodehashMismatch`,
  `TimelockMissingRole` and the other `LibTimelockController` errors). It runs
  after the binding checks. `stox-orchestrator-beacon` now goes through the
  beacon branch too, so it is refused unless the beacon initial owner binding is
  `STOX_GOVERNANCE_TIMELOCK` (`NameNotRegistered` when unbound,
  `BeaconInitialOwnerMismatch` when bound to another address); before, it had no
  check.
- **`Deploy.preDeployCheck` refuses a token suite unless the bound vault beacon
  is owned by the governance timelock and serves
  `LibProdDeployCurrent.STOX_RECEIPT_VAULT` and its code**
  (`LibBeaconInvariants.assertBeaconInvariants`: `BeaconOwnerMismatch`,
  `BeaconImplementationMismatch`, `BeaconImplNotDeployed`), because a token's
  address commits to the beacon name, not the implementation. The vault beacon
  is a suite dependency, so the broadcaster's dependency check refuses it with
  no code or other code first.

## Registry-config tokens (rain.vats 0.2.9)

### StoxReceiptVault

- **Built on rain.vats 0.2.9's abstract `OffchainAssetReceiptVault`.** It
  initializes from the ConfigRegistry and makes its receipt as a V6 registry
  beacon proxy, so a token has the same address on every chain. The beacon-set
  deployers are removed; tokens are V6 `registryBeaconProxy`s.
- **`optimizer_runs` lowered 1666 → 200 to fit EIP-170.** At 200 runs the
  runtime is 24,418 bytes (158 spare). As with every optimizer change, this
  moves every candidate Zoltu address; the candidate pins are regenerated.
- **`optimizer_runs` lowered 195 → 183 to fit the `StoxTokenConfigV1`
  `initialize` override under EIP-170.** Measured with the override applied:
  `runs=195` → 24,680 (over by 104); `runs=188` → 24,632; `runs=184` → 24,632
  (over by 56); `runs=183` → 24,479 (**97 spare**); `runs=182` → 24,479;
  `runs=180` → 24,479; `runs=150` → 24,302. Sharing one internal delegatecall
  function between `fallback` and `initialize` was measured and rejected: 24,733
  at 195 runs, larger than the inline form. As with every optimizer change, this
  moves every candidate Zoltu address; the candidate pins are regenerated.

### Token init data (`StoxTokenConfigV1`)

- **Tokens initialize from the listing facts.** Init data is
  `abi.encode(STOX_TOKEN_CONFIG_V1_TAG, StoxTokenConfigV1)`: the token's
  starting asset id (`AssetId`: an `AssetIdKind`, only `ISIN`, and the id),
  ticker and name, the region, the ConfigRegistry authority, RBAC and
  receipt-beacon names, and opaque metadata. `StoxReceiptVault.initialize`
  delegatecalls the facet's `initializeStoxToken`, which refuses
  `InvalidStoxTokenConfigTag`, `NonCanonicalStoxTokenConfig`,
  `MalformedAssetId`, `MalformedListingTicker`, `MalformedListingName` and
  `StoxTokenAlreadyInitialized`, stores the listing facts at
  `rain.storage.stox-token-config.1`, emits `StoxTokenInitialized` and passes
  rain-vats the V3 config named `listingName + " (ST0x)"` /
  `"t" + listingTicker`.
- **rain-vats V3 init data is refused** (`InvalidStoxTokenConfigTag`).
- **The token salt is zero.** The clone factory's effective salt already hashes
  the init data, so each token's address is unique to its config.
- **`underlyingTicker()` / `underlyingName()` / `assetId()` fall back to the
  listing ticker, name and asset id** until `setUnderlying` runs, so the wrapper
  reports `listingTicker + "s"` and the vault's name from init. Vaults
  initialized before this read empty until set.
- **Expected state marks a token at its suite address `Listed`**
  (`LibTokenMetadata`): the listing-derived names and symbols above. Tokens
  deployed earlier keep their initialized `TokenConfig.name` / `symbol`.
- **`IStoxAssetIdV1.assetId()` is the underlying ISIN**, resolved in the same
  read as `underlyingSymbol()` / `underlyingName()`, through the vault's
  fallback (`StoxCorporateActionsFacet`).
- **`StoxReceiptVault.initialize` refuses
  `CorporateActionsFacetNotDeployed(facet)` when the pinned facet has no code**,
  instead of failing the decode with no reason.

### StoxReceipt

- **`uri` names "the underlying off-chain asset".** The vault's `asset()` is
  `address(0)`, so the inherited symbol read reverted, and with it `uri`, which
  the vault checks at `initialize`.

### Underlying ticker and name

- **`IStoxUnderlyingV2`: each receipt vault stores its underlying ticker, name
  and ISIN.** `StoxCorporateActionsFacet` implements `underlyingTicker()`,
  `underlyingName()` and `setUnderlying(ticker, name, isin)`, with the values
  and the `block.timestamp` of the set in a new ERC-7201 namespace
  `rain.storage.underlying.1` (`LibSecurity`). The setter is
  `onlyOwner`-equivalent (it checks the vault's `owner()`, so on live chains it
  goes through the governance timelock), refuses values that fail init's listing
  rules (`LibSecurity.tickerWellFormed` / `nameWellFormed` / `isinWellFormed`)
  with `MalformedUnderlyingTicker` / `MalformedUnderlyingName` /
  `MalformedUnderlyingIsin`, emits `UnderlyingSet` with the getters' old values
  and the new ones, and can be called again when a listing is renamed.
  `IStoxUnderlyingV1` and its two-argument `setUnderlying` are deprecated and
  not implemented.
- **Token metadata is built from those values.** Once set, `StoxReceiptVault`
  reports `symbol() = "t" + ticker` and `name() = name + " (ST0x)"`, and
  `StoxWrappedTokenVault` reports `symbol() = ticker + "s"` and the vault's
  `name()` — e.g. `tNVDA` / `NVDAs`, both named `NVIDIA Corporation (ST0x)`. The
  suffix is the single constant `ST0X_NAME_SUFFIX`. While unset, the vault
  reports the name and symbol it was initialized with and the wrapper
  `"Wrapped " + name` / `"w" + symbol`, so nothing changes on chain until the
  values are set. A vault initialized with `StoxTokenConfigV1` (below) is named
  from its listing at init instead.
- **The wrapper does not revert because of its asset's underlying getters.** It
  reads the underlying values with a `staticcall` and falls back to the asset's
  ERC-20 metadata if the call fails, returns data that is not a well-formed
  `string`, or returns an empty value, so assets that are not ST0x receipt
  vaults still wrap. The asset's own `name()` / `symbol()` are called directly,
  as before, and a revert there still reverts the wrapper's view.
- **`setUnderlying` writes the vault's ERC-20 name and symbol once.** Besides
  the underlying values, it writes `"t" + ticker` and `name + " (ST0x)"` into
  OZ's own `ERC20Storage` (`LibERC20Storage.getStorage`), so the vault keeps
  OZ's plain storage-reading `symbol()` / `name()` and reading them never
  touches the facet. The formatting lives only in the facet. The vault has no
  room under EIP-170 for read-time formatting (main leaves 158 bytes); this
  design adds 26 bytes, the facet-presence check below, for 24,444 bytes (132
  spare). The initialized name and symbol are overwritten; they stay on record
  in the vault's initialization event. A later name-format change means calling
  `setUnderlying` again on each token.
- **The vault's `fallback()` reverts with `CorporateActionsFacetNotDeployed`
  when the pinned facet address has no code**, so a facet call (a corporate
  action, `setUnderlying`) made before the facet is deployed fails instead of
  succeeding as a no-op.
- **The wrapper's name is its asset's own name once the asset reports an
  underlying name**, so the name format lives only in the facet and a format
  change needs no wrapper upgrade.
- **Rollout order:** deploy the facet, upgrade the wrapper beacon, upgrade the
  receipt-vault beacon, then call `setUnderlying(ticker, underlyingName, isin)`
  (`LibUnderlyingNamingRollout`).
- As with every vault/facet change, the vault, facet, wrapper and the contracts
  that pin them move to new Zoltu addresses; the `candidate/` pins are
  regenerated.

## V4 (rain.vats 0.1.6)

### StoxReceiptVault

- **Fix (audit H01): keep OZ's `_totalSupply` in step with rebased balances.**
  `migrateAccount` rewrites `_balances` directly via `LibERC20Storage`, so
  before this change OZ's own `_totalSupply` accumulator was never adjusted for
  a stock split and drifted below the true balance sum. OZ subtracts from that
  accumulator **unchecked** on burn and adds to it **checked** on mint, so the
  first burn exceeding the stale value wrapped the slot to ~`2**256` and every
  subsequent mint reverted with `Panic(0x11)` — permanently capping issuance,
  with no external symptom because `totalSupply()`, `balanceOf()` and all events
  stayed mutually consistent. The slot has no write path other than mint/burn,
  so recovery would have required a beacon implementation upgrade.
  `migrateAccount` now applies the balance delta to the raw slot as well, via
  the new `LibERC20Storage.applyBalanceDeltaToTotalSupply`. Reported supply is
  unchanged: `totalSupply()` remains `LibTotalSupply.effectiveTotalSupply()` and
  the per-cursor pot accounting is untouched. Reported by Protofire as H01 in
  the `st0x.deploy 5.0` report (July 2026, audited at `ed767bf2`).

- **`optimizer_runs` lowered 5000 → 2000 to fit the H01 fix under EIP-170.**
  `StoxReceiptVault` had only a 6-byte runtime margin (24,570 of 24,576) at 5000
  runs, and the smallest correct form of the H01 fix costs ~148 bytes. Measured
  with the fix applied: `runs=5000` → 24,718 (over by 142); `runs=3000` →
  24,456; `runs=2000` → 24,037 (**539 spare**); `runs=1000` → 22,936. Two
  in-vault alternatives were measured and rejected: hoisting the supply sync to
  a single call site in `_update` costs _more_ than the duplicated inline
  (24,809), and `unchecked` arithmetic recovers only 18 bytes (24,700).

  This changes the compiled bytecode — and therefore the deterministic Zoltu
  address — of **every** contract, not just the vault. Consequences:

  - No user-facing address moves. Every per-token contract is a `BeaconProxy`,
    so token addresses, beacon addresses and roles are all unaffected.
  - ⚠️ **This is a coordinated multi-contract release, not a single vault
    upgrade.** Three singletons must be deployed and pointed at in lockstep:
    - `StoxReceiptVault` — the H01 fix itself; requires the vault beacon to be
      repointed.
    - `StoxCorporateActionsFacet` — the vault bakes
      `LibProdDeployCurrent.STOX_CORPORATE_ACTIONS_FACET` into its `fallback()`.
      That address moved, so a vault built from this source delegatecalls into
      empty code until the facet is deployed at its new address. This coupling
      was previously invisible because the facet's bytecode had been unchanged
      since 0.1.1, making the candidate and 0.1.1 addresses coincide.
    - `StoxReceipt` — `ST0xOrchestrator`'s vault-logic version lock compares the
      live vault and receipt beacon implementations against
      `LibProdDeployCurrent`. The receipt's address moved even though its source
      did not, so the orchestrator halts mint/burn until a new receipt
      implementation is deployed and its beacon repointed.

    Only the first of these is required by the H01 fix; the other two are
    consequences of the optimizer change.
  - The `testDeployAddress*` assertions for `StoxReceipt`,
    `StoxWrappedTokenVault`, `StoxWrappedTokenVaultBeacon` and both authorizers
    are re-pointed from the frozen `_0_1_1` pins to `_CANDIDATE`, matching what
    `StoxReceiptVault` already did. `0_1_1` stays as the frozen historical
    record of what is live on Base; `testFrozenRedeploy*` keeps proving those
    snapshots redeploy reproducibly, independent of the current optimizer
    setting, and the on-chain fork codehash tests still compare live code to the
    unchanged `0_1_1` pins.
  - The property given up is "a fresh build of current source reproduces the
    _previously released_ artifacts". Verifying those against the repo now means
    using the frozen snapshot rather than a fresh build. Deploying the stack to
    a **new chain** must likewise use the frozen creation code to keep addresses
    identical to Base.
  - Runtime gas rises across all contracts. `.gas-snapshot` is stale as a
    result; it is not gate-checked by CI (`rainix-sol-test` is just
    `forge test -vvv`) and should be regenerated in CI, where the fork-test RPC
    secrets are available.

- **`optimizer_runs` lowered 2000 → 1666 to fit the rain-math-float bump under
  EIP-170.** Float 0.2.22 → 0.3.3 (0.2.61 and 0.3.3 compile to identical
  bytecode) grows `StoxReceiptVault` to 24,757 at 2000 runs (over by 181).
  Measured: `runs=2000` → 24,757; `runs=1800` → 24,607 (over by 31); `runs=1667`
  → 24,580 (over by 4); `runs=1666` → 24,030 (**546 spare**); `runs=1000` →
  23,728.

  As with 5000 → 2000, this moves the bytecode and deterministic Zoltu address
  of every contract; all 12 `src/generated/candidate/` pins are regenerated.

  - No user-facing address moves.
  - ⚠️ **This is a coordinated multi-contract release.** `StoxReceiptVault`,
    `StoxCorporateActionsFacet` and `StoxReceipt` deploy in lockstep, for the
    reasons given under 5000 → 2000 above.
  - The frozen `0_1_1` and `0_1_30` snapshots are untouched and
    `testFrozenRedeploy*` still redeploys them.
  - rain-deploy's `TimelockController` creation code was built at 2000 runs, so
    it no longer reproduces under this profile. Tests build timelocks from that
    pinned creation code, and the governance-timelock verify step in
    `manual-broadcast.yaml` compiles with rain-deploy's settings via
    `script/timelock-verify.sh`, whose `check` (CI: `timelock-verify-check`)
    proves that compile reproduces the pinned creation and runtime code.

### Deploy scripts

- **Every release is supported on every deployment network, 0G included.**
  `LibStoxReleasedNetworks` is removed: the declaration takes
  `LibReleasedSuites.releasedSuites()` unnarrowed, so the 0.1.1 payment-mint
  authoriser (`stox-offchain-asset-receipt-vault-payment-mint-authorizer@0_1_1`)
  is now declared on 0G too, and the expected state lists it there.
  `networksBeforeZerog()` stays for the migration tests: 0G ran none of the
  migration history.
- **0G runs the orchestrator.** The 0.1.30 orchestrator beacon-set deployer is
  on 0G, and its first `deploy` claimed the instance for the 0G timelock in the
  same transaction, so `LibAuthoriserInvariants.grantsOrchestrator` and
  `expectedGrantsOn` are removed: every chain's ideal and expected state, 0G
  included, carries the orchestrator, its beacon and the US authoriser's
  orchestrator pairs. `releasesNotOnZerog` no longer names the set deployer.
  `expectedGrantsWithoutOrchestrator` keeps the map 0G's US authoriser held
  until the grants below execute, for the token creation's checks.
- **The 0G orchestrator roles.** `LibZerogOrchestratorRoles` builds the 0G
  timelock batch of the five grants 0G lacks: `MINT` and `BURN` to the service
  signer and `EMERGENCY` to the Safe on the orchestrator, `DEPOSIT` and
  `WITHDRAW` to the orchestrator on the US authoriser.
  `20261123-schedule-zerog-orchestrator-roles` authors the Safe bundle that
  schedules it, and `20261123-execute-zerog-orchestrator-roles` executes it from
  the CI deploy key and authors the record. Both are recorded right after the 0G
  token creation on every chain, record-only off 0G, and
  `20261022-bind-beacon-initial-owner` now follows them.
- **The 0G token table holds the live tokens.** `20261119-create-zerog-tokens`
  created the 65 0G tokens on 2026-11-23 in Safe nonces 2-5, and
  `productionTokensZerog()` now pins each row's receipt, vault and wrapper. Each
  row that Ethereum's table also carries has the same addresses there.
  `productionTokensForChainId` returns 0G's table as it does every other
  chain's, and `BuildExpectedState` and `BuildPrivilegedAddresses` write every
  chain's tokens and receipt vaults, with no `tokenTableHydrated` key. The
  creation script still refuses a table that is not all placeholders, so it
  cannot create the tokens again; its rehearsal tests stand in the placeholder
  table the bundles were authored against. `LibUnderlyingNamingRollout.tokens`
  refuses every chain outside the networks its batches were cut for, 0G
  included: 0G's rows follow Ethereum's creation order, not the table order Base
  and Ethereum share, so the rollout's cut would pick another token set.
- **The underlying-naming rollout.** `LibUnderlyingNamingRollout` reconstructs
  two timelock operations per chain:
  - a beacon batch that upgrades the in-use wrapped-token-vault and
    receipt-vault beacons and then probes the facet, so it reverts if the facet
    is missing;
  - a rename batch of `setUnderlying` on every production vault, with the beacon
    batch as its predecessor.

  `20261021-schedule-underlying-naming-beacons` and `-rename` author the Safe
  bundles that schedule them, and `20261021-execute-underlying-naming` executes
  the next ready one from the CI deploy key.
  `20261021-deploy-underlying-naming-implementations` and both schedule scripts
  refuse until the implementations are a frozen, audited release
  (`LibUnderlyingNamingRollout.RELEASE_FROZEN`). The rename covers a fixed
  number of leading table rows per chain, so a later token gets its own
  operation. `TokenConfig` gains `underlyingName`, the issuer's name without the
  ST0x suffix.
- **The rename script refuses until downstream is ready.** It requires
  `LibUnderlyingNamingRollout.DOWNSTREAM_ACCEPTS_NEW_SYMBOLS` (false until the
  services and token lists accept `<TICKER>s`), and every row's ticker,
  underlying name and ISIN to be well formed, so a quote or backslash never
  reaches the receipt's `uri()` JSON and a row cannot carry the ST0x suffix
  twice. Each vault's live symbol must be `"t" + ticker` for the ticker the
  batch writes to it (`TickerNotBoundToVault`), and each written ISIN must be
  its row's `assetId` (`IsinNotBoundToAssetId`).
- **Downstream is ready: `DOWNSTREAM_ACCEPTS_NEW_SYMBOLS` is set.**
  st0x.liquidity accepts both `wt<TICKER>` and `<TICKER>s` from release v1.29.0,
  st0x.pricing and st0x-oracle-server never read an on-chain `symbol()`, and the
  st0x.registry lists carry `nextSymbol` / `nextName`. The rename script still
  refuses until `RELEASE_FROZEN` is set. The head-fork name pins
  (`LibProdTokenConfigTest` and `StoxCrossChainParityTest`) accept each token in
  its initialized or renamed state, so they stay green as each chain renames.
  The `wt*` pins in `LibTokenInvariants.addresses.t.sol` fork at a pinned
  pre-rename block and also accept `<TICKER>s`, for a later block bump.
- **Orchestrator ordering, corrected.** The orchestrator's vault-logic lock
  reads the 0.1.30 beacon-set deployer's beacons, not the in-use token beacons,
  so the rule that the admin move precedes beacon upgrades names that set. A
  Base fork test mints and burns through the live orchestrator after the in-use
  beacons move.

- **The per-chain "deploy missing tokens" scripts are merged into one.**
  `20260722-deploy-missing-tokens-ethereum` and `-hyperevm` were byte-identical
  apart from the chain each hardcoded; both are replaced by
  `20260807-deploy-missing-tokens`, which resolves the target chain's token
  table, authoriser and Safe from `block.chainid`. Adding a target chain is now
  a table plus an authoriser pin rather than a new copy of the script.
- **"Missing" is now defined against Base, not against the canonical config.** A
  token is missing when its `underlying` appears in `productionTokensBase()` and
  not in the target chain's table, matched by key rather than by index. Base is
  the source of truth for what the token set is — a ticker is deployed there
  first, pinned, then copied outward — so the target chain's table simply lags
  Base until the script runs. Matching by key is what lets the two tables carry
  different lengths in that window; the previous index-join required every table
  to be the same length at all times. Cross-chain parity is red between the Base
  pin and the copy, which is accurate: the chains genuinely differ until the
  copy lands.
- Dispatching the script against Base, or any chain without a token table,
  reverts `UnsupportedTargetChain` rather than resolving to an empty table and
  reading as "copy everything".
- **The canonical config table is allowed to run ahead of Base.** A row is
  authored when a ticker is chosen and Base is pinned when it is deployed, so
  the config table leads in that window; only the rows Base carries are read, so
  the excess is inert. The genuine error is a config table SHORTER than Base — a
  deployed Base row with no name/symbol to deploy under — which reverts
  `TokenTableTooShort(configsLength, baseLength)`. Row-for-row key drift between
  the two tables still reverts `TokenTableMisaligned`.
- **Three checks the gap-fill scripts had dropped are back, matching
  `20260706-deploy-tokens-ethereum`.** Each deployed vault is now read back
  before the loop moves on — `AuthoriserNotWired` if it is not routed to the
  chain's authoriser, `OwnershipHandoffFailed` if ownership did not land on the
  Safe — so a silent miss cannot finish the broadcast leaving a production vault
  inoperable or owned by the CI deploy key. A deploy call that emitted no
  `Deployment` event reverts `DeploymentEventMissing(underlying)` rather than
  carrying a zero address into the receipt readback.
- The two per-chain scripts' broadcast run ids are pinned into the token tables
  their runs produced, so deleting the scripts does not delete the record of
  what deployed each chain's set. `manual-broadcast.yaml`'s append-only rule now
  states the exception the deletion was made under: an entry may be dropped only
  when a named successor listed there covers its pre-flight at least as
  strongly, and the run id has been carried into the pin.
- **One dispatch ships a suite to every network.** Both `DeployProdV4_0_1_1` and
  `DeployProdV4_0_1_30` built a one-element `string[]` for
  `LibRainDeploy.deployAndBroadcast`, which takes a list and loops it, so the
  six-suite 0.1.30 rollout cost one dispatch per (suite, network) pair. Both now
  hand it `LibStoxDeployNetworks.deploymentNetworks` — Base, Ethereum, HyperEVM
  — which the loop forks in turn, skipping any that already has code at the
  expected address, so a repeat dispatch is a no-op where the suite landed and a
  retry where it did not. Picking a network is gone with it: the
  `DEPLOYMENT_NETWORK` env var, the `network` choice on both workflows and the
  per-script supported-network lists are all removed, leaving one declaration of
  the set in `LibStoxDeployNetworks`. 0.1.1 no longer excludes Base — the whole
  audited 0.1.1 set already has code at its pinned addresses there, so the
  exclusion had nothing left to express and the run is a no-op on all three.
  Both workflows now pass `legacy: true` unconditionally: `--legacy` is one flag
  over the whole `forge script` run, so it cannot vary per network within a run,
  and type-0 is valid on every network these scripts ship to.

### New contracts

- **ST0xOrchestrator**: Singleton mint/burn proxy for the whole ST0x
  receipt-vault set (Initializable, one instance behind a `BeaconProxy`; all
  per-token state keyed by the token's vault address). Holds the vault's
  `DEPOSIT` + `WITHDRAW` roles and owns every ERC-1155 receipt; callers never
  touch one. Roles are split: `MINT_ROLE` mints, `BURN_ROLE` burns, and
  `EMERGENCY_ROLE` handles recovery (`setBurnIndex`, `withdrawReceipt`,
  `withdrawShares`, `sweepERC1155`) — deliberately separate so the key that can
  reposition pointers or sweep assets can never also mint. Every mint carries
  the recipient's own `MintAuthV1` authorisation of `(token, to, amount, nonce)`
  — an EIP-712 signature (ECDSA or EIP-1271) or, absent one, an
  `IMintRecipient.authorizeMint` callback on `to` — with replay protection
  namespaced by recipient: `(to, nonce)` is single-use. Burn walks a per-token
  sequential receipt-id pointer and reverts `InsufficientReceipts` on a
  shortfall — it NEVER mints to cover an overrun; recovery is manual (transfer
  receipts in, which auto-lower the pointer via the ERC-1155 receiver hook, or
  `EMERGENCY_ROLE` `setBurnIndex`). A vault-logic version lock makes
  `initialize` and `mint`/`burn` refuse to run unless the production vault +
  receipt beacons still point at the implementations pinned in
  `LibProdDeployV4`, halting the orchestrator until it is upgraded in lockstep
  with any vault-logic upgrade.
- **ST0xOrchestratorBeaconSetDeployer**: Deploys the `ST0xOrchestrator`
  singleton as a `BeaconProxy` behind a shared `UpgradeableBeacon` owned by the
  owner multisig. Config-in-constructor base; the Zoltu-deployable concrete
  subclass with hardcoded `LibProdDeploy*` config lands with the deploy wiring.

### Subgraph

- **`subgraph/` indexes role holders, role admins and ownership.**
  `AccessControl` exposes no member list, so a role's current holders exist
  nowhere on chain as readable state — only the `RoleGranted` / `RoleRevoked`
  log stream has them, and public RPCs cap `eth_getLogs` at 1000 blocks, which
  makes trawling that stream impractical on the chains ST0x deploys to. The
  subgraph answers, per contract per chain: current holders of a role and the
  count, the full grant/revoke history with both the event `sender` and the
  transaction submitter, the current role admin and its history, and the current
  owner and its history — plus the current implementation and upgrade history of
  each beacon. One deployment per network, built and deployed by the rainix
  subgraph tooling to Ormi (`.github/workflows/subgraph-test.yaml`,
  `.github/workflows/deploy-subgraph.yaml`).

  The indexed set is the five networks in
  `LibStoxDeployNetworks.deploymentNetworks()`. Six static data sources — the
  authoriser clone, the governance timelock, the wrapped-token-vault beacon, the
  orchestrator beacon and the two beacon-set deployers — plus three templates.
  Receipt vaults and orchestrators are discovered from their deployers'
  `Deployment` events rather than enumerated, because listing 54 tokens a chain
  by address would take roughly 61 data sources per network.

  Two caveats are deliberate. `startBlock` is 0 on every network: no deploy
  block is recorded anywhere in this repo, and 0 is the only lower bound that
  cannot silently drop grant or revoke history — it costs initial sync time, not
  correctness. And the receipt and receipt-vault beacons are created in the
  beacon-set deployer's constructor, in a block that precedes any `Deployment`,
  so their construction-time logs are not reachable from the template that
  discovers them; their owner and implementation are read by call at discovery
  instead, which `Contract.ownerFromLog` / `Contract.implementationFromLog`
  report per row.

## V3 (corporate actions)

V3 introduces the corporate-actions diamond facet and wires it into the receipt
vault via a hardcoded `fallback()` delegatecall. Adds ERC-165 to deployers,
deployer interface inheritance, corporate action role admins on the authorizer,
and updates the upstream `rain.vats` dependency.

### New contracts

- **StoxCorporateActionsFacet**: Diamond facet implementing
  `ICorporateActionsV1`. Delegatecalled by `StoxReceiptVault` — direct calls
  revert with `FacetMustBeDelegatecalled`. Deployed at the deterministic Zoltu
  address recorded in `LibProdDeployV3.STOX_CORPORATE_ACTIONS_FACET`.

### StoxReceiptVault

- **Breaking** (bytecode): Overrides `fallback()` to route calls with
  non-matching selectors into `StoxCorporateActionsFacet` via delegatecall,
  using the deterministic address from `LibProdDeployV3`. `receive()` is not
  overridden — plain ETH transfers still bypass the facet. Changes the
  implementation codehash vs V2.

## V2 (Zoltu deterministic deployment)

Deployed via Zoltu factory — deterministic addresses identical across all EVM
networks (Arbitrum, Base, Base Sepolia, Flare, Polygon).

All contracts have parameterless constructors enabling Zoltu deployment.
Constructor dependencies (beacon owner, implementation addresses) are hardcoded
from constants.

### Addresses (all networks)

| Contract                                             | Address                                      | Constant                                                                       |
| ---------------------------------------------------- | -------------------------------------------- | ------------------------------------------------------------------------------ |
| StoxReceipt                                          | `0xbAB0E6b7B5dDA86FB8ba81c00aEA0Ceb8b73686b` | `LibProdDeployV2.STOX_RECEIPT`                                                 |
| StoxReceiptVault                                     | `0xc95dB340A7a100881626475d41BFf70857Aa920D` | `LibProdDeployV2.STOX_RECEIPT_VAULT`                                           |
| StoxWrappedTokenVault                                | `0xb438a1eA1550fd199d67D67a69B71F4324bB8660` | `LibProdDeployV2.STOX_WRAPPED_TOKEN_VAULT`                                     |
| StoxWrappedTokenVaultBeacon                          | `0x846a468e6fDA529D282D60df7D1EE785EB954600` | `LibProdDeployV2.STOX_WRAPPED_TOKEN_VAULT_BEACON`                              |
| StoxWrappedTokenVaultBeaconSetDeployer               | `0xBFB3D7Baece65D1f1640986CdA313177F1160C70` | `LibProdDeployV2.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER`                 |
| StoxOffchainAssetReceiptVaultBeaconSetDeployer       | `0x0C5154C4861908Bd5a6FD6fFCB063e9869ceFa41` | `LibProdDeployV2.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER`        |
| StoxUnifiedDeployer                                  | `0xeaE1c37b7aD1643D20da2B1b97705Fa949eAFaE7` | `LibProdDeployV2.STOX_UNIFIED_DEPLOYER`                                        |
| StoxOffchainAssetReceiptVaultAuthorizerV1            | `0x667d2Ab75908c7d7983008aDbF558332F381a5f5` | `LibProdDeployV2.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_AUTHORIZER_V1`              |
| StoxOffchainAssetReceiptVaultPaymentMintAuthorizerV1 | `0x72b2a394E129ede556b4024aCe939a964bA0a876` | `LibProdDeployV2.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_PAYMENT_MINT_AUTHORIZER_V1` |
| Beacon owner                                         | `0x8E4bdeec7CEB9570D440676345dA1dCe10329f5b` | `LibProdDeployV2.BEACON_INITIAL_OWNER`                                         |

### New contracts

- **StoxWrappedTokenVaultBeacon**: Inherits `UpgradeableBeacon` with hardcoded
  implementation and owner from constants. Replaces the beacon that was
  previously created inline in the deployer's constructor.
- **StoxOffchainAssetReceiptVaultBeaconSetDeployer**: Inherits upstream
  `OffchainAssetReceiptVaultBeaconSetDeployer` with hardcoded config from
  constants. Replaces the upstream deployer that required constructor args.
- **StoxOffchainAssetReceiptVaultAuthorizerV1**: Inherits
  `OffchainAssetReceiptVaultAuthorizerV1` for Zoltu deployment. RBAC authorizer
  for receipt vault operations.
- **StoxOffchainAssetReceiptVaultPaymentMintAuthorizerV1**: Inherits
  `OffchainAssetReceiptVaultPaymentMintAuthorizerV1` for Zoltu deployment.
  Payment-gated minting authorizer with KYC verification.

### StoxWrappedTokenVault

- **Breaking**: Added `ZeroAsset` error and zero-address validation in
  `initialize(bytes)`. Initializing with `address(0)` now reverts instead of
  creating a bricked vault.

### StoxWrappedTokenVaultBeaconSetDeployer

- **Breaking**: Removed constructor params
  (`StoxWrappedTokenVaultBeaconSetDeployerConfig` struct removed). Beacon
  address is now referenced via
  `LibProdDeployV2.STOX_WRAPPED_TOKEN_VAULT_BEACON`.
- Removed `iStoxWrappedTokenVaultBeacon` immutable (beacon is referenced by
  constant address).
- Removed `ZeroVaultImplementation` and `ZeroBeaconOwner` errors (validation
  moved to beacon contract).
- Moved `Deployment` event emit before `initialize` call
  (checks-effects-interactions).

### StoxReceipt

- No bytecode changes from V1.

### StoxReceiptVault

- No bytecode changes from V1.

### StoxUnifiedDeployer

- **Breaking**: Now references V2 deployer addresses (`LibProdDeployV2`) instead
  of V1. Vault pairs created through the unified deployer use V2
  implementations.

### Deployment infrastructure

- All contracts deploy via `LibRainDeploy.deployAndBroadcast()` with address and
  codehash verification.
- `Deploy.sol` has one suite per contract, deployed sequentially in dependency
  order.
- Pointer files in `src/generated/` contain `BYTECODE_HASH`, `DEPLOYED_ADDRESS`,
  `CREATION_CODE`, and `RUNTIME_CODE` for each contract.
- `--skip-simulation` required for multi-chain broadcast of
  constructor-dependent contracts.
- Production constants split across `LibProdDeployV1` (Base V1 deployment) and
  `LibProdDeployV2` (Zoltu deterministic). Each version is fully self-contained.

## V1 (initial Base deployment)

Deployed via `new` in Forge broadcast scripts. Non-deterministic addresses. Base
only.

### Addresses (Base)

| Contract                                   | Address                                      | Constant                                                           |
| ------------------------------------------ | -------------------------------------------- | ------------------------------------------------------------------ |
| OffchainAssetReceiptVaultBeaconSetDeployer | `0x2191981Ca2477B745870cC307cbEB4cB2967ACe3` | `LibProdDeployV1.OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER` |
| StoxWrappedTokenVaultBeaconSetDeployer     | `0xeF6f9D21ED2E2742bfd3dFcf67829e4855884faB` | `LibProdDeployV1.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER`     |
| StoxWrappedTokenVault (implementation)     | `0x80A79767F2d7c24A0577f791eC2Af74a7c9A1eD1` | `LibProdDeployV1.STOX_WRAPPED_TOKEN_VAULT_IMPLEMENTATION`          |
| StoxUnifiedDeployer                        | `0x821a71a313bdDDc94192CF0b5F6f5bC31Ac75853` | `LibProdDeployV1.STOX_UNIFIED_DEPLOYER`                            |
| StoxReceipt (implementation)               | `0xE7573879D73455Dc92cB4087Fa8177594387CbCD` | `LibProdDeployV1.STOX_RECEIPT_IMPLEMENTATION`                      |
| StoxReceiptVault (implementation)          | `0x8EFfCe5Ebb047F215dF1d8522c32c7C9DE239f39` | `LibProdDeployV1.STOX_RECEIPT_VAULT_IMPLEMENTATION`                |
| Beacon owner                               | `0x8E4bdeec7CEB9570D440676345dA1dCe10329f5b` | `LibProdDeployV1.BEACON_INITIAL_OWNER`                             |

### Known issues

- `StoxWrappedTokenVault.initialize(bytes)` accepts `address(0)` as asset
  without reverting, creating a bricked vault. Fixed in V2.
