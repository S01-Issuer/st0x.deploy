// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibSafeFork} from "rain-deploy-0.1.58/src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.58/src/lib/LibSafeTx.sol";

import {
    ChainLink,
    MigrationChainAuthoredNothing,
    MigrationChainHashMismatch,
    MigrationChainNonceMismatch,
    MigrationChainNonceTaken,
    MigrationChainNotChainable,
    MigrationChainQueueMissing,
    MigrationChainQueuedProposalMismatch,
    MigrationChainSummaryMalformed,
    MigrationChainTargetNotAhead,
    MigrationChainUnknownScript
} from "../../script/20261213-author-migration-chain.s.sol";
import {SafeQueueHashMismatch, SafeQueueNonceMismatch} from "../../src/lib/LibStoxSafeQueue.sol";
import {IChainedScript} from "../../script/MigrationChainScripts.sol";
import {SafeNotBeaconInitialOwnerDelegate} from "../../script/20261022-bind-beacon-initial-owner.s.sol";
import {ZerogOrchestratorRolesNotReady} from "../../script/20261123-execute-zerog-orchestrator-roles.s.sol";
import {LibStoxMigrations, UnexpectedMigrationLine} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibZerogOrchestratorRoles} from "../../src/lib/LibZerogOrchestratorRoles.sol";
import {LibTestConfigRegistryDelegates} from "../lib/LibTestConfigRegistryDelegates.sol";
import {MigrationChainTest} from "../abstract/MigrationChainTest.sol";
import {AuthorMigrationChainHarness} from "./AuthorMigrationChainHarness.sol";
import {ZerogRootLineFixture} from "./ZerogRootLineFixture.sol";

