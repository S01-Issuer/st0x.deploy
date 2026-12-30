// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test, Vm} from "forge-std-1.17.0/src/Test.sol";
import {VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {MIGRATION_HEAD_GENESIS} from "rain-deploy-0.1.62/src/interface/IMigrationRegistryV5.sol";
import {SupportedNetwork} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {LibSafe} from "rain-deploy-0.1.62/src/lib/LibSafe.sol";
import {LibSafeFork} from "rain-deploy-0.1.62/src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.62/src/lib/LibSafeTxBuilderJson.sol";

import {
    AuthoredMigrationsMismatch,
    BundleOverGasBudget,
    CombinedNonceMismatch,
    CompetingProposal,
    EmptyBundle,
    QueueBelowProposalsMissing,
    ProposePendingBundles
} from "../../script/ProposePendingBundles.sol";
import {
    LiveHeadMoved,
    LiveNonceMoved,
    ProposalMismatch,
    QueueChanged,
    SummaryChainMismatch,
    SummarySafeMismatch
} from "../../script/SafeProposer.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";
import {HeadNotDeclared, LibPendingBundles, Touched} from "../../src/lib/LibPendingBundles.sol";
import {LibProposerSignature, ProposerNotRecovered, UnexpectedProposer} from "../../src/lib/LibProposerSignature.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations, LineHeadMismatch, RecordMismatch} from "../../src/lib/LibStoxMigrations.sol";
import {GasBurner} from "../concrete/GasBurner.sol";
import {
    MOCK_LEAK_SLOT,
    MockMigrationScript,
    MockMode,
    MockPostStateFailed,
    MockRefused
} from "../concrete/MockMigrationScript.sol";
import {LibLocalProdState} from "../lib/LibLocalProdState.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {BuildMigrations} from "../../script/BuildMigrations.sol";
import {ProposePendingBundlesHarness} from "./ProposePendingBundlesHarness.sol";

/// @notice An edit of a summary, the JSON that replaces the value of `key`, and of `otherKey` when it is set, and the
/// revert it must cause.
struct SummaryEdit {
    string key;
    string value;
    string otherKey;
    string otherValue;
    bytes expected;
}

/// @title ProposePendingBundlesTest
/// @notice On a local token-owner Safe and registry, the combiner authors every migration after the line's head once
/// the queue has executed, each on top of the one before, combines them into the fewest transactions that fit the gas
/// budget from the Safe's next free nonce, and writes what a signer and the proposer check; `verify` and
/// `checkProposal` refuse what moved.
contract ProposePendingBundlesTest is Test {
    uint256 internal constant CHAIN_ID = LibSafeInvariants.ZEROG_CHAIN_ID;
    /// Slots one burning bundle writes, each a cold first write from zero: millions of gas, so that two such bundles
    /// fit `splitBudget()` and three do not.
    uint256 internal constant SLOTS = 200;

    Safe internal sSafe;
    MockMigrationScript[] internal sMocks;
    /// Deployed in `setUp`, a transaction of its own, so that a test first touches it cold.
    GasBurner internal sColdBurner;

    function setUp() public {
        vm.chainId(CHAIN_ID);
        sSafe = LibLocalProdState.safe(vm, CHAIN_ID, LibSafeInvariants.expectedOwners());
        vm.etch(LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY, LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY_RUNTIME_CODE);
        LibTestRootLine.etchRegistry(vm);
        LibTestRootLine.approve(vm, address(sSafe));
        sColdBurner = new GasBurner();
    }

    function id(string memory name) internal pure returns (bytes32) {
        return keccak256(bytes(string.concat("script/", name, ".s.sol")));
    }

    function dir(string memory name) internal pure returns (string memory) {
        return string.concat("out/test-pending-bundles/", name);
    }

    /// A harness writing under `dir(name)` with an empty queue, over `names` chained from genesis, each burning
    /// `slots[i]` slots, the one at `refuseAt` refusing.
    function harness(string memory name, string[] memory names, uint256[] memory slots, uint256 refuseAt)
        internal
        returns (ProposePendingBundlesHarness)
    {
        return harnessWith(name, names, slots, refuseAt, MockMode.Refuse);
    }

    /// `harness` with the script at `at` in `mode`.
    function harnessWith(string memory name, string[] memory names, uint256[] memory slots, uint256 at, MockMode mode)
        internal
        returns (ProposePendingBundlesHarness)
    {
        vm.createDir(dir(name), true);
        string memory queue = string.concat(dir(name), "-queue.json");
        writeQueue(queue, new SafeTx[](0), 0);
        ProposePendingBundlesHarness script = new ProposePendingBundlesHarness(dir(name), queue, 0);
        bytes32 onto = MIGRATION_HEAD_GENESIS;
        for (uint256 i = 0; i < names.length; i++) {
            ScriptDeclaration memory declared = ScriptDeclaration({id: id(names[i]), onto: onto, history: false});
            MockMigrationScript instance =
                new MockMigrationScript(declared.id, onto, false, slots[i], i == at ? mode : MockMode.Author);
            sMocks.push(instance);
            script.addScript(string.concat("script/", names[i], ".s.sol"), declared, address(instance));
            onto = declared.id;
        }
        return script;
    }

    function three() internal pure returns (string[] memory names) {
        names = new string[](3);
        names[0] = "20990101-a";
        names[1] = "20990102-b";
        names[2] = "20990103-c";
    }

    /// A queue file holding `txs` from `nonce` on, with their hashes on the Safe.
    function writeQueue(string memory path, SafeTx[] memory txs, uint256 nonce) internal {
        address[] memory to = new address[](txs.length);
        uint256[] memory value = new uint256[](txs.length);
        bytes[] memory data = new bytes[](txs.length);
        uint256[] memory operation = new uint256[](txs.length);
        uint256[] memory nonces = new uint256[](txs.length);
        bytes32[] memory hashes = new bytes32[](txs.length);
        for (uint256 i = 0; i < txs.length; i++) {
            to[i] = txs[i].to;
            value[i] = txs[i].value;
            data[i] = txs[i].data;
            operation[i] = uint256(txs[i].operation);
            nonces[i] = nonce + i;
            hashes[i] = LibSafeTx.safeTxHash(sSafe, txs[i], nonce + i);
        }
        vm.serializeAddress("queue", "to", to);
        vm.serializeUint("queue", "value", value);
        vm.serializeBytes("queue", "data", data);
        vm.serializeUint("queue", "operation", operation);
        vm.serializeUint("queue", "nonce", nonces);
        vm.writeJson(vm.serializeBytes32("queue", "safeTxHash", hashes), path);
    }

    function summary(string memory name) internal view returns (string memory) {
        return vm.readFile(string.concat(dir(name), "/summary.json"));
    }

    function partTxs(string memory name, uint256 k) internal view returns (SafeTx[] memory txs) {
        (,, txs) =
            LibSafeTxBuilderJson.fromJson(vm, vm.readFile(string.concat(dir(name), "/part-", vm.toString(k), ".json")));
    }

    function noSlots(uint256 count) internal pure returns (uint256[] memory) {
        return new uint256[](count);
    }

    /// Three pending migrations become one MultiSend at the Safe's nonce, holding the three records in line order;
    /// none of the mock scripts replays a queue, and each is authored on top of the one before.
    function testCombinesThePendingMigrationsIntoOneTransaction() external {
        string[] memory names = three();
        ProposePendingBundlesHarness script = harness("one", names, noSlots(3), type(uint256).max);
        uint256 nonce = sSafe.nonce();
        script.run();

        string memory json = summary("one");
        assertEq(vm.parseJsonUintArray(json, ".partNonces").length, 1, "one transaction");
        assertEq(vm.parseJsonUint(json, ".firstNonce"), nonce, "at the live nonce");
        string[] memory migrations = vm.parseJsonStringArray(json, ".migrations");
        assertEq(migrations.length, 3, "three migrations");
        assertEq(migrations[2], "script/20990103-c.s.sol", "in line order");

        SafeTx[] memory inner = partTxs("one", 0);
        assertEq(inner.length, 3, "three records");
        SafeTx[] memory expected = new SafeTx[](3);
        bytes32 onto = MIGRATION_HEAD_GENESIS;
        for (uint256 i = 0; i < 3; i++) {
            ScriptDeclaration memory declared = ScriptDeclaration({id: id(names[i]), onto: onto, history: false});
            expected[i] = LibStoxMigrations.recordTx(declared);
            assertEq(keccak256(inner[i].data), keccak256(expected[i].data), "the record");
            onto = declared.id;
        }
        SafeTx memory outer = LibSafeTx.bundleTx(expected);
        assertEq(outer.to, LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY, "MultiSendCallOnly");
        assertEq(uint256(outer.operation), uint256(Enum.Operation.DelegateCall), "delegatecall");
        assertEq(vm.parseJsonAddressArray(json, ".partTo")[0], outer.to, "summary to");
        assertEq(keccak256(vm.parseJsonBytesArray(json, ".partData")[0]), keccak256(outer.data), "summary data");
        assertEq(
            vm.parseJsonBytes32Array(json, ".partSafeTxHashes")[0],
            LibSafeTx.multiSendSafeTxHash(sSafe, expected, nonce),
            "the hash a signer signs"
        );
        assertEq(LibStoxMigrations.head(), id(names[2]), "the line ends at the last");
        assertEq(sSafe.nonce(), nonce + 1, "one Safe transaction");
    }

    /// A recorded migration and a queued one are not pending; the proposal goes after the queue.
    function testSkipsWhatIsRecordedOrQueued() external {
        string[] memory names = three();
        ProposePendingBundlesHarness script = harness("queued", names, noSlots(3), type(uint256).max);
        LibTestRootLine.write(vm, address(sSafe), id(names[0]), MIGRATION_HEAD_GENESIS);
        SafeTx[] memory queued = new SafeTx[](1);
        queued[0] =
            LibStoxMigrations.recordTx(ScriptDeclaration({id: id(names[1]), onto: id(names[0]), history: false}));
        string memory queue = string.concat(dir("queued"), "-queue.json");
        uint256 nonce = sSafe.nonce();
        writeQueue(queue, queued, nonce);
        script.run();

        string memory json = summary("queued");
        string[] memory migrations = vm.parseJsonStringArray(json, ".migrations");
        assertEq(migrations.length, 1, "only the last is pending");
        assertEq(migrations[0], "script/20990103-c.s.sol", "the last");
        assertEq(vm.parseJsonUintArray(json, ".partNonces")[0], nonce + 1, "after the queue");
        assertEq(vm.parseJsonUintArray(json, ".queueNonces").length, 1, "the queue is in the summary");
        // A one-transaction bundle is the record called directly.
        assertEq(vm.parseJsonUintArray(json, ".partOperation")[0], uint256(Enum.Operation.Call), "a direct call");
    }

    /// With every migration recorded, nothing is proposed.
    function testNothingPendingProposesNothing() external {
        string[] memory names = three();
        ProposePendingBundlesHarness script = harness("none", names, noSlots(3), type(uint256).max);
        LibTestRootLine.write(vm, address(sSafe), id(names[0]), MIGRATION_HEAD_GENESIS);
        LibTestRootLine.write(vm, address(sSafe), id(names[1]), id(names[0]));
        LibTestRootLine.write(vm, address(sSafe), id(names[2]), id(names[1]));
        uint256 nonce = sSafe.nonce();
        script.run();
        string memory json = summary("none");
        assertEq(vm.parseJsonUintArray(json, ".partNonces").length, 0, "no transaction");
        assertEq(vm.parseJsonStringArray(json, ".migrations").length, 0, "no migration");
        assertFalse(vm.exists(string.concat(dir("none"), "/part-0.json")), "no artifact");
        assertEq(sSafe.nonce(), nonce, "nothing executed");
    }

    /// Running again with the proposal queued proposes nothing.
    function testRunningTwiceProposesNothingTheSecondTime() external {
        ProposePendingBundlesHarness script = harness("twice", three(), noSlots(3), type(uint256).max);
        uint256 nonce = sSafe.nonce();
        uint256 before = vm.snapshotState();
        script.run();
        SafeTx[] memory proposed = new SafeTx[](1);
        proposed[0] = LibSafeTx.bundleTx(partTxs("twice", 0));
        vm.revertToState(before);

        string memory queue = string.concat(dir("twice"), "-queue.json");
        writeQueue(queue, proposed, nonce);
        script.run();
        assertEq(vm.parseJsonUintArray(summary("twice"), ".partNonces").length, 0, "nothing new");
    }

    /// A budget that two bundles burning `SLOTS` slots each fit and three do not, measured on this forge rather than
    /// assumed, as forge versions charge the recorded accesses differently, under `dir(name)-one`. The fork is left as
    /// it was.
    function splitBudget(string memory name) internal returns (uint256 budget) {
        uint256 clean = vm.snapshotState();
        string[] memory first = new string[](1);
        first[0] = three()[0];
        uint256[] memory slots = new uint256[](1);
        slots[0] = SLOTS;
        string memory probe = string.concat(name, "-one");
        harness(probe, first, slots, type(uint256).max).run();
        uint256 firstGas = vm.parseJsonUintArray(summary(probe), ".partGas")[0];
        vm.revertToStateAndDelete(clean);
        budget = 2 * firstGas + 100_000;
        assertGt(3 * firstGas - 300_000, budget, "three do not fit");
    }

    /// Bundles too heavy to share one transaction are split between bundles, never inside one, at consecutive
    /// nonces, each transaction within the budget.
    function testSplitsWhereTheGasBudgetEnds() external {
        uint256[] memory slots = new uint256[](3);
        slots[0] = SLOTS;
        slots[1] = SLOTS;
        slots[2] = SLOTS;
        uint256 budget = splitBudget("split");
        ProposePendingBundlesHarness script = harness("split", three(), slots, type(uint256).max);
        script.setBudget(budget);
        uint256 nonce = sSafe.nonce();
        script.run();

        string memory json = summary("split");
        uint256[] memory nonces = vm.parseJsonUintArray(json, ".partNonces");
        assertEq(nonces.length, 2, "two transactions");
        assertEq(nonces[0], nonce, "first at the live nonce");
        assertEq(nonces[1], nonce + 1, "second right after");
        uint256[] memory migrationParts = vm.parseJsonUintArray(json, ".migrationParts");
        assertEq(migrationParts[0], 0, "a in the first");
        assertEq(migrationParts[1], 0, "b in the first");
        assertEq(migrationParts[2], 1, "c in the second");
        uint256[] memory gas = vm.parseJsonUintArray(json, ".partGas");
        assertLe(gas[0], budget, "first fits");
        assertGt(gas[0], budget / 2, "first carries two bundles");
        assertEq(partTxs("split", 0).length, 4, "two burns and two records");
        assertEq(partTxs("split", 1).length, 2, "a burn and a record");
        assertEq(sSafe.nonce(), nonce + 2, "two Safe transactions");
        assertEq(LibStoxMigrations.head(), id("20990103-c"), "the line ends at the last");
    }

    /// The Transaction Builder name of the transaction `k` that `run()` wrote under `dir(name)`.
    function partName(string memory name, uint256 k) internal view returns (string memory) {
        return
            vm.parseJsonString(vm.readFile(string.concat(dir(name), "/part-", vm.toString(k), ".json")), ".meta.name");
    }

    /// Each transaction's name lists its migrations in order, each with the positions of its calls among the
    /// transaction's calls, from 1 as the Safe app numbers them; in a split they restart at 1 in each transaction.
    function testEachPartNamesItsMigrationsAndTheirCalls() external {
        uint256[] memory slots = new uint256[](3);
        slots[0] = SLOTS;
        slots[1] = SLOTS;
        slots[2] = SLOTS;
        uint256 budget = splitBudget("named");
        ProposePendingBundlesHarness script = harness("named", three(), slots, type(uint256).max);
        script.setBudget(budget);
        script.run();
        assertEq(partName("named", 0), "ST0x pending migrations 1 of 2: 1-2 20990101-a; 3-4 20990102-b", "first");
        assertEq(partName("named", 1), "ST0x pending migrations 2 of 2: 1-2 20990103-c", "second");
    }

    /// A migration of one call names its one position.
    function testAMigrationOfOneCallNamesOnePosition() external {
        uint256[] memory slots = new uint256[](3);
        slots[0] = 1;
        slots[2] = 1;
        harness("named-one", three(), slots, type(uint256).max).run();
        assertEq(
            partName("named-one", 0), "ST0x pending migrations 1 of 1: 1-2 20990101-a; 3 20990102-b; 4-5 20990103-c"
        );
    }

    /// `verify` refuses a transaction whose name was edited, as it does one whose calls were.
    function testVerifyRefusesAnEditedName() external {
        (ProposePendingBundlesHarness script,) = twoParts("renamed");
        uint256 clean = vm.snapshotState();
        script.verify(dir("renamed"));
        vm.revertToState(clean);
        for (uint256 k = 0; k < 2; k++) {
            string memory path = string.concat(dir("renamed"), "/part-", vm.toString(k), ".json");
            string memory written = vm.readFile(path);
            vm.writeFile(path, vm.replace(written, "ST0x pending migrations", "ST0x pending migrations (other order)"));
            vm.expectRevert(abi.encodeWithSelector(ProposalMismatch.selector, k, "name"));
            script.verify(dir("renamed"));
            vm.writeFile(path, written);
        }
    }

    /// A slot an earlier transaction of the same run wrote, dirty on the fork, is charged as the chain charges it,
    /// where that transaction executes on its own: a cold read and a write of a clean non-zero slot, not the warm write
    /// of a slot already written in the same forge transaction.
    function testTheEstimateChargesSlotsWrittenEarlierAtTheirChainCost() external {
        uint256[] memory slots = new uint256[](2);
        slots[0] = SLOTS;
        slots[1] = SLOTS;
        string[] memory names = new string[](2);
        names[0] = "20990101-a";
        names[1] = "20990102-b";

        // The first bundle alone, to set a budget it fits and both together do not.
        uint256 clean = vm.snapshotState();
        string[] memory first = new string[](1);
        first[0] = names[0];
        ProposePendingBundlesHarness alone = harness("rewrite-alone", first, slots, type(uint256).max);
        sMocks[0].setRewrite(true);
        alone.run();
        uint256 firstGas = vm.parseJsonUintArray(summary("rewrite-alone"), ".partGas")[0];
        vm.revertToState(clean);

        ProposePendingBundlesHarness script = harness("rewrite", names, slots, type(uint256).max);
        sMocks[0].setRewrite(true);
        sMocks[1].setRewrite(true);
        sMocks[1].setBurner(sMocks[0].burner());
        script.setBudget(firstGas + 50_000);
        script.run();

        uint256[] memory gas = vm.parseJsonUintArray(summary("rewrite"), ".partGas");
        assertEq(gas.length, 2, "split between the two");
        // Per slot on chain: a cold SLOAD (2,100), then an SSTORE of a clean non-zero slot (2,900).
        assertGe(gas[1], LibPendingBundles.TX_BASE_GAS + SLOTS * (2_100 + 2_900), "at least the chain's cost");
    }

    /// The written-earlier slots outlast every measurement, not only the first after the part that wrote them: with
    /// three bundles rewriting the same slots, each estimate after the first part still charges them at their chain
    /// cost, a cold read and a write of a clean non-zero slot.
    function testEveryLaterEstimateChargesSlotsWrittenEarlier() external {
        uint256[] memory slots = new uint256[](3);
        slots[0] = SLOTS;
        slots[1] = SLOTS;
        slots[2] = SLOTS;

        // The first bundle alone, to set a budget it fits and it with the second does not.
        uint256 clean = vm.snapshotState();
        string[] memory first = new string[](1);
        first[0] = three()[0];
        ProposePendingBundlesHarness alone = harness("rewrite-three-alone", first, slots, type(uint256).max);
        sMocks[0].setRewrite(true);
        alone.run();
        uint256 firstGas = vm.parseJsonUintArray(summary("rewrite-three-alone"), ".partGas")[0];
        vm.revertToState(clean);

        ProposePendingBundlesHarness script = harness("rewrite-three", three(), slots, type(uint256).max);
        for (uint256 i = 0; i < 3; i++) {
            sMocks[i].setRewrite(true);
            sMocks[i].setBurner(sMocks[0].burner());
        }
        script.setBudget(firstGas + 50_000);
        script.run();

        uint256[] memory gas = vm.parseJsonUintArray(summary("rewrite-three"), ".partGas");
        assertGt(gas.length, 1, "split after the first");
        for (uint256 k = 1; k < gas.length; k++) {
            assertGe(gas[k], LibPendingBundles.TX_BASE_GAS + SLOTS * (2_100 + 2_900), "at least the chain's cost");
        }
    }

    /// A later part that takes a second bundle still charges the slots an earlier part wrote: b and c together after
    /// a cost more than b alone after a does. A bound measured against this forge, not a fixed one, as forge
    /// versions charge the recorded accesses differently.
    function testAnExtensionChargesSlotsWrittenEarlier() external {
        uint256[] memory slots = new uint256[](3);
        slots[0] = SLOTS;
        slots[1] = SLOTS;
        slots[2] = SLOTS;

        // The first bundle alone, to set a budget it fits and it with the second does not.
        uint256 clean = vm.snapshotState();
        string[] memory first = new string[](1);
        first[0] = three()[0];
        ProposePendingBundlesHarness alone = harness("extension-alone", first, slots, type(uint256).max);
        sMocks[0].setRewrite(true);
        alone.run();
        uint256 budget = vm.parseJsonUintArray(summary("extension-alone"), ".partGas")[0] + 50_000;
        vm.revertToState(clean);

        // b alone after a.
        string[] memory two = new string[](2);
        two[0] = three()[0];
        two[1] = three()[1];
        ProposePendingBundlesHarness twoScripts = harness("extension-two", two, slots, type(uint256).max);
        for (uint256 i = 0; i < 2; i++) {
            sMocks[i].setRewrite(true);
            sMocks[i].setBurner(sMocks[0].burner());
        }
        twoScripts.setBudget(budget);
        twoScripts.run();
        uint256 bAfterA = vm.parseJsonUintArray(summary("extension-two"), ".partGas")[1];
        vm.revertToState(clean);

        ProposePendingBundlesHarness script = harness("extension-three", three(), slots, type(uint256).max);
        for (uint256 i = 0; i < 3; i++) {
            sMocks[i].setRewrite(true);
            sMocks[i].setBurner(sMocks[0].burner());
        }
        script.setBudget(budget);
        script.run();
        string memory json = summary("extension-three");
        assertEq(vm.parseJsonUintArray(json, ".migrationParts")[2], 1, "b and c share the second");
        assertGt(vm.parseJsonUintArray(json, ".partGas")[1], bAfterA, "c adds to b's estimate");
    }

    /// The slots the queue writes are written earlier too: a pending bundle that rewrites the slots a queued bundle
    /// wrote is charged for them at their chain cost.
    function testTheEstimateChargesSlotsTheQueueWrote() external {
        uint256[] memory slots = new uint256[](2);
        slots[0] = SLOTS;
        slots[1] = SLOTS;
        string[] memory names = new string[](2);
        names[0] = "20990101-a";
        names[1] = "20990102-b";
        ProposePendingBundlesHarness script = harness("rewrite-queued", names, slots, type(uint256).max);
        sMocks[0].setRewrite(true);
        sMocks[1].setRewrite(true);
        sMocks[1].setBurner(sMocks[0].burner());
        SafeTx[] memory queued = new SafeTx[](1);
        queued[0] = LibSafeTx.bundleTx(sMocks[0].bundle());
        writeQueue(string.concat(dir("rewrite-queued"), "-queue.json"), queued, sSafe.nonce());
        script.run();

        string memory json = summary("rewrite-queued");
        assertEq(vm.parseJsonStringArray(json, ".migrations")[0], "script/20990102-b.s.sol", "only b is pending");
        uint256 gas = vm.parseJsonUintArray(json, ".partGas")[0];
        assertGe(gas, LibPendingBundles.TX_BASE_GAS + SLOTS * (2_100 + 2_900), "at least the chain's cost");
    }

    /// A slot first touched in the measured transaction is charged once, what the fork charged it: its cold access
    /// and its first write from zero (22,100), not that again as a surcharge.
    function testAFreshSlotIsNotChargedTwice() external {
        uint256[] memory slots = new uint256[](1);
        slots[0] = SLOTS;
        string[] memory names = new string[](1);
        names[0] = "20990101-a";
        harness("fresh", names, slots, type(uint256).max).run();

        uint256 gas = vm.parseJsonUintArray(summary("fresh"), ".partGas")[0];
        assertGe(gas, LibPendingBundles.TX_BASE_GAS + SLOTS * 22_100, "at least the chain's cost of the fresh slots");
        assertLt(gas, LibPendingBundles.TX_BASE_GAS + SLOTS * (22_100 + 19_900), "each fresh slot charged once");
    }

    /// One account's access that writes a fresh slot of its own.
    function freshWrite(address account) internal pure returns (VmSafe.AccountAccess memory access) {
        access.account = account;
        access.storageAccesses = new VmSafe.StorageAccess[](1);
        access.storageAccesses[0] = VmSafe.StorageAccess({
            account: account,
            slot: bytes32(uint256(7)),
            isWrite: true,
            previousValue: 0,
            newValue: bytes32(uint256(1)),
            reverted: false
        });
    }

    /// The combiner's own account and storage, which it writes while it measures and which the measured transaction
    /// never touches on chain, are not charged.
    function testTheCombinersOwnStorageIsNotCharged() external {
        ProposePendingBundlesHarness script = harness("own", three(), noSlots(3), type(uint256).max);
        VmSafe.AccountAccess[] memory accesses = new VmSafe.AccountAccess[](2);
        accesses[0] = freshWrite(address(script));
        accesses[1] = freshWrite(address(sSafe));
        Touched memory charged = script.touchedBy(accesses);
        assertEq(charged.accounts, 1, "only the Safe's account");
        assertEq(charged.slots, 1, "only the Safe's slot");
    }

    /// With the execution taken as using no gas and touching nothing, the estimate is the base cost, the calldata of
    /// the `execTransaction` with one 65-byte signature per owner the threshold needs, and each of those signatures
    /// charged as ECDSA; the approvals the fork makes before it are not charged.
    function testTheEstimateChargesTheCalldataAndEverySignature() external {
        ProposePendingBundlesHarness script = harness("calldata", three(), noSlots(3), type(uint256).max);
        SafeTx[] memory bundle = new SafeTx[](1);
        bundle[0] = selfCall("");
        SafeTx memory outer = LibSafeTx.bundleTx(bundle);
        uint256 threshold = sSafe.getThreshold();
        uint256 length =
            abi.encodeCall(
            Safe.execTransaction,
            (
                outer.to,
                outer.value,
                outer.data,
                outer.operation,
                0,
                0,
                0,
                address(0),
                payable(address(0)),
                new bytes(65 * threshold)
            )
        )
        .length;
        uint256 standard =
            length * LibPendingBundles.CALLDATA_BYTE_GAS + threshold * LibPendingBundles.SIGNATURE_SURCHARGE;
        assertGt(standard, length * LibPendingBundles.CALLDATA_FLOOR_BYTE_GAS, "above the floor");
        vm.mockCall(
            address(script), abi.encodeWithSelector(ProposePendingBundles.measureExecution.selector), abi.encode(0)
        );
        assertEq(script.estimate(bundle), LibPendingBundles.TX_BASE_GAS + standard, "base, calldata and signatures");
    }

    /// A storage write to `GasBurner` slot `index`.
    function slotWrite(GasBurner burner, uint256 index, uint256 previous, uint256 next)
        internal
        pure
        returns (VmSafe.StorageAccess memory)
    {
        return VmSafe.StorageAccess({
            account: address(burner),
            slot: keccak256(abi.encode(index, uint256(0))),
            isWrite: true,
            previousValue: bytes32(previous),
            newValue: bytes32(next),
            reverted: false
        });
    }

    /// A slot an earlier execution changed is charged once however often the transaction writes it, as set from zero
    /// when it held zero and as reset otherwise; a slot an earlier execution only wrote with the value it held is not.
    function testTouchedChargesEachSlotChangedEarlierOnce() external {
        ProposePendingBundlesHarness script = harness("touched", three(), noSlots(3), type(uint256).max);
        GasBurner burner = new GasBurner();
        vm.startStateDiffRecording();
        burner.burn(2);
        burner.set(0, 0);
        burner.set(2, 0);
        script.markWrittenEarlier();
        vm.stopAndReturnStateDiff();

        VmSafe.AccountAccess[] memory accesses = new VmSafe.AccountAccess[](1);
        accesses[0].account = address(burner);
        accesses[0].storageAccesses = new VmSafe.StorageAccess[](4);
        accesses[0].storageAccesses[0] = slotWrite(burner, 0, 0, 1);
        accesses[0].storageAccesses[1] = slotWrite(burner, 1, 1, 2);
        accesses[0].storageAccesses[2] = slotWrite(burner, 1, 2, 3);
        accesses[0].storageAccesses[3] = slotWrite(burner, 2, 0, 1);
        Touched memory charged = script.touchedBy(accesses);
        assertEq(charged.accounts, 1, "the burner");
        assertEq(charged.slots, 3, "three slots");
        assertEq(charged.slotsSetFromZero, 1, "slot 0, cleared earlier, not slot 2");
        assertEq(charged.slotsReset, 1, "slot 1, once");
    }

    /// The records of the first `count` of `three()`, chained from genesis.
    function records(uint256 count) internal view returns (SafeTx[] memory txs) {
        string[] memory names = three();
        txs = new SafeTx[](count);
        bytes32 onto = MIGRATION_HEAD_GENESIS;
        for (uint256 i = 0; i < count; i++) {
            txs[i] = LibStoxMigrations.recordTx(ScriptDeclaration({id: id(names[i]), onto: onto, history: false}));
            onto = id(names[i]);
        }
    }

    /// `BundleOverDataLimit(script, length, limit)`.
    function overDataLimit(string memory path, uint256 length, uint256 limit) internal pure returns (bytes memory) {
        return abi.encodeWithSignature("BundleOverDataLimit(string,uint256,uint256)", path, length, limit);
    }

    /// Bundles whose data together exceeds the data limit, which keeps each transaction within what the Safe Queue
    /// Service takes, are split between bundles, as over the gas budget; `verify` rebuilds that grouping.
    function testSplitsWhereTheDataLimitEnds() external {
        ProposePendingBundlesHarness script = harness("data-split", three(), noSlots(3), type(uint256).max);
        uint256 limit = LibSafeTx.bundleTx(records(2)).data.length;
        script.setDataLimit(limit);
        uint256 before = vm.snapshotState();
        script.run();

        string memory json = summary("data-split");
        uint256[] memory migrationParts = vm.parseJsonUintArray(json, ".migrationParts");
        assertEq(migrationParts.length, 3, "three migrations");
        assertEq(migrationParts[1], 0, "a and b in the first");
        assertEq(migrationParts[2], 1, "c in the second");
        bytes[] memory data = vm.parseJsonBytesArray(json, ".partData");
        assertEq(data[0].length, limit, "the first at the limit");
        assertLe(data[1].length, limit, "the second within it");
        string[2] memory names = [
            "ST0x pending migrations 1 of 2: 1 20990101-a; 2 20990102-b", "ST0x pending migrations 2 of 2: 1 20990103-c"
        ];
        for (uint256 k = 0; k < 2; k++) {
            assertEq(partName("data-split", k), names[k], "the name a signer sees in the Transaction Builder");
        }
        vm.revertToState(before);
        script.verify(dir("data-split"));
    }

    /// A bundle whose data alone exceeds the data limit is refused, as one over the gas budget is, and so is a
    /// summary whose grouping `verify` rebuilds over it.
    function testRefusesABundleOverTheDataLimit() external {
        ProposePendingBundlesHarness script = harness("data-over", three(), noSlots(3), type(uint256).max);
        uint256 before = vm.snapshotState();
        script.run();
        vm.revertToState(before);

        uint256 length = records(1)[0].data.length;
        script.setDataLimit(length - 1);
        vm.expectRevert(
            overDataLimit("script/20990101-a.s.sol", LibSafeTx.bundleTx(records(3)).data.length, length - 1)
        );
        script.verify(dir("data-over"));

        vm.expectRevert(overDataLimit("script/20990101-a.s.sol", length, length - 1));
        script.run();
    }

    /// With no data limit set, a bundle carrying more than 64 KiB of data is refused, as the Safe Queue Service would
    /// refuse the transaction.
    function testTheDefaultDataLimitRefusesABundleOverIt() external {
        string[] memory names = new string[](1);
        names[0] = "20990101-a";
        ProposePendingBundlesHarness script = harness("data-default", names, noSlots(1), type(uint256).max);
        sMocks[0].setPadding(LibPendingBundles.TX_DATA_LIMIT);
        uint256 length = LibSafeTx.bundleTx(sMocks[0].bundle()).data.length;
        vm.expectRevert(overDataLimit("script/20990101-a.s.sol", length, 65_536));
        script.run();
    }

    /// Replaces the value of `key`, which the summary under `dir(name)` must hold, with the JSON `value`.
    function editSummary(string memory name, string memory key, string memory value) internal {
        string memory path = string.concat(dir(name), "/summary.json");
        assertTrue(vm.keyExistsJson(vm.readFile(path), key), string.concat("no ", key, " to edit"));
        vm.writeJson(value, path, key);
    }

    /// An edit of `key` alone.
    function edit(string memory key, string memory value, bytes memory expected)
        internal
        pure
        returns (SummaryEdit memory)
    {
        return SummaryEdit(key, value, "", "", expected);
    }

    function quoted(string memory value) internal pure returns (string memory) {
        return string.concat("\"", value, "\"");
    }

    /// The JSON list of `first` and `second`.
    function pair(string memory first, string memory second) internal pure returns (string memory) {
        return string.concat("[", first, ",", second, "]");
    }

    /// A harness over `three()` whose run wrote two transactions, a and b, then c, by the data limit; the fork is
    /// back at the state before the run, and the summary as the run wrote it is returned.
    function twoParts(string memory name)
        internal
        returns (ProposePendingBundlesHarness script, string memory written)
    {
        script = harness(name, three(), noSlots(3), type(uint256).max);
        script.setDataLimit(LibSafeTx.bundleTx(records(2)).data.length);
        uint256 before = vm.snapshotState();
        script.run();
        vm.revertToState(before);
        written = summary(name);
        assertEq(vm.parseJsonUintArray(written, ".partNonces").length, 2, "two transactions");
    }

    /// `edits[i]` applied to the summary `written`, each alone, makes `verify` (or `checkProposal`) revert with
    /// `edits[i].expected`.
    function assertEditsRefused(
        ProposePendingBundlesHarness script,
        string memory name,
        string memory written,
        SummaryEdit[] memory edits,
        bool check
    ) internal {
        string memory path = string.concat(dir(name), "/summary.json");
        for (uint256 i = 0; i < edits.length; i++) {
            vm.writeFile(path, written);
            editSummary(name, edits[i].key, edits[i].value);
            if (bytes(edits[i].otherKey).length > 0) editSummary(name, edits[i].otherKey, edits[i].otherValue);
            vm.expectRevert(edits[i].expected);
            if (check) script.checkProposal(dir(name));
            else script.verify(dir(name));
        }
        vm.writeFile(path, written);
    }

    /// `verify` refuses a summary with any one field edited, each with its own error, and a grouping it rebuilds over
    /// the budget.
    function testVerifyRefusesAnEditedSummary() external {
        (ProposePendingBundlesHarness script, string memory written) = twoParts("edited");
        uint256 nonce = sSafe.nonce();
        string memory next = vm.toString(nonce + 1);
        bytes32[] memory hashes = vm.parseJsonBytes32Array(written, ".partSafeTxHashes");
        string memory second = quoted(vm.toString(hashes[1]));
        SummaryEdit[] memory edits = new SummaryEdit[](10);
        edits[0] = edit(".partNonces", pair(next, next), abi.encodeWithSelector(ProposalMismatch.selector, 0, "nonce"));
        edits[1] = edit(
            ".partSafeTxHashes",
            pair(quoted(vm.toString(keccak256("other"))), second),
            abi.encodeWithSelector(ProposalMismatch.selector, 0, "safeTxHash")
        );
        edits[2] = SummaryEdit(
            ".partNonces",
            string.concat("[", vm.toString(nonce), ",", next, ",", vm.toString(nonce + 2), "]"),
            ".partSafeTxHashes",
            string.concat("[", quoted(vm.toString(hashes[0])), ",", second, ",", second, "]"),
            abi.encodeWithSelector(ProposalMismatch.selector, 2, "count")
        );
        edits[3] = edit(".migrationParts", "[0,2,2]", abi.encodeWithSelector(ProposalMismatch.selector, 1, "grouping"));
        edits[4] =
            edit(".firstNonce", next, abi.encodeWithSelector(QueueBelowProposalsMissing.selector, nonce + 1, nonce));
        edits[5] = edit(
            ".migrations",
            '["script/20990101-a.s.sol","script/20990109-x.s.sol","script/20990103-c.s.sol"]',
            abi.encodeWithSelector(AuthoredMigrationsMismatch.selector, 1)
        );
        edits[6] = SummaryEdit(
            ".migrations",
            '["script/20990101-a.s.sol","script/20990102-b.s.sol"]',
            ".migrationParts",
            "[0,0]",
            abi.encodeWithSelector(AuthoredMigrationsMismatch.selector, 2)
        );
        edits[7] = SummaryEdit(
            ".migrations",
            '["script/20990101-a.s.sol","script/20990102-b.s.sol","script/20990103-c.s.sol","script/20990104-d.s.sol"]',
            ".migrationParts",
            "[0,0,1,1]",
            abi.encodeWithSelector(AuthoredMigrationsMismatch.selector, 3)
        );
        edits[8] = edit(
            ".chainId",
            vm.toString(CHAIN_ID + 1),
            abi.encodeWithSelector(SummaryChainMismatch.selector, CHAIN_ID, CHAIN_ID + 1)
        );
        edits[9] = edit(
            ".safe",
            quoted(vm.toString(makeAddr("another Safe"))),
            abi.encodeWithSelector(SummarySafeMismatch.selector, address(sSafe), makeAddr("another Safe"))
        );
        assertEditsRefused(script, "edited", written, edits, false);

        uint256 firstGas = vm.parseJsonUintArray(written, ".partGas")[0];
        script.setBudget(firstGas - 1);
        vm.expectRevert(
            abi.encodeWithSelector(BundleOverGasBudget.selector, "script/20990101-a.s.sol", firstGas, firstGas - 1)
        );
        script.verify(dir("edited"));
    }

    /// `verify` accepts the estimates `run()` wrote and higher ones, and refuses one below what it measures for that
    /// transaction.
    function testVerifyRefusesAnUnderstatedGasEstimate() external {
        (ProposePendingBundlesHarness script, string memory written) = twoParts("understated");
        uint256[] memory gas = vm.parseJsonUintArray(written, ".partGas");
        string memory first = vm.toString(gas[0]);
        string memory second = vm.toString(gas[1]);
        uint256 before = vm.snapshotState();
        script.verify(dir("understated"));
        vm.revertToState(before);
        editSummary("understated", ".partGas", pair(vm.toString(gas[0] + 1), vm.toString(gas[1] + 1)));
        script.verify(dir("understated"));
        vm.revertToState(before);

        SummaryEdit[] memory edits = new SummaryEdit[](2);
        edits[0] = edit(
            ".partGas",
            pair(vm.toString(gas[0] - 1), second),
            abi.encodeWithSelector(ProposalMismatch.selector, 0, "gas")
        );
        edits[1] = edit(
            ".partGas",
            pair(first, vm.toString(gas[1] - 1)),
            abi.encodeWithSelector(ProposalMismatch.selector, 1, "gas")
        );
        assertEditsRefused(script, "understated", written, edits, false);
    }

    /// A harness over one migration that calls `sColdBurner`, above a queued transaction that calls it first, so that
    /// the migration's estimate is lower after the queue than without it.
    function queuedBurner(string memory name) internal returns (ProposePendingBundlesHarness script) {
        string[] memory names = new string[](1);
        names[0] = three()[0];
        uint256[] memory slots = new uint256[](1);
        slots[0] = 1;
        script = harness(name, names, slots, type(uint256).max);
        sMocks[0].setBurner(sColdBurner);
        SafeTx[] memory queued = new SafeTx[](1);
        queued[0] = SafeTx({
            to: address(sColdBurner),
            value: 0,
            data: abi.encodeCall(GasBurner.burn, (0)),
            operation: Enum.Operation.Call
        });
        writeQueue(string.concat(dir(name), "-queue.json"), queued, sSafe.nonce());
    }

    /// Above a transaction still queued, `verify` holds the estimate to what it measures after that queue: it accepts
    /// the one `run()` wrote and refuses one below it.
    function testVerifyRefusesAnUnderstatedGasEstimateAboveAQueue() external {
        ProposePendingBundlesHarness script = queuedBurner("understated-queued");
        uint256 before = vm.snapshotState();
        script.run();
        vm.revertToState(before);
        string memory written = summary("understated-queued");
        assertEq(vm.parseJsonUint(written, ".liveNonce"), sSafe.nonce(), "authored at the live nonce");
        assertEq(vm.parseJsonUint(written, ".firstNonce"), sSafe.nonce() + 1, "authored above the queue");
        uint256[] memory gas = vm.parseJsonUintArray(written, ".partGas");
        assertEq(gas.length, 1, "one transaction");
        script.verify(dir("understated-queued"));
        vm.revertToState(before);

        editSummary("understated-queued", ".partGas", string.concat("[", vm.toString(gas[0] - 1), "]"));
        vm.expectRevert(abi.encodeWithSelector(ProposalMismatch.selector, 0, "gas"));
        script.verify(dir("understated-queued"));
    }

    /// A queued transaction leaves an account the proposal calls warm for `run()`'s estimate. Once it has executed on
    /// chain, `verify` measures that account cold, so higher, and accepts the summary all the same, but still holds its
    /// own measurement to the budget.
    function testVerifyAcceptsTheEstimateOnceTheQueueExecuted() external {
        ProposePendingBundlesHarness script = queuedBurner("queue-executed");
        uint256 before = vm.snapshotState();
        script.run();
        uint256 gas = vm.parseJsonUintArray(summary("queue-executed"), ".partGas")[0];
        vm.revertToState(before);

        // On chain the queued transaction, which changes only the nonce, executes on its own and leaves the burner
        // cold. Executed in this test's transaction it would leave it warm, so a call to the Safe takes the nonce
        // instead, and the nonce's slot is charged as the clean slot it is on chain.
        vm.startStateDiffRecording();
        LibSafeFork.execute(vm, sSafe, SafeTx({to: address(sSafe), value: 0, data: "", operation: Enum.Operation.Call}));
        script.markWrittenEarlier();
        vm.stopAndReturnStateDiff();
        writeQueue(string.concat(dir("queue-executed"), "-queue.json"), new SafeTx[](0), 0);
        uint256 executed = vm.snapshotState();
        script.verify(dir("queue-executed"));
        vm.revertToState(executed);

        script.setBudget(gas);
        vm.expectRevert(
            abi.encodeWithSelector(BundleOverGasBudget.selector, "script/20990101-a.s.sol", gas + 2_500, gas)
        );
        script.verify(dir("queue-executed"));
    }

    /// `checkProposal` refuses a summary with any one field of a proposal edited, or for another chain or Safe, or
    /// authored on a queue with another transaction at the same nonce.
    function testCheckProposalRefusesAnEditedPart() external {
        (ProposePendingBundlesHarness script, string memory written) = twoParts("edited-part");
        uint256 nonce = sSafe.nonce();
        string memory next = vm.toString(nonce + 1);
        address to = vm.parseJsonAddressArray(written, ".partTo")[0];
        bytes[] memory data = vm.parseJsonBytesArray(written, ".partData");
        string memory second = quoted(vm.toString(vm.parseJsonBytes32Array(written, ".partSafeTxHashes")[1]));
        string memory secondOperation = vm.toString(vm.parseJsonUintArray(written, ".partOperation")[1]);
        bytes32 asCall = LibSafeTx.safeTxHash(
            sSafe, SafeTx({to: to, value: 0, data: data[0], operation: Enum.Operation.Call}), nonce
        );
        bytes32 otherData = LibSafeTx.safeTxHash(
            sSafe, SafeTx({to: to, value: 0, data: hex"1234", operation: Enum.Operation.DelegateCall}), nonce
        );
        SummaryEdit[] memory edits = new SummaryEdit[](7);
        edits[0] = edit(".partNonces", pair(next, next), abi.encodeWithSelector(ProposalMismatch.selector, 0, "nonce"));
        edits[1] = edit(
            ".partSafeTxHashes",
            pair(quoted(vm.toString(keccak256("other"))), second),
            abi.encodeWithSelector(ProposalMismatch.selector, 0, "safeTxHash")
        );
        edits[2] = edit(
            ".partOperation",
            pair("2", secondOperation),
            abi.encodeWithSelector(ProposalMismatch.selector, 0, "operation")
        );
        edits[3] = SummaryEdit(
            ".partOperation",
            pair("0", secondOperation),
            ".partSafeTxHashes",
            pair(quoted(vm.toString(asCall)), second),
            abi.encodeWithSelector(ProposalMismatch.selector, 0, "outer")
        );
        edits[4] = SummaryEdit(
            ".partData",
            pair(quoted("0x1234"), quoted(vm.toString(data[1]))),
            ".partSafeTxHashes",
            pair(quoted(vm.toString(otherData)), second),
            abi.encodeWithSelector(ProposalMismatch.selector, 0, "data")
        );
        edits[5] = edit(
            ".chainId",
            vm.toString(CHAIN_ID + 1),
            abi.encodeWithSelector(SummaryChainMismatch.selector, CHAIN_ID, CHAIN_ID + 1)
        );
        edits[6] = edit(
            ".safe",
            quoted(vm.toString(makeAddr("another Safe"))),
            abi.encodeWithSelector(SummarySafeMismatch.selector, address(sSafe), makeAddr("another Safe"))
        );
        assertEditsRefused(script, "edited-part", written, edits, true);

        // A queue as long as the one the summary names, with another transaction at the same nonce.
        SafeTx[] memory queued = new SafeTx[](1);
        queued[0] = SafeTx({to: address(sSafe), value: 0, data: "", operation: Enum.Operation.Call});
        writeQueue(string.concat(dir("edited-part"), "-queue.json"), queued, nonce);
        edits = new SummaryEdit[](1);
        edits[0] = SummaryEdit(
            ".queueNonces",
            string.concat("[", vm.toString(nonce), "]"),
            ".queueSafeTxHashes",
            string.concat("[", quoted(vm.toString(keccak256("other"))), "]"),
            abi.encodeWithSelector(QueueChanged.selector, 0)
        );
        assertEditsRefused(script, "edited-part", written, edits, true);
    }

    /// A script whose `bundle()` does not record its migration, or holds no transactions, is refused.
    function testRefusesABundleThatDoesNotRecordOrIsEmpty() external {
        uint256[] memory slots = new uint256[](3);
        slots[0] = 1;
        uint256 clean = vm.snapshotState();
        ProposePendingBundlesHarness script = harnessWith("omit", three(), slots, 0, MockMode.OmitRecord);
        vm.expectRevert(abi.encodeWithSelector(LineHeadMismatch.selector, MIGRATION_HEAD_GENESIS));
        script.run();
        vm.revertToState(clean);

        script = harnessWith("empty", three(), noSlots(3), 0, MockMode.EmptyBundle);
        vm.expectRevert(abi.encodeWithSelector(EmptyBundle.selector, "script/20990101-a.s.sol"));
        script.run();
    }

    /// The combined transactions are refused unless every authored migration is recorded, the line ends at the last of
    /// them and the Safe's nonce is past the last transaction.
    function testAssertCombinedRefusesAMissingRecordAnotherLineHeadOrNonce() external {
        ProposePendingBundlesHarness script = harness("combined", three(), noSlots(3), type(uint256).max);
        uint256 nonce = sSafe.nonce();
        vm.expectRevert(abi.encodeWithSelector(CombinedNonceMismatch.selector, nonce + 1, nonce));
        script.assertCombinedWith(new bytes32[](0), 1, nonce);

        bytes32[] memory ids = new bytes32[](1);
        ids[0] = id("20990101-a");
        vm.expectRevert(abi.encodeWithSelector(RecordMismatch.selector, ids[0], block.timestamp, 0));
        script.assertCombinedWith(ids, 0, 0);

        // a and b are recorded in this block, but the line ends at c.
        script.run();
        bytes32[] memory leading = new bytes32[](2);
        leading[0] = id("20990101-a");
        leading[1] = id("20990102-b");
        vm.expectRevert(abi.encodeWithSelector(LineHeadMismatch.selector, id("20990103-c")));
        script.assertCombinedWith(leading, 0, 0);
    }

    /// `run()` clears what an earlier run left in its directory, names the chain's token-owner Safe as the queue's
    /// Safe, and records the calls each migration adds; `verify` accepts a queue that holds the proposals and an
    /// unrelated transaction after them.
    function testRunWritesAFreshDirectoryAndVerifyIgnoresTheQueueAfterIt() external {
        ProposePendingBundlesHarness script = harness("fresh-dir", three(), noSlots(3), type(uint256).max);
        assertEq(script.queueSafe(), LibSafeInvariants.safeForChainId(CHAIN_ID), "the token-owner Safe");
        string memory stale = string.concat(dir("fresh-dir"), "/part-5.json");
        vm.writeFile(stale, "{}");
        uint256 nonce = sSafe.nonce();
        uint256 before = vm.snapshotState();
        script.run();
        assertFalse(vm.exists(stale), "the stale part is gone");
        uint256[] memory calls = vm.parseJsonUintArray(summary("fresh-dir"), ".migrationCalls");
        assertEq(calls.length, 3, "three migrations");
        for (uint256 i = 0; i < calls.length; i++) {
            assertEq(calls[i], 1, "one record each");
        }
        SafeTx[] memory queued = new SafeTx[](2);
        queued[0] = LibSafeTx.bundleTx(partTxs("fresh-dir", 0));
        queued[1] = SafeTx({to: address(sSafe), value: 0, data: "", operation: Enum.Operation.Call});
        vm.revertToState(before);
        writeQueue(string.concat(dir("fresh-dir"), "-queue.json"), queued, nonce);
        script.verify(dir("fresh-dir"));
    }

    /// A bundle that alone exceeds the budget is refused.
    function testRefusesABundleOverTheBudget() external {
        uint256[] memory slots = new uint256[](3);
        slots[1] = SLOTS;
        ProposePendingBundlesHarness script = harness("over", three(), slots, type(uint256).max);
        script.setBudget(1_000_000);
        vm.expectPartialRevert(BundleOverGasBudget.selector);
        script.run();
    }

    /// A Safe whose owners are not the pinned set, with nothing queued to change them, is refused.
    function testRefusesASafeOffItsPinnedOwners() external {
        ProposePendingBundlesHarness script = harness("owners", three(), noSlots(3), type(uint256).max);
        address[] memory owners = sSafe.getOwners();
        vm.prank(address(sSafe));
        sSafe.swapOwner(address(1), owners[0], makeAddr("stranger"));
        vm.expectPartialRevert(LibSafe.SafeUnexpectedOwner.selector);
        script.run();
    }

    /// Each script authors on what the bundles before it leave on chain, not on what their `run()` left behind: a
    /// script that writes state outside its Safe transaction does not leak it into the next script's pre-flight or the
    /// combined transaction.
    function testAScriptsLeftoverStateDoesNotReachTheNext() external {
        ProposePendingBundlesHarness script = harnessWith("leak", three(), noSlots(3), 0, MockMode.Leak);
        script.run();
        string memory json = summary("leak");
        assertEq(vm.parseJsonStringArray(json, ".migrations").length, 3, "all three authored");
        assertEq(vm.parseJsonString(json, ".stoppedAt"), "", "none stopped");
        assertEq(vm.load(address(sSafe), MOCK_LEAK_SLOT), bytes32(0), "nothing left behind");
    }

    /// A Safe self-call.
    function selfCall(bytes memory data) internal view returns (SafeTx memory) {
        return SafeTx({to: address(sSafe), value: 0, data: data, operation: Enum.Operation.Call});
    }

    /// The owner policy holds once the queue has executed, not before it: a queued addition of the pinned newest
    /// owner on a Safe without it authors, verifies and passes the proposal check; a queued addition of an owner off
    /// the pin is refused.
    function testAQueuedOwnerChangeIsCheckedAfterTheQueue() external {
        ProposePendingBundlesHarness script = harness("owner-queued", three(), noSlots(3), type(uint256).max);
        address added = LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_OWNER_8;
        vm.prank(address(sSafe));
        sSafe.removeOwner(address(1), added, LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD);
        uint256 nonce = sSafe.nonce();
        SafeTx[] memory queued = new SafeTx[](1);
        queued[0] = selfCall(
            abi.encodeWithSignature(
                "addOwnerWithThreshold(address,uint256)", added, LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD
            )
        );
        string memory queue = string.concat(dir("owner-queued"), "-queue.json");
        writeQueue(queue, queued, nonce);

        uint256 before = vm.snapshotState();
        script.run();
        assertEq(vm.parseJsonUintArray(summary("owner-queued"), ".partNonces")[0], nonce + 1, "after the queue");
        vm.revertToState(before);
        script.checkProposal(dir("owner-queued"));
        script.verify(dir("owner-queued"));
        vm.revertToState(before);

        queued[0] = selfCall(
            abi.encodeWithSignature(
                "addOwnerWithThreshold(address,uint256)",
                makeAddr("stranger"),
                LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD
            )
        );
        writeQueue(queue, queued, nonce);
        vm.expectPartialRevert(LibSafe.SafeUnexpectedOwner.selector);
        script.run();
    }

    /// The Safe's policy is checked after the queue and after the combined transactions, each on its own: a pending
    /// bundle that leaves the threshold off its pin is refused, and so is a queue that leaves it off, by `run()` and by
    /// `verify`, even though the first pending bundle puts it back.
    function testThePolicyIsCheckedAfterTheQueueAndAfterTheTransactions() external {
        uint256 pinned = LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD;
        bytes memory offPin =
            abi.encodeWithSelector(LibSafe.SafeThresholdMismatch.selector, address(sSafe), pinned, pinned - 1);
        uint256 clean = vm.snapshotState();
        ProposePendingBundlesHarness script = harness("policy-last", three(), noSlots(3), type(uint256).max);
        sMocks[2].setThreshold(pinned - 1);
        vm.expectRevert(offPin);
        script.run();
        vm.revertToState(clean);

        script = harness("policy-queue", three(), noSlots(3), type(uint256).max);
        sMocks[0].setThreshold(pinned);
        string memory queue = string.concat(dir("policy-queue"), "-queue.json");
        SafeTx[] memory queued = new SafeTx[](1);
        queued[0] = selfCall(abi.encodeWithSignature("changeThreshold(uint256)", pinned));
        uint256 nonce = sSafe.nonce();
        writeQueue(queue, queued, nonce);
        uint256 before = vm.snapshotState();
        script.run();
        vm.revertToState(before);

        queued[0] = selfCall(abi.encodeWithSignature("changeThreshold(uint256)", pinned - 1));
        writeQueue(queue, queued, nonce);
        vm.expectRevert(offPin);
        script.verify(dir("policy-queue"));
        vm.expectRevert(offPin);
        script.run();
    }

    /// Authoring stops at the first script whose `bundle()` refuses with a custom error; what comes before it is
    /// combined, and the summary names where it stopped and why.
    function testStopsAtTheFirstScriptThatRefuses() external {
        ProposePendingBundlesHarness script = harness("refuse", three(), noSlots(3), 1);
        script.run();
        string memory json = summary("refuse");
        string[] memory migrations = vm.parseJsonStringArray(json, ".migrations");
        assertEq(migrations.length, 1, "only the first");
        assertEq(vm.parseJsonString(json, ".stoppedAt"), "script/20990102-b.s.sol", "stopped at the second");
        assertEq(
            keccak256(vm.parseJsonBytes(json, ".stopReason")),
            keccak256(abi.encodeWithSelector(MockRefused.selector)),
            "its reason"
        );
        assertEq(LibStoxMigrations.head(), id("20990101-a"), "the line ends at the first");
    }

    /// The revert of a script that failed rather than refused.
    function scriptFailed(string memory path, bytes memory reason) internal pure returns (bytes memory) {
        return abi.encodeWithSignature("ScriptFailed(string,bytes)", path, reason);
    }

    /// A refusal at the first pending script authors nothing: no transaction, and the summary names where it stopped
    /// and why.
    function testARefusalAtTheFirstScriptProposesNothing() external {
        ProposePendingBundlesHarness script = harness("refuse-first", three(), noSlots(3), 0);
        uint256 nonce = sSafe.nonce();
        script.run();
        string memory json = summary("refuse-first");
        assertEq(vm.parseJsonStringArray(json, ".migrations").length, 0, "no migration");
        assertEq(vm.parseJsonUintArray(json, ".partNonces").length, 0, "no transaction");
        assertEq(vm.parseJsonString(json, ".stoppedAt"), "script/20990101-a.s.sol", "stopped at the first");
        assertEq(
            keccak256(vm.parseJsonBytes(json, ".stopReason")),
            keccak256(abi.encodeWithSelector(MockRefused.selector)),
            "its reason"
        );
        assertEq(sSafe.nonce(), nonce, "nothing executed");
    }

    /// A script whose `bundle()` reverts with a Panic, a reason string or no revert data stops the whole chain.
    function testABundleThatFailsOtherThanByACustomErrorStopsTheChain() external {
        MockMode[3] memory modes = [MockMode.Panic, MockMode.StringRevert, MockMode.EmptyRevert];
        bytes[3] memory reasons = [
            abi.encodeWithSignature("Panic(uint256)", 1),
            abi.encodeWithSignature("Error(string)", "mock refused"),
            bytes("")
        ];
        for (uint256 i = 0; i < modes.length; i++) {
            uint256 clean = vm.snapshotState();
            string memory name = string.concat("fatal-", vm.toString(i));
            ProposePendingBundlesHarness script = harnessWith(name, three(), noSlots(3), 1, modes[i]);
            vm.expectRevert(scriptFailed("script/20990102-b.s.sol", reasons[i]));
            script.run();
            vm.revertToState(clean);
        }
    }

    /// A script whose `run()` reverts after its `bundle()` succeeded stops the whole chain, a custom error included.
    function testARunThatRevertsAfterItsBundleStopsTheChain() external {
        ProposePendingBundlesHarness script = harnessWith("fatal-run", three(), noSlots(3), 1, MockMode.FailPostState);
        vm.expectRevert(scriptFailed("script/20990102-b.s.sol", abi.encodeWithSelector(MockPostStateFailed.selector)));
        script.run();
    }

    /// A pending script without a `bundle()` stops the whole chain.
    function testAScriptWithoutBundleStopsTheChain() external {
        vm.createDir(dir("no-bundle"), true);
        string memory queue = string.concat(dir("no-bundle"), "-queue.json");
        writeQueue(queue, new SafeTx[](0), 0);
        ProposePendingBundlesHarness script = new ProposePendingBundlesHarness(dir("no-bundle"), queue, 0);
        bytes32 first = id("20990101-a");
        script.addScript(
            "script/20990101-a.s.sol",
            ScriptDeclaration({id: first, onto: MIGRATION_HEAD_GENESIS, history: false}),
            address(new GasBurner())
        );
        vm.expectRevert(scriptFailed("script/20990101-a.s.sol", ""));
        script.run();
    }

    /// A summary that stopped at a script that refused still verifies once that script no longer refuses: its
    /// transactions are the ones before it.
    function testVerifyAcceptsAStopThatSinceCleared() external {
        ProposePendingBundlesHarness script = harness("cleared", three(), noSlots(3), 1);
        uint256 nonce = sSafe.nonce();
        uint256 before = vm.snapshotState();
        script.run();
        vm.revertToState(before);
        sMocks[1].setMode(MockMode.Author);
        script.verify(dir("cleared"));
        assertEq(sSafe.nonce(), nonce + 1, "the one transaction");
        assertEq(LibStoxMigrations.head(), id("20990101-a"), "the line at the first");
    }

    /// The revert of a summary whose stop `field` is not what authoring finds now.
    function stopMismatch(string memory field) internal pure returns (bytes memory) {
        return abi.encodeWithSignature("SummaryStopMismatch(string)", field);
    }

    /// `verify` refuses a summary whose stop is edited: while the script still refuses, a cleared or moved stop and
    /// another reason; once it no longer refuses, a stop at another script than the first one authored past the
    /// summary's migrations.
    function testVerifyRefusesAnEditedStop() external {
        ProposePendingBundlesHarness script = harness("stop-edited", three(), noSlots(3), 1);
        uint256 before = vm.snapshotState();
        script.run();
        vm.revertToState(before);
        string memory written = summary("stop-edited");

        SummaryEdit[] memory edits = new SummaryEdit[](3);
        edits[0] = edit(".stoppedAt", '""', stopMismatch("stoppedAt"));
        edits[1] = edit(".stoppedAt", quoted("script/20990103-c.s.sol"), stopMismatch("stoppedAt"));
        edits[2] = edit(".stopReason", quoted("0x12345678"), stopMismatch("stopReason"));
        assertEditsRefused(script, "stop-edited", written, edits, false);

        sMocks[1].setMode(MockMode.Author);
        edits = new SummaryEdit[](1);
        edits[0] = edit(".stoppedAt", quoted("script/20990103-c.s.sol"), stopMismatch("stoppedAt"));
        assertEditsRefused(script, "stop-edited", written, edits, false);
        script.verify(dir("stop-edited"));
    }

    /// A line head no script declares is refused.
    function testRefusesAnUndeclaredHead() external {
        ProposePendingBundlesHarness script = harness("undeclared", three(), noSlots(3), type(uint256).max);
        LibTestRootLine.write(vm, address(sSafe), keccak256("elsewhere"), MIGRATION_HEAD_GENESIS);
        vm.expectRevert(abi.encodeWithSelector(HeadNotDeclared.selector, keccak256("elsewhere")));
        script.run();
    }

    /// `verify` accepts what `run()` wrote, against the live chain, and refuses a tampered artifact or a competing
    /// proposal at the proposal's nonce.
    function testVerifyRederivesTheTransactions() external {
        uint256[] memory slots = new uint256[](3);
        slots[0] = SLOTS;
        slots[1] = SLOTS;
        slots[2] = SLOTS;
        uint256 budget = splitBudget("verify");
        ProposePendingBundlesHarness script = harness("verify", three(), slots, type(uint256).max);
        script.setBudget(budget);
        uint256 nonce = sSafe.nonce();
        uint256 before = vm.snapshotState();
        script.run();
        SafeTx[] memory proposals = new SafeTx[](2);
        proposals[0] = LibSafeTx.bundleTx(partTxs("verify", 0));
        proposals[1] = LibSafeTx.bundleTx(partTxs("verify", 1));
        vm.revertToState(before);

        // The signer's queue holds the proposals themselves.
        string memory queue = string.concat(dir("verify"), "-queue.json");
        writeQueue(queue, proposals, nonce);
        uint256 atLive = vm.snapshotState();
        script.verify(dir("verify"));
        vm.revertToState(atLive);

        SafeTx[] memory competing = new SafeTx[](1);
        competing[0] = SafeTx({to: address(sSafe), value: 0, data: "", operation: Enum.Operation.Call});
        writeQueue(queue, competing, nonce);
        vm.expectPartialRevert(CompetingProposal.selector);
        script.verify(dir("verify"));

        writeQueue(queue, new SafeTx[](0), nonce);
        string memory part = string.concat(dir("verify"), "/part-1.json");
        (uint256 chainId, address safe, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(part));
        txs[0].data = abi.encodeWithSignature("burn(uint256)", SLOTS + 1);
        vm.writeFile(part, LibSafeTxBuilderJson.toJson(vm, safe, chainId, "tampered", txs));
        vm.expectRevert(abi.encodeWithSelector(LibSafeTxBuilderJson.ArtifactMismatch.selector, "data"));
        script.verify(dir("verify"));
    }

    /// `checkProposal` accepts a summary that still holds and refuses one whose queue, nonce or line head moved.
    function testCheckProposalRefusesWhatMoved() external {
        ProposePendingBundlesHarness script = harness("check", three(), noSlots(3), type(uint256).max);
        uint256 before = vm.snapshotState();
        script.run();
        vm.revertToState(before);
        script.checkProposal(dir("check"));

        string memory queue = string.concat(dir("check"), "-queue.json");
        SafeTx[] memory other = new SafeTx[](1);
        other[0] = SafeTx({to: address(sSafe), value: 0, data: "", operation: Enum.Operation.Call});
        writeQueue(queue, other, sSafe.nonce());
        vm.expectRevert(abi.encodeWithSelector(QueueChanged.selector, 0));
        script.checkProposal(dir("check"));
        writeQueue(queue, new SafeTx[](0), 0);

        uint256 atLive = vm.snapshotState();
        LibSafeFork.execute(vm, sSafe, other[0]);
        vm.expectPartialRevert(LiveNonceMoved.selector);
        script.checkProposal(dir("check"));
        vm.revertToState(atLive);

        LibTestRootLine.write(vm, address(sSafe), id("20990101-a"), MIGRATION_HEAD_GENESIS);
        vm.expectPartialRevert(LiveHeadMoved.selector);
        script.checkProposal(dir("check"));
    }

    /// `checkProposal` refuses a part whose Transaction Builder JSON is for another chain or another Safe.
    function testCheckProposalRefusesAPartForAnotherChainOrSafe() external {
        ProposePendingBundlesHarness script = harness("part", three(), noSlots(3), type(uint256).max);
        uint256 before = vm.snapshotState();
        script.run();
        vm.revertToState(before);
        string memory part = string.concat(dir("part"), "/part-0.json");
        (uint256 chainId, address safe, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(part));

        vm.writeFile(part, LibSafeTxBuilderJson.toJson(vm, safe, chainId + 1, "another chain", txs));
        vm.expectRevert(abi.encodeWithSelector(ProposalMismatch.selector, 0, "chainId"));
        script.checkProposal(dir("part"));

        vm.writeFile(part, LibSafeTxBuilderJson.toJson(vm, makeAddr("another Safe"), chainId, "another Safe", txs));
        vm.expectRevert(abi.encodeWithSelector(ProposalMismatch.selector, 0, "safe"));
        script.checkProposal(dir("part"));
    }

    /// `checkProposal` refuses a proposal whose `to` or `value` differs from its Transaction Builder JSON, even with
    /// the summary's hash recomputed to match.
    function testCheckProposalRefusesAnotherTargetOrValue() external {
        (ProposePendingBundlesHarness script, string memory written) = twoParts("target");
        string memory second = quoted(vm.toString(vm.parseJsonBytes32Array(written, ".partSafeTxHashes")[1]));
        SafeTx memory outer = SafeTx({
            to: makeAddr("other target"),
            value: 0,
            data: vm.parseJsonBytesArray(written, ".partData")[0],
            operation: Enum.Operation(vm.parseJsonUintArray(written, ".partOperation")[0])
        });
        address to = vm.parseJsonAddressArray(written, ".partTo")[1];
        SummaryEdit[] memory edits = new SummaryEdit[](2);
        edits[0] = SummaryEdit(
            ".partTo",
            pair(quoted(vm.toString(outer.to)), quoted(vm.toString(to))),
            ".partSafeTxHashes",
            pair(quoted(vm.toString(LibSafeTx.safeTxHash(sSafe, outer, sSafe.nonce()))), second),
            abi.encodeWithSelector(ProposalMismatch.selector, 0, "outer")
        );
        outer.to = vm.parseJsonAddressArray(written, ".partTo")[0];
        outer.value = 1;
        edits[1] = SummaryEdit(
            ".partValue",
            pair("1", "0"),
            ".partSafeTxHashes",
            pair(quoted(vm.toString(LibSafeTx.safeTxHash(sSafe, outer, sSafe.nonce()))), second),
            abi.encodeWithSelector(ProposalMismatch.selector, 0, "outer")
        );
        assertEditsRefused(script, "target", written, edits, true);
    }

    /// `checkProposal` checks every proposal, not only the first.
    function testCheckProposalChecksTheSecondPart() external {
        (ProposePendingBundlesHarness script, string memory written) = twoParts("second-part");
        uint256 nonce = sSafe.nonce();
        string memory first = quoted(vm.toString(vm.parseJsonBytes32Array(written, ".partSafeTxHashes")[0]));
        SafeTx memory outer = SafeTx({
            to: vm.parseJsonAddressArray(written, ".partTo")[1],
            value: 0,
            data: hex"1234",
            operation: Enum.Operation(vm.parseJsonUintArray(written, ".partOperation")[1])
        });
        SummaryEdit[] memory edits = new SummaryEdit[](3);
        edits[0] = edit(
            ".partSafeTxHashes",
            pair(first, quoted(vm.toString(keccak256("other")))),
            abi.encodeWithSelector(ProposalMismatch.selector, 1, "safeTxHash")
        );
        edits[1] = SummaryEdit(
            ".partData",
            pair(quoted(vm.toString(vm.parseJsonBytesArray(written, ".partData")[0])), quoted("0x1234")),
            ".partSafeTxHashes",
            pair(first, quoted(vm.toString(LibSafeTx.safeTxHash(sSafe, outer, nonce + 1)))),
            abi.encodeWithSelector(ProposalMismatch.selector, 1, "data")
        );
        edits[2] = edit(
            ".partNonces",
            pair(vm.toString(nonce), vm.toString(nonce + 2)),
            abi.encodeWithSelector(ProposalMismatch.selector, 1, "nonce")
        );
        assertEditsRefused(script, "second-part", written, edits, true);
    }

    /// `checkProposal` refuses a live queue that differs from the authored one only in a nonce, or that is shorter
    /// or longer than it, naming the first entry that differs.
    function testCheckProposalRefusesEveryQueueDifference() external {
        ProposePendingBundlesHarness script = harness("queue-diff", three(), noSlots(3), type(uint256).max);
        uint256 nonce = sSafe.nonce();
        SafeTx[] memory queued = new SafeTx[](2);
        queued[0] = SafeTx({to: address(sSafe), value: 0, data: "", operation: Enum.Operation.Call});
        queued[1] = queued[0];
        string memory queue = string.concat(dir("queue-diff"), "-queue.json");
        writeQueue(queue, queued, nonce);
        uint256 before = vm.snapshotState();
        script.run();
        vm.revertToState(before);
        script.checkProposal(dir("queue-diff"));
        string memory authored = vm.readFile(queue);

        // The same hashes, the second at another nonce.
        vm.writeJson(string.concat("[", vm.toString(nonce), ",", vm.toString(nonce + 5), "]"), queue, ".nonce");
        vm.expectRevert(abi.encodeWithSelector(QueueChanged.selector, 1));
        script.checkProposal(dir("queue-diff"));
        vm.writeFile(queue, authored);

        // One queued transaction deleted from the service.
        SafeTx[] memory shorter = new SafeTx[](1);
        shorter[0] = queued[0];
        writeQueue(queue, shorter, nonce);
        vm.expectRevert(abi.encodeWithSelector(QueueChanged.selector, 1));
        script.checkProposal(dir("queue-diff"));

        // One more queued after authoring.
        SafeTx[] memory longer = new SafeTx[](3);
        longer[0] = queued[0];
        longer[1] = queued[1];
        longer[2] = queued[0];
        writeQueue(queue, longer, nonce);
        vm.expectRevert(abi.encodeWithSelector(QueueChanged.selector, 2));
        script.checkProposal(dir("queue-diff"));
    }

    /// The default budget is the least of the EIP-7825 cap, the block gas limit and, on HyperEVM, its small blocks'
    /// limit, less the headroom.
    function testTheBudgetFollowsTheBlockGasLimit() external pure {
        assertEq(LibPendingBundles.txGasBudget(CHAIN_ID, 36_000_000), 15_099_494, "the cap binds");
        assertEq(LibPendingBundles.txGasBudget(CHAIN_ID, 2_000_000), 1_800_000, "a small block binds");
        assertEq(
            LibPendingBundles.txGasBudget(LibSafeInvariants.HYPEREVM_CHAIN_ID, 30_000_000),
            2_700_000,
            "a HyperEVM big block does not"
        );
    }

    /// The proposer's address comes from the public key of its KMS key version and must be the one configured; its
    /// signature of a hash comes from the DER signature KMS returns, high `s` or low, as `r || s || v` with `s` low,
    /// recovering the proposer from the hash itself, and one that recovers another signer is refused.
    function testTheProposerSignsTheHashThroughKms() external {
        Vm.Wallet memory wallet = vm.createWallet("proposer");
        ProposePendingBundlesHarness script = new ProposePendingBundlesHarness("", "", 0);
        bytes memory publicKey =
            abi.encodePacked(LibProposerSignature.SPKI_PREFIX, bytes32(wallet.publicKeyX), bytes32(wallet.publicKeyY));
        assertEq(script.proposerAddress(publicKey, wallet.addr), wallet.addr, "the key's address");
        address other = vm.createWallet("other").addr;
        vm.expectRevert(abi.encodeWithSelector(UnexpectedProposer.selector, other, wallet.addr));
        script.proposerAddress(publicKey, other);

        bytes32 hash = keccak256("a proposal");
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(wallet, hash);
        bytes memory expected = abi.encodePacked(r, s, v);
        assertEq(script.proposerSignature(hash, der(r, s), wallet.addr), expected, "from a low s");
        bytes32 high = bytes32(LibProposerSignature.N - uint256(s));
        assertEq(script.proposerSignature(hash, der(r, high), wallet.addr), expected, "from a high s");
        vm.expectRevert(abi.encodeWithSelector(ProposerNotRecovered.selector, other));
        script.proposerSignature(hash, der(r, s), other);
    }

    /// `r` and `s` as the DER ECDSA signature KMS returns: two minimal INTEGERs in a SEQUENCE.
    function der(bytes32 r, bytes32 s) internal pure returns (bytes memory) {
        bytes memory body = abi.encodePacked(derInteger(r), derInteger(s));
        return abi.encodePacked(bytes1(0x30), uint8(body.length), body);
    }

    function derInteger(bytes32 value) internal pure returns (bytes memory) {
        uint256 skip = 0;
        while (skip < 31 && value[skip] == 0) {
            skip++;
        }
        bool pad = uint8(value[skip]) >= 0x80;
        bytes memory body = new bytes(32 - skip + (pad ? 1 : 0));
        for (uint256 i = skip; i < 32; i++) {
            body[i - skip + (pad ? 1 : 0)] = value[i];
        }
        return abi.encodePacked(bytes1(0x02), uint8(body.length), body);
    }

    /// The build artifact under `out/` of the contract deployed at `instance`, which `BuildMigrations.discover`
    /// selected as `path`'s declaring contract: the one artifact whose deployment has its code.
    function declaringArtifact(string memory path, address instance) internal returns (string memory found) {
        string memory name = vm.replace(path, "script/", "");
        Vm.DirEntry[] memory entries = vm.readDir(string.concat("out/", name), 1);
        uint256 matches = 0;
        for (uint256 e = 0; e < entries.length; e++) {
            string[] memory segments = vm.split(entries[e].path, "/");
            string[] memory stem = vm.split(segments[segments.length - 1], ".json");
            if (stem.length != 2 || bytes(stem[1]).length != 0) continue;
            if (vm.parseJsonBytes(vm.readFile(entries[e].path), ".bytecode.object").length == 0) continue;
            if (vm.deployCode(string.concat(name, ":", stem[0])).codehash != instance.codehash) continue;
            found = entries[e].path;
            matches++;
        }
        assertEq(matches, 1, string.concat(path, ": one artifact is the declaring contract's"));
    }

    /// Every migration a chain declares after the V5 backfill, the ones the combiner may find pending, is a script it
    /// can author: its declaring contract, the one the combiner calls, is a `SafeBundleScript`, whose `run()` takes
    /// nothing and returns the `safeTxHash` of the Safe transaction it executes, and whose `verify(string)` signers
    /// run. Nothing else registers a script with the combiner. The backfill records every migration before it on every
    /// chain.
    function testEveryMigrationToRunIsACombinableScript() external {
        SupportedNetwork[] memory networks = LibStoxMigrations.lineNetworks();
        BuildMigrations build = new BuildMigrations();
        uint256 checked = 0;
        for (uint256 c = 0; c < networks.length; c++) {
            (string[] memory paths, ScriptDeclaration[] memory declared, address[] memory instances) =
                build.discover("script", networks[c].chainId);
            uint256[] memory pendingAfterBackfill =
                LibPendingBundles.pendingAfter(declared, LibStoxMigrations.BACKFILL_MIGRATION_REGISTRY_V5);
            for (uint256 j = 0; j < pendingAfterBackfill.length; j++) {
                uint256 i = pendingAfterBackfill[j];
                string[] memory command = new string[](4);
                command[0] = "jq";
                command[1] = "-e";
                command[2] = string.concat(
                    "[.abi[] | select(.type == \"function\")] as $f",
                    " | ($f | any(.name == \"run\" and (.inputs | length) == 0 and [.outputs[].type] == [\"bytes32\"]",
                    " and .stateMutability == \"nonpayable\"))",
                    " and ($f | any(.name == \"verify\" and [.inputs[].type] == [\"string\"]))"
                );
                command[3] = declaringArtifact(paths[i], instances[i]);
                assertEq(vm.tryFfi(command).exitCode, 0, paths[i]);
                checked++;
            }
        }
        assertGt(checked, 0, "some migration to run");
    }
}
