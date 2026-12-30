# Known false positives

Mutation-probe survivors that no test can kill, and why. Each stays in the code
as written.

## `subgraph/src/clonefactory.ts`: template created for an already-indexed proxy

Mutant: `ReceiptVault.create(event.params.proxy)` runs even when
`createDiscoveredContract` reports the proxy is already indexed. Matchstick
cannot observe a repeated template `create`, since a data source for an address
is only ever created once in its store, so the guard is unobservable in tests.
`subgraph/tests/discovery.test.ts` records the same limitation for the deployer
path. The guard stays: graph-node would otherwise spawn a second data source for
the same address.

## `src/lib/LibUnderlyingNamingRollout.sol`: row check

Mutant: `assertUnderlyingsWellFormed` drops its `assertRowsWellFormed(rows)`
call. It is equivalent while every production row is well formed, so no test can
tell them apart. The behavior is pinned around it:
`testEveryChainsRowsAreWellFormed` checks the production rows through
`assertRowsWellFormed` directly, and the row loop's refusals are tested on built
rows. The call stays: the rename pre-flight must check the rows it sets.

## `src/lib/LibRootConfigBinding.sol`: unbound test in `needsBinding`

Mutants: `registeredAt == 0 && typeHash == bytes32(0)` becomes `||`, or keeps
only one of its two terms. All three are equivalent against the config registry.
`getV5` reverts `NameNotRegistered` for an unbound name, which `currentBinding`
maps to `("", 0, 0)`, and `registerV5` refuses an empty value type (so a bound
type hash is a nonzero keccak) and any bind at `block.timestamp <= 0` (so a
bound `registeredAt` is nonzero). Unbound, `registeredAt == 0` and
`typeHash == 0` are therefore the same condition, and no state the registry can
hold separates the mutants. `LibRootConfigBindingTest` pins the unbound, bound
and other-bound arms.

## `src/lib/LibZerogOrchestratorRoles.sol`: `grants()` and `pairOf`

- `LibAuthoriserInvariants.expectedGrants(safe, timelock)` with its arguments
  swapped is equivalent: `grants()` reads only the pairs at
  `ORCHESTRATOR_GRANT_INDEX` and the next, whose grantee is the constant
  `GRANTEE_ORCHESTRATOR` whatever the Safe and admin holder are.
- `pairOf`'s loop starting at index 1 is equivalent: index 0 of
  `LibOrchestratorInvariants.expectedGrants` is `DEFAULT_ADMIN_ROLE`, which
  `grants()` never looks up.
- `pairOf`'s `ZerogOrchestratorRoleNotExpected` revert is unreachable: `pairOf`
  is private and `grants()` only asks for `MINT`, `BURN` and `EMERGENCY`, all in
  the map. The guard stays, so a map that dropped one of them reverts instead of
  returning a wrong pair. `testGrantsAreEachInTheChainsExpectedMaps` pins that
  each pair `grants()` returns is in the map.

## `script/20261103-hand-safe-owned-base-vaults-to-timelock.s.sol`: `VaultStillOnSafe`

Mutant: `assertPostState` drops its `VaultStillOnSafe` revert. The revert is
unreachable: `vaultsOnSafe()` is a subset of `ownershipRows()`, and the line
before it,
`LibTokenInvariants.assertUniformOwnership(ownershipRows(), timelock())`,
already reverts `ReceiptVaultOwnerMismatch` for any of those vaults the timelock
does not own. Both read the same `owner()`, so no state or mock makes the first
check pass and the second fail. `testPostStateRefusesAVaultBackOnTheSafe` pins
the refusal through `ReceiptVaultOwnerMismatch`. The guard stays.

## `src/lib/LibFacetForward.sol`: forward buffer at the free memory pointer

Mutant: `let ptr := mload(0x40)` becomes `let ptr := 0`. It is equivalent:
`forward` never returns to Solidity, so it always ends in the assembly `return`
or `revert`. Copying calldata and returndata over scratch space and the free
memory pointer therefore changes nothing observable. The free pointer stays
because it is what `("memory-safe")` promises.

## `src/lib/LibUnderlyingSnapshot.sol`: short-root check in `rootHeader`

Mutant: `rootLength < UNDERLYING_SNAPSHOT_ROOT_HEADER_LENGTH` becomes `<=`. It
is equivalent: a root of exactly the 38-byte header has either a zero shard
count or a length short of `38 + 20 * shardCount`, so the shard check two lines
below reverts with the same `MalformedUnderlyingSnapshot(root)`. The first check
stays because it is what makes the 38-byte header read safe.

## `src/lib/LibSecurity.sol`: Luhn carry in `isinWellFormed`

Mutant: `if (digit > 9) digit -= 9;` becomes `digit >= 9`. It is equivalent: the
check runs only on a doubled digit, and a doubled single digit is always even (0
to 18), so it is never 9 and the two conditions agree on every input.

## `script/ProposePendingBundles.sol`: a failed execution and the estimate's bookkeeping

- `measureExecution` drops `if (!ok) revert LibSafeFork.ExecFailed(...)`: it is
  equivalent. The combiner executes with `safeTxGas` and `gasPrice` at zero, and
  Safe v1.4.1 then reverts `GS013` when the transaction fails, so
  `execTransaction` never returns false and the revert leaves `measureExecution`
  either way. The check stays in case a Safe returns false.
- `checkpoint()` drops `!access.isWrite`: it is equivalent. Forge records a read
  with its new value equal to its previous one, so the same-value term after it
  already skips every read.
- `measured` drops the `vm.startStateDiffRecording()` after
  `vm.stopAndReturnStateDiff()`: it is equivalent on the forge the dev shell
  pins, which goes on recording after `stopAndReturnStateDiff`. The restart
  stays for a forge that stops there.
- `txGasBudget()`, in `script/SafeProposer.sol`, passes the largest `uint256`
  for `block.gaslimit`: no test can tell. A test's `block.gaslimit` is the
  profile's `gas_limit`, the largest `uint64` that `script/Build.sol` needs, and
  no cheatcode or inline `forge-config` lowers it.
  `testTheBudgetFollowsTheBlockGasLimit` pins how
  `LibPendingBundles.txGasBudget` uses the block gas limit.