/// @title AuthorMigrationChainZerogTest
/// @notice The migration chain on 0G, from the line at the orchestrator roles' schedule (Safe nonce 7) as the
/// signers land it: the tQSEP record onward, each artifact equal to its script's own run once the ones before it
/// have executed, stopping where a migration cannot be pre-simulated.
contract AuthorMigrationChainZerogTest is ZerogRootLineFixture, MigrationChainTest {
    string internal constant QSEP = "20261111-qsep-set-fleet-authoriser";
    string internal constant EXECUTE_ROLES = "20261123-execute-zerog-orchestrator-roles";
    string internal constant BIND_BEACON = "20261022-bind-beacon-initial-owner";
    string internal constant ANT_ZEROSTACK = "20261208-create-zerog-ant-zerostack";

    function setUp() external {
        forkZerogAtTheTokenRecord();
        landZerogLineBefore(LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER);
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES, "line at the schedule");
        assertEq(zerogSafe().nonce(), 7, "Safe at nonce 7");
    }

    /// @dev The orchestrator roles' batch ready, and the registry root allowing the 0G Safe its bindings.
    function readyEverything() internal {
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        LibTestConfigRegistryDelegates.approveUnscoped(vm, address(zerogSafe()));
    }

    /// The timelock execute whose delay has not passed stops the chain; the tQSEP record before it is written, and
    /// the summary names the stop and its revert.
    function testStopsAtATimelockExecuteBeforeItsDelay() external {
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-delay");
        ChainLink[] memory links = chain.run();
        assertEq(links.length, 1, "only the tQSEP record");
        assertEq(links[0].script, QSEP, "tQSEP first");
        assertEq(links[0].nonce, 7, "at the live nonce");
        assertTrue(links[0].recordOnly, "the record alone on 0G");
        assertTrue(vm.exists(string.concat(chain.callOutDir(), "/01-", QSEP, "-16661-nonce7.json")), "artifact");

        string memory summary = vm.readFile(chain.callSummaryPath());
        assertEq(vm.parseJsonString(summary, ".stoppedAt"), EXECUTE_ROLES, "stopped at the execute");
        bytes32 id = LibZerogOrchestratorRoles.operationId(zerogTimelock());
        assertEq(
            vm.parseJsonBytes(summary, ".stopReason"),
            abi.encodeWithSelector(ZerogOrchestratorRolesNotReady.selector, id, true, false),
            "the execute's refusal"
        );
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER, "fork left at the record");
    }

    /// A binding the registry root has not allowed the Safe to write stops the chain at the binding.
    function testStopsAtABindingTheRootHasNotAllowed() external {
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        LibTestConfigRegistryDelegates.revokeUnscoped(vm, address(zerogSafe()));
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-binding");
        ChainLink[] memory links = chain.run();
        assertEq(links.length, 2, "the tQSEP record and the execute");
        assertEq(links[1].script, EXECUTE_ROLES, "the execute second");
        assertFalse(links[1].recordOnly, "the execute carries the batch");
        string memory summary = vm.readFile(chain.callSummaryPath());
        assertEq(vm.parseJsonString(summary, ".stoppedAt"), BIND_BEACON, "stopped at the binding");
        assertEq(
            vm.parseJsonBytes(summary, ".stopReason"),
            abi.encodeWithSelector(SafeNotBeaconInitialOwnerDelegate.selector, address(zerogSafe())),
            "the binding's refusal"
        );
    }

    /// A chain that cannot author its first migration refuses, naming it.
    function testAuthoringNothingRefuses() external {
        landZerogLineThrough(LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER);
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-nothing");
        bytes32 id = LibZerogOrchestratorRoles.operationId(zerogTimelock());
        vm.expectRevert(
            abi.encodeWithSelector(
                MigrationChainAuthoredNothing.selector,
                LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER,
                EXECUTE_ROLES,
                abi.encodeWithSelector(ZerogOrchestratorRolesNotReady.selector, id, true, false)
            )
        );
        chain.run();
    }

    /// A target already behind the head refuses.
    function testATargetBehindTheHeadRefuses() external {
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-behind");
        string memory schedule = "20261123-schedule-zerog-orchestrator-roles";
        vm.expectRevert(abi.encodeWithSelector(MigrationChainTargetNotAhead.selector, schedule));
        chain.runThrough(schedule);
    }

    /// Through tANT and tZSTK: nine artifacts at nonces 7 to 15, each the hash and the bytes its script's own run
    /// writes once the ones before it have executed, and every one verified in order.
    function testChainsThroughTheTargetAsTheSingleRunsWould() external {
        readyEverything();
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-target");
        uint256 start = vm.snapshotState();
        ChainLink[] memory links = chain.runThrough(ANT_ZEROSTACK);
        assertEq(links.length, 9, "tQSEP through tANT and tZSTK");
        assertEq(links[0].script, QSEP, "tQSEP first");
        assertEq(links[8].script, ANT_ZEROSTACK, "the target last");
        assertConsecutiveNonces(links, 7);
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK, "fork at the target");

        assertTrue(vm.revertToState(start), "rewound to the start");
        bytes32[] memory verified = chain.verify(chain.callSummaryPath());
        for (uint256 i = 0; i < links.length; i++) {
            assertEq(verified[i], links[i].safeTxHash, "verified hash");
        }

        assertTrue(vm.revertToStateAndDelete(start), "rewound to the start");
        assertEachIsTheSingleRun(chain, links);
    }

    /// `verify` refuses a summary that skips a migration (its nonces are not consecutive), and one that swaps two even with their nonces swapped
    /// too: the root line refuses the migration out of turn.
    function testVerifyRefusesASkippedOrReorderedMigration() external {
        readyEverything();
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-order");
        uint256 start = vm.snapshotState();
        ChainLink[] memory links = chain.runThrough(BIND_BEACON);
        assertEq(links.length, 3, "three links");

        ChainLink[] memory skipped = new ChainLink[](2);
        skipped[0] = links[0];
        skipped[1] = links[2];
        string memory skippedPath = writeSummary(chain, skipped, "skipped");
        assertTrue(vm.revertToState(start), "rewound");
        vm.expectRevert(abi.encodeWithSelector(MigrationChainSummaryMalformed.selector));
        chain.verify(skippedPath);

        ChainLink[] memory swapped = new ChainLink[](3);
        (swapped[0], swapped[1], swapped[2]) = (links[1], links[0], links[2]);
        (swapped[0].nonce, swapped[1].nonce) = (links[0].nonce, links[1].nonce);
        string memory swappedPath = writeSummary(chain, swapped, "swapped");
        assertTrue(vm.revertToState(start), "rewound");
        vm.expectRevert(
            abi.encodeWithSelector(
                UnexpectedMigrationLine.selector, LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES
            )
        );
        chain.verify(swappedPath);

        // Artifact 2 alone, with artifact 1 not executed, refuses under its own script's `verify`.
        assertTrue(vm.revertToStateAndDelete(start), "rewound");
        IChainedScript executeRoles = single(EXECUTE_ROLES, string.concat(chain.callOutDir(), "/unused.json"));
        string memory second = string.concat(chain.callOutDir(), "/", links[1].artifact);
        vm.expectRevert(
            abi.encodeWithSelector(
                UnexpectedMigrationLine.selector, LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES
            )
        );
        executeRoles.verify(second);
    }

    /// The chain authors on top of the Safe queue: with the tQSEP record queued at 7, it starts at 8.
    function testRunAuthorsOnTopOfTheQueue() external {
        readyEverything();
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-queue");
        uint256 start = vm.snapshotState();
        ChainLink[] memory first = chain.runThrough(QSEP);
        string memory queue = queueOfLinks(chain, first, "queue");
        assertTrue(vm.revertToState(start), "rewound");
        chain.setQueuePath(queue);
        ChainLink[] memory links = chain.runThrough(BIND_BEACON);
        assertEq(links.length, 2, "after the queued record");
        assertEq(links[0].script, EXECUTE_ROLES, "the execute first");
        assertEq(links[0].nonce, 8, "at the nonce after the queue");

        // The queue records the target, so the target is refused before any artifact is written.
        assertTrue(vm.revertToStateAndDelete(start), "rewound");
        chain.setQueuePath(queue);
        vm.expectRevert(abi.encodeWithSelector(MigrationChainTargetNotAhead.selector, QSEP));
        chain.runThrough(QSEP);
        // Nothing was removed or written: the queue file, the two artifacts, and their summary.
        assertEq(vm.readDir(chain.callOutDir()).length, 4, "the out dir is untouched");
        assertTrue(vm.exists(string.concat(chain.callOutDir(), "/", links[1].artifact)), "the artifacts stay");
    }

    /// A queue of `unrelated` at 7, the links' own proposals, and `unrelated` again after the last of them.
    function busyQueue(
        AuthorMigrationChainHarness chain,
        ChainLink[] memory links,
        SafeTx memory unrelated,
        string memory name
    ) internal returns (string memory path, uint256 beyond) {
        (SafeTx[] memory own, uint256[] memory ownNonces, bytes32[] memory ownHashes) = linkQueue(chain, links);
        uint256 n = own.length + 2;
        SafeTx[] memory txns = new SafeTx[](n);
        uint256[] memory nonces = new uint256[](n);
        bytes32[] memory hashes = new bytes32[](n);
        (txns[0], nonces[0], hashes[0]) = (unrelated, 7, LibSafeTx.safeTxHash(zerogSafe(), unrelated, 7));
        for (uint256 i = 0; i < own.length; i++) {
            (txns[i + 1], nonces[i + 1], hashes[i + 1]) = (own[i], ownNonces[i], ownHashes[i]);
        }
        beyond = ownNonces[own.length - 1] + 1;
        (txns[n - 1], nonces[n - 1]) = (unrelated, beyond);
        hashes[n - 1] = LibSafeTx.safeTxHash(zerogSafe(), unrelated, beyond);
        path = writeQueue(chain, name, txns, nonces, hashes);
        // A second queue whose last transaction states a hash its fields do not give.
        hashes[n - 1] = bytes32(0);
        writeQueue(chain, string.concat(name, "-spoiled"), txns, nonces, hashes);
    }

    /// `verify` executes an unrelated transaction queued below the first artifact, compares the chain's own
    /// proposals, and ignores a transaction queued after the last artifact.
    function testVerifyExecutesAQueuedTransactionBeforeTheArtifacts() external {
        readyEverything();
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-queue-ahead");
        uint256 start = vm.snapshotState();
        SafeTx memory unrelated = SafeTx({to: address(zerogSafe()), value: 0, data: "", operation: Enum.Operation.Call});
        SafeTx[] memory one = new SafeTx[](1);
        one[0] = unrelated;
        uint256[] memory oneNonce = new uint256[](1);
        oneNonce[0] = 7;
        bytes32[] memory oneHash = new bytes32[](1);
        oneHash[0] = LibSafeTx.safeTxHash(zerogSafe(), unrelated, 7);
        chain.setQueuePath(writeQueue(chain, "ahead", one, oneNonce, oneHash));
        ChainLink[] memory links = chain.runThrough(BIND_BEACON);
        assertEq(links[0].nonce, 8, "authored after the queued transaction");

        (string memory busy, uint256 beyond) = busyQueue(chain, links, unrelated, "busy");
        string memory summary = chain.callSummaryPath();
        assertTrue(vm.revertToState(start), "rewound");

        chain.setQueuePath(busy);
        bytes32[] memory verified = chain.verify(summary);
        for (uint256 i = 0; i < links.length; i++) {
            assertEq(verified[i], links[i].safeTxHash, "verified after the queued transaction");
        }
        assertEq(zerogSafe().nonce(), beyond, "the queued transaction and every artifact applied, not the one after");

        // A transaction after the last artifact is not executed, but it must still hash to its stated hash.
        assertTrue(vm.revertToStateAndDelete(start), "rewound");
        chain.setQueuePath(string.concat(chain.callOutDir(), "/busy-spoiled.json"));
        vm.expectRevert(
            abi.encodeWithSelector(
                SafeQueueHashMismatch.selector, beyond, bytes32(0), LibSafeTx.safeTxHash(zerogSafe(), unrelated, beyond)
            )
        );
        chain.verify(summary);
    }

    /// A queue that does not start at the live nonce refuses.
    function testRunRefusesAQueueOffTheLiveNonce() external {
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-queue-off");
        vm.createDir(chain.callOutDir(), true);
        SafeTx[] memory txns = new SafeTx[](1);
        txns[0] = SafeTx({to: address(zerogSafe()), value: 0, data: "", operation: Enum.Operation.Call});
        uint256[] memory nonces = new uint256[](1);
        nonces[0] = 8;
        chain.setQueuePath(writeQueue(chain, "queue", txns, nonces, new bytes32[](1)));
        vm.expectRevert(abi.encodeWithSelector(SafeQueueNonceMismatch.selector, 7, 8));
        chain.run();
    }

    /// `verify` checks the chain's own proposals in the queue against the artifacts, and refuses another proposal at
    /// an artifact's nonce.
    function testVerifyChecksQueuedProposals() external {
        readyEverything();
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-proposals");
        uint256 start = vm.snapshotState();
        ChainLink[] memory links = chain.runThrough(BIND_BEACON);
        string memory proposals = queueOfLinks(chain, links, "proposals");
        (SafeTx[] memory txns, uint256[] memory nonces, bytes32[] memory hashes) = linkQueue(chain, links);
        txns[1] = SafeTx({to: address(zerogSafe()), value: 0, data: "", operation: Enum.Operation.Call});
        hashes[1] = LibSafeTx.safeTxHash(zerogSafe(), txns[1], 8);
        string memory another = writeQueue(chain, "another", txns, nonces, hashes);
        assertTrue(vm.revertToState(start), "rewound");

        chain.setQueuePath(proposals);
        bytes32[] memory verified = chain.verify(chain.callSummaryPath());
        assertEq(verified[2], links[2].safeTxHash, "all three verified with the proposals queued");

        assertTrue(vm.revertToStateAndDelete(start), "rewound");
        chain.setQueuePath(another);
        string memory summary = chain.callSummaryPath();
        vm.expectRevert(
            abi.encodeWithSelector(MigrationChainQueuedProposalMismatch.selector, 8, hashes[1], links[1].safeTxHash)
        );
        chain.verify(summary);
    }

    /// `verify` refuses a queued proposal whose fields do not hash to its stated hash, a queue with a nonce gap, and
    /// a queue path with no file.
    function testVerifyRefusesABadQueue() external {
        readyEverything();
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-bad-queue");
        uint256 start = vm.snapshotState();
        ChainLink[] memory links = chain.runThrough(BIND_BEACON);
        (SafeTx[] memory txns, uint256[] memory nonces, bytes32[] memory hashes) = linkQueue(chain, links);
        txns[1].data = hex"00";
        string memory kept = writeQueue(chain, "kept-hash", txns, nonces, hashes);
        bytes32 fields = LibSafeTx.safeTxHash(zerogSafe(), txns[1], 8);
        (txns, nonces, hashes) = linkQueue(chain, links);
        nonces[1] = 9;
        string memory gap = writeQueue(chain, "gap", txns, nonces, hashes);
        string memory summary = chain.callSummaryPath();
        string memory missing = string.concat(chain.callOutDir(), "/no-queue.json");
        assertTrue(vm.revertToStateAndDelete(start), "rewound");

        chain.setQueuePath(kept);
        vm.expectRevert(abi.encodeWithSelector(SafeQueueHashMismatch.selector, 8, links[1].safeTxHash, fields));
        chain.verify(summary);

        chain.setQueuePath(gap);
        vm.expectRevert(abi.encodeWithSelector(SafeQueueNonceMismatch.selector, 8, 9));
        chain.verify(summary);

        chain.setQueuePath(missing);
        vm.expectRevert(abi.encodeWithSelector(MigrationChainQueueMissing.selector, missing));
        chain.verify(summary);
    }

    /// `verify` skips the artifacts the live chain has executed, and refuses one whose nonce something else took.
    function testVerifySkipsAnExecutedPrefixAndRefusesATakenNonce() external {
        readyEverything();
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-prefix");
        uint256 start = vm.snapshotState();
        ChainLink[] memory links = chain.runThrough(BIND_BEACON);

        assertTrue(vm.revertToState(start), "rewound");
        LibSafeFork.executeBundle(vm, zerogSafe(), bundle(string.concat(chain.callOutDir(), "/", links[0].artifact)));
        bytes32[] memory verified = chain.verify(chain.callSummaryPath());
        for (uint256 i = 0; i < links.length; i++) {
            assertEq(verified[i], links[i].safeTxHash, "hash");
        }

        assertTrue(vm.revertToStateAndDelete(start), "rewound");
        LibSafeFork.execute(
            vm, zerogSafe(), SafeTx({to: address(zerogSafe()), value: 0, data: "", operation: Enum.Operation.Call})
        );
        string memory summary = chain.callSummaryPath();
        vm.expectRevert(abi.encodeWithSelector(MigrationChainNonceTaken.selector, 1, 7));
        chain.verify(summary);
    }

    /// `verify` refuses an empty summary and a summary hash its script does not derive.
    function testVerifyRefusesABadSummary() external {
        readyEverything();
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-summary");
        uint256 start = vm.snapshotState();
        ChainLink[] memory links = chain.runThrough(EXECUTE_ROLES);
        string memory empty = writeSummary(chain, new ChainLink[](0), "empty");
        bytes32 real = links[0].safeTxHash;
        links[0].safeTxHash = bytes32(uint256(1));
        string memory flipped = writeSummary(chain, links, "flipped");
        links[0].safeTxHash = real;
        links[0].nonce += 2;
        links[1].nonce += 2;
        string memory ahead = writeSummary(chain, links, "ahead");
        assertTrue(vm.revertToStateAndDelete(start), "rewound");
        vm.expectRevert(abi.encodeWithSelector(MigrationChainSummaryMalformed.selector));
        chain.verify(empty);
        vm.expectRevert(abi.encodeWithSelector(MigrationChainHashMismatch.selector, 1, real, bytes32(uint256(1))));
        chain.verify(flipped);
        vm.expectRevert(abi.encodeWithSelector(MigrationChainNonceMismatch.selector, 1, 7, 9));
        chain.verify(ahead);
        string memory summary = chain.callSummaryPath();
        vm.chainId(1);
        vm.expectRevert(abi.encodeWithSelector(MigrationChainSummaryMalformed.selector));
        chain.verify(summary);
    }

    /// A target the chain has no script for refuses before authoring anything.
    function testAnUnknownTargetRefuses() external {
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-unknown");
        vm.expectRevert(abi.encodeWithSelector(MigrationChainUnknownScript.selector, "20991231-nothing"));
        chain.runThrough("20991231-nothing");
    }

    /// A migration in `migrations.json` the chain has no script for stops the chain, not ends it as caught up.
    function testStopsAtAMigrationItCannotAuthor() external {
        readyEverything();
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-not-chainable");
        chain.leaveOut(BIND_BEACON);
        ChainLink[] memory links = chain.run();
        assertEq(links.length, 2, "the tQSEP record and the execute");
        string memory summary = vm.readFile(chain.callSummaryPath());
        string memory script = string.concat("script/", BIND_BEACON, ".s.sol");
        assertEq(vm.parseJsonString(summary, ".stoppedAt"), script, "stopped at the binding");
        assertEq(
            vm.parseJsonBytes(summary, ".stopReason"),
            abi.encodeWithSelector(MigrationChainNotChainable.selector, script),
            "not chainable"
        );
    }

    /// The tQSEP record, alone on 0G, is labelled record-only; the execute that carries the batch is not.
    function testRecordOnlyFollowsTheBundleContent() external {
        readyEverything();
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("zerog-record-only");
        ChainLink[] memory links = chain.runThrough(EXECUTE_ROLES);
        assertTrue(links[0].recordOnly, "record alone");
        assertEq(links[0].transactions, 1, "one transaction");
        assertFalse(links[1].recordOnly, "the execute acts");
    }
}
