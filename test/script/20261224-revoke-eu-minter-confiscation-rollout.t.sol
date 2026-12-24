// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {SafeBundleScript} from "rain-deploy-0.1.62/src/abstract/SafeBundleScript.sol";
import {LibSafe} from "rain-deploy-0.1.62/src/lib/LibSafe.sol";
import {LibTimelockController} from "rain-deploy-0.1.62/src/lib/LibTimelockController.sol";
import {LibSafeInvariants, UnsupportedChainForTokenOwnerSafe} from "../../src/lib/LibSafeInvariants.sol";
import {AccountStillHoldsRole, RevokePending} from "../../src/lib/LibTimelockRoleRevoke.sol";
import {ExecuteRevokeEuMinterConfiscationHarness} from "./ExecuteRevokeEuMinterConfiscationHarness.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {LibSafeFork} from "rain-deploy-0.1.62/src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.62/src/lib/LibSafeTxBuilderJson.sol";
import {
    EuConfiscationAdminMismatch,
    EuConfiscationOperationConsumed,
    EuConfiscationOperationNotPending,
    EuConfiscationRescheduleNotAtSchedule,
    EuConfiscationRescheduleRegistered,
    EuConfiscationNoRetainedGrant
} from "../../script/20261224-schedule-revoke-eu-minter-confiscation.s.sol";
import {
    EuConfiscationOperationNotReady,
    EuConfiscationExecutorHoldsRole,
    EuConfiscationOperationNotDone
} from "../../script/20261224-execute-revoke-eu-minter-confiscation.s.sol";
import {
    LibAuthoriserInvariants,
    RoleGrant,
    ExpectedGrantMissing,
    EuAuthoriserNotReady
} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibStoxMigrations, UnexpectedMigrationLine} from "../../src/lib/LibStoxMigrations.sol";
import {LibLocalProdState} from "../lib/LibLocalProdState.sol";
import {ScheduleRevokeEuMinterConfiscationHarness} from "./ScheduleRevokeEuMinterConfiscationHarness.sol";
import {RevokeEuMinterConfiscationFixture} from "./RevokeEuMinterConfiscationFixture.sol";

