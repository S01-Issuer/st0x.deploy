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