contract RevokeEuMinterConfiscationRolloutTest is RevokeEuMinterConfiscationFixture {
    function testExactPayloadAndFullDelay() external {
        SafeTx[] memory txs = schedule.callAuthorBundle();
        assertEq(txs.length, 2);
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = expectedBatch();
        assertEq(txs[0].to, address(controller));
        assertEq(txs[0].value, 0);
        assertEq(uint8(txs[0].operation), uint8(Enum.Operation.Call));
        assertEq(
            txs[0].data,
            abi.encodeCall(
                TimelockController.scheduleBatch,
                (targets, values, payloads, bytes32(0), keccak256("st0x.revoke-eu-minter-confiscation"), 48 hours)
            )
        );
        landSchedule();
        assertEq(controller.getTimestamp(operationId()), block.timestamp + 48 hours);
        vm.expectPartialRevert(TimelockController.TimelockUnexpectedOperationState.selector);
        executeBatch();
        vm.warp(block.timestamp + 48 hours - 1);
        vm.expectPartialRevert(TimelockController.TimelockUnexpectedOperationState.selector);
        executeBatch();
        vm.warp(block.timestamp + 1);
        executeBatch();
        assertTrue(controller.isOperationDone(operationId()));
        executor.callPreflight();
        assertEq(executor.callAuthorBundle().length, 1);
        LibSafeFork.executeBundle(vm, chainSafe, executor.callAuthorBundle());
        executor.callAssertPostState();
        assertFinalMap();
    }

    function testSixChainLifecycleAndUnchangedGrantMatrix() external {
        uint256[] memory chains = LibLocalProdState.chainIds();
        uint256 clean = emptyState;
        for (uint256 i = 0; i < chains.length; i++) {
            vm.revertToState(clean);
            clean = vm.snapshotState();
            prepareChain(chains[i]);
            address unrelated = makeAddr("unrelated");
            vm.prank(address(controller));
            eu.grantRole(keccak256("DEPOSIT"), unrelated);
            bool[] memory before = grantMatrix(unrelated);
            landSchedule();
            vm.warp(controller.getTimestamp(operationId()));
            executor.execute();
            executor.callPreflight();
            SafeTx[] memory txs = executor.callAuthorBundle();
            assertEq(txs.length, 1);
            (address registry, bytes memory data) = LibStoxMigrations.recordCall(executor.declaration(block.chainid));
            assertEq(txs[0].to, registry);
            assertEq(txs[0].value, 0);
            assertEq(uint8(txs[0].operation), uint8(Enum.Operation.Call));
            assertEq(txs[0].data, data);
            LibSafeFork.executeBundle(vm, chainSafe, txs);
            executor.callAssertPostState();
            assertEq(LibStoxMigrations.head(), LibStoxMigrations.EXECUTE_REVOKE_EU_MINTER_CONFISCATION);
            assertTrue(controller.isOperationDone(operationId()));
            assertTrue(eu.hasRole(keccak256("DEPOSIT"), unrelated));
            assertOnlyConfiscationChanged(before, unrelated);
            assertFinalMap();
        }
    }

    function testOnlyOneGrantRemainsAndAbsentRevocationIsANoop() external {
        for (uint256 i = 0; i < 2; i++) {
            uint256 before = vm.snapshotState();
            revokeOutsideBatch(i == 0 ? SHARES : RECEIPT);
            landSchedule();
            vm.warp(controller.getTimestamp(operationId()));
            executeBatch();
            assertFinalMap();
            vm.revertToState(before);
        }
    }

    function testBothAbsentHaveBothRecordOnlyPathsOnEveryChain() external {
        uint256[] memory chains = LibLocalProdState.chainIds();
        uint256 clean = emptyState;
        for (uint256 i = 0; i < chains.length; i++) {
            vm.revertToState(clean);
            clean = vm.snapshotState();
            prepareChain(chains[i]);
            revokeOutsideBatch(SHARES);
            revokeOutsideBatch(RECEIPT);
            assertEq(schedule.callAuthorBundle().length, 1);
            landSchedule();
            assertFalse(controller.isOperation(operationId()));
            executor.callPreflight();
            assertEq(executor.callAuthorBundle().length, 1);
            LibSafeFork.executeBundle(vm, chainSafe, executor.callAuthorBundle());
            executor.callAssertPostState();
            assertFinalMap();
        }
    }

    function testMatchingPendingAndReadyScheduleReusesBatch() external {
        scheduleBatch(72 hours);
        assertEq(schedule.callAuthorBundle().length, 1);
        landSchedule();
        schedule.callAssertReversible();
        assertTrue(controller.isOperationPending(operationId()));
        assertTrue(eu.hasRole(SHARES, minter));
        assertEq(controller.getTimestamp(operationId()), block.timestamp + 72 hours);
        vm.warp(controller.getTimestamp(operationId()));
        assertTrue(controller.isOperationReady(operationId()));
    }

    function testScheduleCanBeRecordedWhenMatchingBatchIsReady() external {
        scheduleBatch(48 hours);
        vm.warp(controller.getTimestamp(operationId()));
        assertTrue(controller.isOperationReady(operationId()));
        assertEq(schedule.callAuthorBundle().length, 1);
        landSchedule();
        schedule.callAssertReversible();
        assertTrue(controller.isOperationReady(operationId()));
    }

    function testSchedulePostStateCannotRecordRetainedRolesWithoutPendingBatch() external {
        SafeTx[] memory txs = schedule.callAuthorBundle();
        SafeTx[] memory record = new SafeTx[](1);
        record[0] = txs[1];
        LibSafeFork.executeBundle(vm, chainSafe, record);
        vm.expectRevert(abi.encodeWithSelector(EuConfiscationOperationNotPending.selector, operationId()));
        schedule.callAssertPostState();
    }

    function testDoneBatchWithRegrantIsRefused() external {
        scheduleBatch(48 hours);
        vm.warp(controller.getTimestamp(operationId()));
        executeBatch();
        vm.prank(address(controller));
        eu.grantRole(SHARES, minter);
        vm.expectRevert(abi.encodeWithSelector(EuConfiscationOperationConsumed.selector, operationId()));
        schedule.callPreflight();
    }

    function testCancelledScheduleRecoveryAndTampering() external {
        schedule = new ScheduleRevokeEuMinterConfiscationHarness("tampering");
        landSchedule();
        cancelBatch();
        vm.expectRevert(abi.encodeWithSelector(AccountStillHoldsRole.selector, minter, SHARES));
        executor.callPreflight();
        SafeTx memory direct = schedule.callScheduleTx();
        bytes32 expectedHash = LibSafeTx.safeTxHash(chainSafe, direct, chainSafe.nonce());
        uint256 live = vm.snapshotState();
        assertEq(schedule.reschedule(), expectedHash);
        vm.revertToState(live);
        string memory path = schedule.callRescheduleArtifactPath();
        assertEq(schedule.verifyReschedule(path), expectedHash);
        string memory validJson = vm.readFile(path);
        (,, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, validJson);
        SafeTx[] memory extra = new SafeTx[](2);
        extra[0] = txs[0];
        extra[1] = txs[0];
        vm.writeFile(path, LibSafeTxBuilderJson.toJson(vm, address(chainSafe), block.chainid, "tampered", extra));
        vm.expectRevert(abi.encodeWithSelector(LibSafeTxBuilderJson.ArtifactMismatch.selector, "txCount"));
        schedule.verifyReschedule(path);
        vm.writeFile(path, LibSafeTxBuilderJson.toJson(vm, address(0xbeef), block.chainid, "tampered", txs));
        vm.expectRevert(abi.encodeWithSelector(LibSafeTxBuilderJson.ArtifactMismatch.selector, "safe"));
        schedule.verifyReschedule(path);
        vm.writeFile(path, LibSafeTxBuilderJson.toJson(vm, address(chainSafe), block.chainid + 1, "tampered", txs));
        vm.expectRevert(abi.encodeWithSelector(LibSafeTxBuilderJson.ArtifactMismatch.selector, "chainId"));
        schedule.verifyReschedule(path);
        txs[0].value = 1;
        vm.writeFile(path, LibSafeTxBuilderJson.toJson(vm, address(chainSafe), block.chainid, "tampered", txs));
        vm.expectRevert(abi.encodeWithSelector(LibSafeTxBuilderJson.ArtifactMismatch.selector, "value"));
        schedule.verifyReschedule(path);
        txs[0].value = 0;
        txs[0].to = address(0xbeef);
        vm.writeFile(path, LibSafeTxBuilderJson.toJson(vm, address(chainSafe), block.chainid, "tampered", txs));
        vm.expectRevert(abi.encodeWithSelector(LibSafeTxBuilderJson.ArtifactMismatch.selector, "to"));
        schedule.verifyReschedule(path);
        txs[0].to = address(controller);
        txs[0].data = hex"00";
        vm.writeFile(path, LibSafeTxBuilderJson.toJson(vm, address(chainSafe), block.chainid, "tampered", txs));
        vm.expectRevert(abi.encodeWithSelector(LibSafeTxBuilderJson.ArtifactMismatch.selector, "data"));
        schedule.verifyReschedule(path);
        vm.writeFile(path, validJson);
        vm.warp(block.timestamp + 1 days);
        LibSafeFork.execute(vm, chainSafe, direct);
        assertEq(controller.getTimestamp(operationId()), block.timestamp + 48 hours);
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.SCHEDULE_REVOKE_EU_MINTER_CONFISCATION);
        vm.expectRevert(abi.encodeWithSelector(RevokePending.selector, operationId()));
        executor.callPreflight();
        vm.warp(controller.getTimestamp(operationId()));
        executor.execute();
        LibSafeFork.executeBundle(vm, chainSafe, executor.callAuthorBundle());
        executor.callAssertPostState();
        assertFinalMap();
    }

    function testRescheduleRefusesUnrecordedPendingDoneAndAbsentGrants() external {
        vm.expectRevert(
            abi.encodeWithSelector(
                EuConfiscationRescheduleNotAtSchedule.selector, LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER
            )
        );
        schedule.callReschedulePreflight();
        landSchedule();
        vm.expectRevert(abi.encodeWithSelector(EuConfiscationRescheduleRegistered.selector, operationId()));
        schedule.callReschedulePreflight();
        uint256 pending = vm.snapshotState();
        vm.warp(controller.getTimestamp(operationId()));
        executeBatch();
        vm.expectRevert(abi.encodeWithSelector(EuConfiscationRescheduleRegistered.selector, operationId()));
        schedule.callReschedulePreflight();
        vm.prank(address(controller));
        eu.grantRole(SHARES, minter);
        assertTrue(eu.hasRole(SHARES, minter));
        vm.expectRevert(abi.encodeWithSelector(EuConfiscationRescheduleRegistered.selector, operationId()));
        schedule.callReschedulePreflight();
        vm.revertToState(pending);
        cancelBatch();
        revokeOutsideBatch(SHARES);
        revokeOutsideBatch(RECEIPT);
        vm.expectRevert(EuConfiscationNoRetainedGrant.selector);
        schedule.callReschedulePreflight();
    }

    function testDirectSafeCannotRevokeAndWrongRoleAdminWiringFails() external {
        vm.prank(address(chainSafe));
        vm.expectPartialRevert(IAccessControl.AccessControlUnauthorizedAccount.selector);
        eu.revokeRole(SHARES, minter);
        vm.mockCall(address(eu), abi.encodeCall(IAccessControl.getRoleAdmin, (SHARES)), abi.encode(bytes32(0)));
        vm.expectRevert(
            abi.encodeWithSelector(
                EuConfiscationAdminMismatch.selector, SHARES, keccak256("CONFISCATE_SHARES_ADMIN"), bytes32(0)
            )
        );
        schedule.callPreflight();
    }

    function testSafeTimelockAndCloneSafetyChecks() external {
        uint256 baseline = vm.snapshotState();
        vm.mockCall(address(chainSafe), abi.encodeCall(OwnerManager.getThreshold, ()), abi.encode(uint256(1)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeThresholdMismatch.selector,
                address(chainSafe),
                LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD,
                1
            )
        );
        schedule.callPreflight();
        vm.clearMockedCalls();
        vm.revertToState(baseline);
        baseline = vm.snapshotState();
        vm.etch(address(controller), hex"fe");
        vm.expectPartialRevert(LibTimelockController.TimelockCodehashMismatch.selector);
        schedule.callPreflight();
        vm.clearMockedCalls();
        vm.revertToState(baseline);
        baseline = vm.snapshotState();
        vm.etch(address(eu), hex"fe");
        vm.expectRevert(abi.encodeWithSelector(EuAuthoriserNotReady.selector, address(eu)));
        schedule.callPreflight();
        vm.clearMockedCalls();
        vm.revertToState(baseline);
        vm.chainId(123456);
        vm.expectRevert(abi.encodeWithSelector(UnsupportedChainForTokenOwnerSafe.selector, uint256(123456)));
        schedule.callPreflight();
    }

    function testEveryRetainedIdealGrantIsRequiredBeforeAndAfter() external {
        RoleGrant[] memory ideal = LibAuthoriserInvariants.idealEuGrants(
            address(controller), minter, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C
        );
        for (uint256 i = 0; i < ideal.length; i++) {
            uint256 baseline = vm.snapshotState();
            vm.mockCall(
                address(eu),
                abi.encodeCall(IAccessControl.hasRole, (ideal[i].role, ideal[i].grantee)),
                abi.encode(false)
            );
            vm.expectRevert(
                abi.encodeWithSelector(ExpectedGrantMissing.selector, address(eu), ideal[i].role, ideal[i].grantee)
            );
            schedule.callPreflight();
            vm.clearMockedCalls();
            vm.revertToState(baseline);
        }
        landSchedule();
        vm.warp(controller.getTimestamp(operationId()));
        executeBatch();
        LibSafeFork.executeBundle(vm, chainSafe, executor.callAuthorBundle());
        for (uint256 i = 0; i < ideal.length; i++) {
            uint256 baseline = vm.snapshotState();
            vm.mockCall(
                address(eu),
                abi.encodeCall(IAccessControl.hasRole, (ideal[i].role, ideal[i].grantee)),
                abi.encode(false)
            );
            vm.expectRevert(
                abi.encodeWithSelector(ExpectedGrantMissing.selector, address(eu), ideal[i].role, ideal[i].grantee)
            );
            executor.callAssertPostState();
            vm.clearMockedCalls();
            vm.revertToState(baseline);
        }
    }

    function testRecordOnlyCannotHideWaitingOrCancelledOrRegrantedRoles() external {
        schedule = new ScheduleRevokeEuMinterConfiscationHarness("record-only");
        landSchedule();
        vm.expectRevert(abi.encodeWithSelector(RevokePending.selector, operationId()));
        executor.callPreflight();
        cancelBatch();
        vm.expectRevert(abi.encodeWithSelector(AccountStillHoldsRole.selector, minter, SHARES));
        executor.callPreflight();
        schedule.reschedule();
        vm.warp(controller.getTimestamp(operationId()));
        executeBatch();
        vm.prank(address(controller));
        eu.grantRole(RECEIPT, minter);
        vm.expectRevert(abi.encodeWithSelector(AccountStillHoldsRole.selector, minter, RECEIPT));
        executor.callPreflight();
    }

    function testBroadcastChecksOperationReadinessAndRolelessExecutor() external {
        vm.expectRevert(abi.encodeWithSelector(EuConfiscationOperationNotReady.selector, operationId(), false, false));
        executor.execute();
        landSchedule();
        vm.expectRevert(abi.encodeWithSelector(EuConfiscationOperationNotReady.selector, operationId(), true, false));
        executor.execute();
        vm.warp(controller.getTimestamp(operationId()));
        vm.mockCall(
            address(controller),
            abi.encodeCall(IAccessControl.hasRole, (LibTimelockInvariants.TIMELOCK_EXECUTOR_ROLE, address(this))),
            abi.encode(true)
        );
        vm.expectRevert(
            abi.encodeWithSelector(EuConfiscationExecutorHoldsRole.selector, address(controller), address(this))
        );
        executor.execute();
        vm.clearMockedCalls();
        executor.execute();
        assertTrue(controller.isOperationDone(operationId()));
        assertFinalMap();
    }

    function testBroadcastRequiresDoneStateAndRevokedGrantsAfterExecution() external {
        landSchedule();
        vm.warp(controller.getTimestamp(operationId()));
        vm.mockCall(
            address(controller), abi.encodeCall(TimelockController.isOperationDone, (operationId())), abi.encode(false)
        );
        vm.expectRevert(abi.encodeWithSelector(EuConfiscationOperationNotDone.selector, operationId()));
        executor.execute();
        vm.clearMockedCalls();
        vm.mockCall(address(eu), abi.encodeCall(IAccessControl.hasRole, (SHARES, minter)), abi.encode(true));
        vm.expectRevert(abi.encodeWithSelector(AccountStillHoldsRole.selector, minter, SHARES));
        executor.execute();
    }

    function authorVerifyLand(SafeBundleScript script, string memory path, uint256 expectedCount) internal {
        SafeTx[] memory expected = script.bundle();
        assertEq(expected.length, expectedCount);
        bytes32 expectedHash = LibSafeTx.bundleSafeTxHash(chainSafe, expected, chainSafe.nonce());
        uint256 live = vm.snapshotState();
        assertEq(script.run(), expectedHash);
        vm.revertToState(live);
        assertEq(script.verify(path), expectedHash);
        (uint256 chainId, address artifactSafe, SafeTx[] memory txs) =
            LibSafeTxBuilderJson.fromJson(vm, vm.readFile(path));
        assertEq(chainId, block.chainid);
        assertEq(artifactSafe, address(chainSafe));
        assertEq(txs.length, expectedCount);
        LibSafeFork.executeBundle(vm, chainSafe, txs);
    }

    function testAuthorVerifyAndLandScheduleAndExecuteArtifacts() external {
        schedule = new ScheduleRevokeEuMinterConfiscationHarness("roundtrip");
        executor = new ExecuteRevokeEuMinterConfiscationHarness("roundtrip");
        authorVerifyLand(schedule, schedule.callArtifactPath(), 2);
        schedule.callAssertPostState();
        vm.warp(controller.getTimestamp(operationId()));
        executor.execute();
        authorVerifyLand(executor, executor.callArtifactPath(), 1);
        executor.callAssertPostState();
        assertFinalMap();
    }

    function testAuthorVerifyAndLandBothAbsentRecordOnlyArtifacts() external {
        schedule = new ScheduleRevokeEuMinterConfiscationHarness("absent-roundtrip");
        executor = new ExecuteRevokeEuMinterConfiscationHarness("absent-roundtrip");
        revokeOutsideBatch(SHARES);
        revokeOutsideBatch(RECEIPT);
        authorVerifyLand(schedule, schedule.callArtifactPath(), 1);
        schedule.callAssertPostState();
        authorVerifyLand(executor, executor.callArtifactPath(), 1);
        executor.callAssertPostState();
        assertFalse(controller.isOperation(operationId()));
        assertFinalMap();
    }

    function testBroadcastExecutesReadyBatchBeforeScheduleRecordButRecordPathWaits() external {
        scheduleBatch(48 hours);
        vm.warp(controller.getTimestamp(operationId()));
        executor.execute();
        assertTrue(controller.isOperationDone(operationId()));
        assertFinalMap();
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER);
        vm.expectRevert(
            abi.encodeWithSelector(UnexpectedMigrationLine.selector, LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER)
        );
        executor.callPreflight();
        landSchedule();
        executor.callPreflight();
        assertEq(executor.callAuthorBundle().length, 1);
    }

    function testScheduleRunRefusesAnIneffectiveRevokeAndLeavesNoArtifact() external {
        schedule = new ScheduleRevokeEuMinterConfiscationHarness("no-op-revoke");
        string memory path = schedule.callArtifactPath();
        vm.writeFile(path, "stale artifact");
        vm.mockCall(address(eu), abi.encodeCall(IAccessControl.revokeRole, (SHARES, minter)), bytes(""));
        vm.expectRevert(abi.encodeWithSelector(AccountStillHoldsRole.selector, minter, SHARES));
        schedule.run();
        assertFalse(vm.exists(path));
    }

    function testReversibilityRequiresPreservedIdealGrantAfterSimulatedExecution() external {
        landSchedule();
        bytes32 role = keccak256("DEPOSIT");
        vm.mockCall(address(eu), abi.encodeCall(IAccessControl.hasRole, (role, minter)), abi.encode(false));
        vm.expectRevert(abi.encodeWithSelector(ExpectedGrantMissing.selector, address(eu), role, minter));
        schedule.callAssertReversible();
    }

    function testRecordArtifactContainsNoExecutionAndSurvivesARepeatedExternalExecutionAttempt() external {
        executor = new ExecuteRevokeEuMinterConfiscationHarness("record-without-execution");
        landSchedule();
        vm.warp(controller.getTimestamp(operationId()));
        vm.expectRevert(abi.encodeWithSelector(RevokePending.selector, operationId()));
        executor.bundle();
        vm.expectRevert(abi.encodeWithSelector(RevokePending.selector, operationId()));
        executor.run();
        executeBatch();
        executor.callPreflight();
        uint256 nonce = chainSafe.nonce();
        uint256 live = vm.snapshotState();
        bytes32 originalHash = executor.run();
        vm.revertToState(live);
        string memory path = executor.callArtifactPath();
        string memory originalJson = vm.readFile(path);
        (, address artifactSafe, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, originalJson);
        assertEq(artifactSafe, address(chainSafe));
        assertEq(txs.length, 1);
        (address registry, bytes memory data) = LibStoxMigrations.recordCall(executor.declaration(block.chainid));
        assertEq(txs[0].to, registry);
        assertEq(txs[0].value, 0);
        assertEq(uint8(txs[0].operation), uint8(Enum.Operation.Call));
        assertEq(txs[0].data, data);
        assertEq(LibSafeTx.bundleSafeTxHash(chainSafe, txs, nonce), originalHash);
        vm.expectPartialRevert(TimelockController.TimelockUnexpectedOperationState.selector);
        executeBatch();
        assertEq(vm.readFile(path), originalJson);
        assertEq(executor.verify(path), originalHash);
        LibSafeFork.executeBundle(vm, chainSafe, txs);
        assertEq(chainSafe.nonce(), nonce + 1);
        executor.callAssertPostState();
        assertFinalMap();
    }
}
