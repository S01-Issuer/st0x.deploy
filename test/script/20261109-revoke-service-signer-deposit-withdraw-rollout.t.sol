// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {LibRainDeploy} from "rain-deploy-0.1.53/src/lib/LibRainDeploy.sol";
import {LibSafe} from "rain-deploy-0.1.53/src/lib/LibSafe.sol";
import {LibSafeFork} from "rain-deploy-0.1.53/src/lib/LibSafeFork.sol";
import {SafeTx} from "rain-deploy-0.1.53/src/lib/LibSafeTx.sol";
import {LibTimelockController} from "rain-deploy-0.1.53/src/lib/LibTimelockController.sol";

import {
    ExecuteRevokeServiceSignerDepositWithdraw,
    executeRevokeServiceSignerDeclaration,
    RevokeExecutorHoldsRole,
    RevokeOperationNotDone,
    RevokeOperationNotReady
} from "../../script/20261109-execute-revoke-service-signer-deposit-withdraw.s.sol";
import {
    REVOKE_SERVICE_SIGNER_SALT,
    revokeServiceSignerRoles,
    RevokeNotPendingInsideDelay,
    scheduleRevokeServiceSignerDeclaration,
    TimelockLacksAdminRole
} from "../../script/20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol";
import {ExecuteRevokeServiceSignerDepositWithdrawHarness} from "./ExecuteRevokeServiceSignerDepositWithdrawHarness.sol";
import {
    ScheduleRevokeServiceSignerDepositWithdrawHarness
} from "./ScheduleRevokeServiceSignerDepositWithdrawHarness.sol";
import {RevokeServiceSignerDepositWithdrawFixture} from "./RevokeServiceSignerDepositWithdrawFixture.sol";
import {LibTestPreBackfillFork} from "../lib/LibTestPreBackfillFork.sol";
import {
    AuthoriserNotReady,
    ExpectedGrantMissing,
    LibAuthoriserInvariants
} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {AccountStillHoldsRole, LibTimelockRoleRevoke, RevokePending} from "../../src/lib/LibTimelockRoleRevoke.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";

/// @title RevokeServiceSignerDepositWithdrawRolloutTest
/// @notice The service-signer revoke on every deployment network. Per network,
/// at its pinned pre-backfill block, the schedule is authored, verified and
/// executed, the batch is executed from a roleless key after its delay, and the
/// execution record lands. The other tests cover each bundle shape the live
/// state selects and each refusal.
contract RevokeServiceSignerDepositWithdrawRolloutTest is RevokeServiceSignerDepositWithdrawFixture {
    function revokedRoles() internal pure returns (bytes32[2] memory) {
        return [keccak256("DEPOSIT"), keccak256("WITHDRAW")];
    }

    function revokeId() internal view returns (bytes32) {
        return LibTimelockRoleRevoke.operationId(
            LibTimelockInvariants.timelockForChainId(block.chainid),
            LibAuthoriserInvariants.authoriserForChainId(block.chainid),
            LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C,
            revokeServiceSignerRoles(),
            REVOKE_SERVICE_SIGNER_SALT
        );
    }

    function revokeTimelock() internal view returns (TimelockController) {
        return TimelockController(payable(LibTimelockInvariants.timelockForChainId(block.chainid)));
    }

    function assertRecordAlone(SafeTx[] memory txs, ScriptDeclaration memory declared, string memory label)
        internal
        view
    {
        assertEq(txs.length, 1, string.concat(label, ": the record alone"));
        SafeTx memory record = LibStoxMigrations.recordTx(declared);
        assertEq(txs[0].to, record.to, string.concat(label, ": record target"));
        assertEq(txs[0].value, record.value, string.concat(label, ": record value"));
        assertEq(txs[0].data, record.data, string.concat(label, ": record calldata"));
        assertEq(uint8(txs[0].operation), uint8(record.operation), string.concat(label, ": record operation"));
    }

    /// As the timelock, which administers both roles.
    function setSignerRole(bytes32 role, bool held) internal {
        IAccessControl authoriser = IAccessControl(LibAuthoriserInvariants.authoriserForChainId(block.chainid));
        vm.prank(LibTimelockInvariants.timelockForChainId(block.chainid));
        if (held) {
            authoriser.grantRole(role, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C);
        } else {
            authoriser.revokeRole(role, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C);
        }
    }

    /// @notice The batch is exactly `revokeRole(DEPOSIT, signer)` then
    /// `revokeRole(WITHDRAW, signer)` on the chain's authoriser.
    function assertBatchExact(uint256 chainId, string memory network) internal pure {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = LibTimelockRoleRevoke.batch(
            LibAuthoriserInvariants.authoriserForChainId(chainId),
            LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C,
            revokeServiceSignerRoles()
        );
        bytes32[2] memory roles = revokedRoles();
        assertEq(targets.length, roles.length, string.concat(network, ": targets"));
        assertEq(values.length, roles.length, string.concat(network, ": values"));
        assertEq(payloads.length, roles.length, string.concat(network, ": payloads"));
        for (uint256 callIndex = 0; callIndex < roles.length; callIndex++) {
            assertEq(
                targets[callIndex],
                LibAuthoriserInvariants.authoriserForChainId(chainId),
                string.concat(network, ": target")
            );
            assertEq(values[callIndex], 0, string.concat(network, ": value"));
            assertEq(
                payloads[callIndex],
                abi.encodeCall(
                    IAccessControl.revokeRole, (roles[callIndex], LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C)
                ),
                string.concat(network, ": payload")
            );
        }
    }

    /// @notice Schedules, executes and records the revoke on `network` and
    /// checks each step.
    function assertRollout(string memory network) internal {
        LibTestPreBackfillFork.select(vm, network);
        uint256 chainId = block.chainid;
        address timelock = LibTimelockInvariants.timelockForChainId(chainId);
        TimelockController controller = TimelockController(payable(timelock));
        bytes32 id = LibTimelockRoleRevoke.operationId(
            timelock,
            LibAuthoriserInvariants.authoriserForChainId(chainId),
            LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C,
            revokeServiceSignerRoles(),
            REVOKE_SERVICE_SIGNER_SALT
        );
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule =
            new ScheduleRevokeServiceSignerDepositWithdrawHarness(network);
        ExecuteRevokeServiceSignerDepositWithdrawHarness execution =
            new ExecuteRevokeServiceSignerDepositWithdrawHarness(network);

        assertBatchExact(chainId, network);
        advanceRootLineToRevokeSchedule();
        assertTrue(serviceSignerHolds(keccak256("DEPOSIT")), string.concat(network, ": DEPOSIT before"));
        assertTrue(serviceSignerHolds(keccak256("WITHDRAW")), string.concat(network, ": WITHDRAW before"));
        vm.expectRevert(abi.encodeWithSelector(RevokeOperationNotReady.selector, id, false, false));
        execution.execute();
        vm.expectRevert(
            abi.encodeWithSelector(
                AccountStillHoldsRole.selector, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C, keccak256("DEPOSIT")
            )
        );
        execution.callPreflight();

        assertEq(schedule.callAuthorBundle().length, 2, string.concat(network, ": schedule then record"));
        authorVerifyExecute(address(schedule), schedule.callArtifactPath());
        assertEq(
            LibStoxMigrations.head(),
            LibStoxMigrations.SCHEDULE_REVOKE_SERVICE_SIGNER,
            string.concat(network, ": schedule record")
        );
        assertEq(
            LibStoxMigrations.applied(LibStoxMigrations.SCHEDULE_REVOKE_SERVICE_SIGNER),
            block.timestamp,
            string.concat(network, ": schedule record stamped at the block")
        );
        assertTrue(controller.isOperationPending(id), string.concat(network, ": pending"));
        assertFalse(controller.isOperationReady(id), string.concat(network, ": not ready inside the delay"));
        assertEq(
            controller.getTimestamp(id),
            block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY,
            string.concat(network, ": ready after the delay")
        );
        assertTrue(serviceSignerHolds(keccak256("DEPOSIT")), string.concat(network, ": DEPOSIT while pending"));
        assertTrue(serviceSignerHolds(keccak256("WITHDRAW")), string.concat(network, ": WITHDRAW while pending"));
        vm.expectRevert(abi.encodeWithSelector(RevokePending.selector, id));
        execution.callPreflight();

        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY - 1);
        vm.expectRevert(abi.encodeWithSelector(RevokeOperationNotReady.selector, id, true, false));
        execution.execute();
        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + 1);
        assertFalse(
            IAccessControl(timelock).hasRole(LibTimelockInvariants.TIMELOCK_EXECUTOR_ROLE, address(this)),
            string.concat(network, ": roleless executor")
        );
        execution.execute();

        assertTrue(controller.isOperationDone(id), string.concat(network, ": done"));
        assertFalse(serviceSignerHolds(keccak256("DEPOSIT")), string.concat(network, ": DEPOSIT revoked"));
        assertFalse(serviceSignerHolds(keccak256("WITHDRAW")), string.concat(network, ": WITHDRAW revoked"));
        assertTrue(serviceSignerHolds(keccak256("CERTIFY")), string.concat(network, ": CERTIFY kept"));
        LibAuthoriserInvariants.assertExpectedGrants(
            LibAuthoriserInvariants.authoriserForChainId(chainId), LibSafeInvariants.safeForChainId(chainId), timelock
        );
        vm.expectRevert(abi.encodeWithSelector(RevokeOperationNotReady.selector, id, false, true));
        execution.execute();

        assertRecordAlone(
            execution.callAuthorBundle(), executeRevokeServiceSignerDeclaration(), string.concat(network, ": record")
        );
        authorVerifyExecute(address(execution), execution.callArtifactPath());
        assertEq(
            LibStoxMigrations.head(),
            LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER,
            string.concat(network, ": line at the execution")
        );
    }

    function testRolloutOnEveryDeploymentNetwork() external {
        string[] memory networks = LibStoxDeployNetworks.networksBeforeZerog();
        for (uint256 i = 0; i < networks.length; i++) {
            assertRollout(networks[i]);
        }
    }

    /// @notice Base with the line at the schedule's onto and a pre-flight that
    /// passes.
    function scheduleOnBase() internal returns (ScheduleRevokeServiceSignerDepositWithdrawHarness schedule) {
        LibTestPreBackfillFork.select(vm, LibRainDeploy.BASE);
        advanceRootLineToRevokeSchedule();
        schedule = new ScheduleRevokeServiceSignerDepositWithdrawHarness("refusals");
        schedule.callPreflight();
    }

    /// @notice With only one role held, the schedule bundle still schedules
    /// the whole batch, which lands pending inside its delay.
    function testScheduleSchedulesWhileTheSignerHoldsEitherRole() external {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = scheduleOnBase();
        bytes32[2] memory roles = revokedRoles();
        for (uint256 roleIndex = 0; roleIndex < roles.length; roleIndex++) {
            uint256 snapshot = vm.snapshotState();
            setSignerRole(roles[roleIndex], false);
            schedule.callPreflight();
            SafeTx[] memory txs = schedule.callAuthorBundle();
            assertEq(txs.length, 2, "schedule then record");
            executePrefix(txs, txs.length);
            schedule.callAssertPostState();
            assertTrue(revokeTimelock().isOperationPending(revokeId()), "pending");
            vm.revertToState(snapshot);
        }
    }

    /// @notice With the service signer holding neither role, the schedule
    /// bundle is the record alone and nothing is scheduled.
    function testScheduleIsTheRecordAloneOnceTheSignerHoldsNeitherRole() external {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = scheduleOnBase();
        bytes32[2] memory roles = revokedRoles();
        for (uint256 roleIndex = 0; roleIndex < roles.length; roleIndex++) {
            setSignerRole(roles[roleIndex], false);
        }
        schedule.callPreflight();
        SafeTx[] memory txs = schedule.callAuthorBundle();
        assertRecordAlone(txs, scheduleRevokeServiceSignerDeclaration(), "neither role");
        executePrefix(txs, txs.length);
        schedule.callAssertPostState();
        assertFalse(revokeTimelock().isOperation(revokeId()), "nothing scheduled");
    }

    /// @notice The schedule pre-flight refuses a timelock without either admin
    /// role, with the other held.
    function testSchedulePreflightRefusesATimelockWithoutEachAdminRole() external {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = scheduleOnBase();
        address timelock = LibTimelockInvariants.timelockForChainId(block.chainid);
        IAccessControl authoriser = IAccessControl(LibAuthoriserInvariants.authoriserForChainId(block.chainid));
        bytes32[2] memory adminRoles = [keccak256("DEPOSIT_ADMIN"), keccak256("WITHDRAW_ADMIN")];
        for (uint256 roleIndex = 0; roleIndex < adminRoles.length; roleIndex++) {
            uint256 snapshot = vm.snapshotState();
            vm.prank(timelock);
            authoriser.renounceRole(adminRoles[roleIndex], timelock);
            vm.expectRevert(abi.encodeWithSelector(TimelockLacksAdminRole.selector, timelock, adminRoles[roleIndex]));
            schedule.callPreflight();
            vm.revertToState(snapshot);
        }
    }

    /// @notice With the batch already registered, the schedule bundle is the
    /// record alone and the batch keeps its ready time.
    function testScheduleIsTheRecordAloneWithTheBatchRegistered() external {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = scheduleOnBase();
        scheduleRevokeBatch();
        uint256 readyAt = revokeTimelock().getTimestamp(revokeId());
        schedule.callPreflight();
        SafeTx[] memory txs = schedule.callAuthorBundle();
        assertRecordAlone(txs, scheduleRevokeServiceSignerDeclaration(), "registered");
        executePrefix(txs, txs.length);
        schedule.callAssertPostState();
        assertEq(revokeTimelock().getTimestamp(revokeId()), readyAt, "ready time unmoved");
    }

    /// @notice The schedule pre-flight refuses an authoriser whose code is not
    /// the pinned clone.
    function testSchedulePreflightRefusesAnAuthoriserNotAtItsCodehash() external {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = scheduleOnBase();
        address authoriser = LibAuthoriserInvariants.authoriserForChainId(block.chainid);
        vm.etch(authoriser, hex"00");
        vm.expectRevert(abi.encodeWithSelector(AuthoriserNotReady.selector, authoriser));
        schedule.callPreflight();
    }

    /// @notice The schedule pre-flight refuses a timelock not in its pinned
    /// state.
    function testSchedulePreflightRefusesATimelockNotInItsPinnedState() external {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = scheduleOnBase();
        address timelock = LibTimelockInvariants.timelockForChainId(block.chainid);
        address safe = LibSafeInvariants.safeForChainId(block.chainid);
        vm.prank(timelock);
        TimelockController(payable(timelock)).revokeRole(LibTimelockInvariants.TIMELOCK_PROPOSER_ROLE, safe);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockMissingRole.selector,
                timelock,
                LibTimelockInvariants.TIMELOCK_PROPOSER_ROLE,
                safe
            )
        );
        schedule.callPreflight();
    }

    /// @notice The schedule post-state refuses the record landed without the
    /// batch, and the batch past its delay.
    function testSchedulePostStateRefusesABatchNotPendingInsideItsDelay() external {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = scheduleOnBase();
        bytes32 id = LibTimelockRoleRevoke.operationId(
            LibTimelockInvariants.timelockForChainId(block.chainid),
            LibAuthoriserInvariants.authoriserForChainId(block.chainid),
            LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C,
            revokeServiceSignerRoles(),
            REVOKE_SERVICE_SIGNER_SALT
        );
        SafeTx[] memory txs = schedule.callAuthorBundle();

        uint256 snapshot = vm.snapshotState();
        SafeTx[] memory recordOnly = new SafeTx[](1);
        recordOnly[0] = txs[txs.length - 1];
        LibSafeFork.executeBundle(vm, Safe(payable(LibSafeInvariants.safeForChainId(block.chainid))), recordOnly);
        vm.expectRevert(abi.encodeWithSelector(RevokeNotPendingInsideDelay.selector, id));
        schedule.callAssertPostState();
        vm.revertToState(snapshot);

        executePrefix(txs, txs.length);
        schedule.callAssertPostState();
        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        vm.expectRevert(abi.encodeWithSelector(RevokeNotPendingInsideDelay.selector, id));
        schedule.callAssertPostState();
    }

    /// @notice Once the batch has executed, the schedule bundle is the record
    /// alone.
    function testScheduleIsTheRecordAloneOnceTheBatchExecuted() external {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = batchReadyOnBase();
        new ExecuteRevokeServiceSignerDepositWithdraw().execute();
        schedule.callPreflight();
        SafeTx[] memory txs = schedule.callAuthorBundle();
        assertRecordAlone(txs, scheduleRevokeServiceSignerDeclaration(), "executed");
        executePrefix(txs, txs.length);
        schedule.callAssertPostState();
    }

    /// @notice Once the batch has executed, a role granted again cannot be
    /// revoked by the same batch: the bundle is the record alone and the
    /// post-state refuses it.
    function testSchedulePostStateRefusesARoleGrantedAgainAfterTheBatchExecuted() external {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = batchReadyOnBase();
        new ExecuteRevokeServiceSignerDepositWithdraw().execute();
        bytes32[2] memory roles = revokedRoles();
        for (uint256 roleIndex = 0; roleIndex < roles.length; roleIndex++) {
            uint256 snapshot = vm.snapshotState();
            setSignerRole(roles[roleIndex], true);
            schedule.callPreflight();
            SafeTx[] memory txs = schedule.callAuthorBundle();
            assertRecordAlone(txs, scheduleRevokeServiceSignerDeclaration(), "granted again");
            executePrefix(txs, txs.length);
            vm.expectRevert(abi.encodeWithSelector(RevokeNotPendingInsideDelay.selector, revokeId()));
            schedule.callAssertPostState();
            vm.revertToState(snapshot);
        }
    }

    /// @notice The schedule run refuses a revoke that leaves the authoriser
    /// without an expected grant.
    function testScheduleRunRefusesARevokeLeavingAnExpectedGrantMissing() external {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = scheduleOnBase();
        address authoriser = LibAuthoriserInvariants.authoriserForChainId(block.chainid);
        address signer = LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C;
        vm.prank(LibTimelockInvariants.timelockForChainId(block.chainid));
        IAccessControl(authoriser).revokeRole(keccak256("CERTIFY"), signer);
        vm.expectRevert(abi.encodeWithSelector(ExpectedGrantMissing.selector, authoriser, keccak256("CERTIFY"), signer));
        schedule.run();
    }

    /// @notice The schedule run refuses a revoke whose execution leaves the
    /// service signer holding its roles.
    function testScheduleRunRefusesARevokeLeavingTheSignerHoldingItsRoles() external {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = scheduleOnBase();
        vm.mockCall(LibAuthoriserInvariants.authoriserForChainId(block.chainid), IAccessControl.revokeRole.selector, "");
        vm.expectRevert(
            abi.encodeWithSelector(
                AccountStillHoldsRole.selector, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C, keccak256("DEPOSIT")
            )
        );
        schedule.run();
    }

    /// @notice Base with the revoke batch registered and past its delay.
    function batchReadyOnBase() internal returns (ScheduleRevokeServiceSignerDepositWithdrawHarness schedule) {
        schedule = scheduleOnBase();
        scheduleRevokeBatch();
        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
    }

    /// @notice The executor refuses a Safe off its pinned policy, with the
    /// batch ready.
    function testExecuteRefusesASafeOffPolicy() external {
        batchReadyOnBase();
        address safe = LibSafeInvariants.safeForChainId(block.chainid);
        ExecuteRevokeServiceSignerDepositWithdraw executor = new ExecuteRevokeServiceSignerDepositWithdraw();
        vm.mockCall(safe, abi.encodeCall(OwnerManager.getThreshold, ()), abi.encode(uint256(1)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeThresholdMismatch.selector, safe, LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD, 1
            )
        );
        executor.execute();
    }

    /// @notice The executor refuses a timelock not in its pinned state, with
    /// the batch ready.
    function testExecuteRefusesATimelockNotInItsPinnedState() external {
        batchReadyOnBase();
        address timelock = LibTimelockInvariants.timelockForChainId(block.chainid);
        address safe = LibSafeInvariants.safeForChainId(block.chainid);
        ExecuteRevokeServiceSignerDepositWithdraw executor = new ExecuteRevokeServiceSignerDepositWithdraw();
        vm.prank(timelock);
        TimelockController(payable(timelock)).revokeRole(LibTimelockInvariants.TIMELOCK_PROPOSER_ROLE, safe);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockMissingRole.selector,
                timelock,
                LibTimelockInvariants.TIMELOCK_PROPOSER_ROLE,
                safe
            )
        );
        executor.execute();
    }

    /// @notice The executor refuses an execution the timelock does not report
    /// done.
    function testExecuteRefusesAnOperationNotDoneAfterExecution() external {
        batchReadyOnBase();
        address timelock = LibTimelockInvariants.timelockForChainId(block.chainid);
        bytes32 id = LibTimelockRoleRevoke.operationId(
            timelock,
            LibAuthoriserInvariants.authoriserForChainId(block.chainid),
            LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C,
            revokeServiceSignerRoles(),
            REVOKE_SERVICE_SIGNER_SALT
        );
        ExecuteRevokeServiceSignerDepositWithdraw executor = new ExecuteRevokeServiceSignerDepositWithdraw();
        vm.mockCall(timelock, abi.encodeCall(TimelockController.isOperationDone, (id)), abi.encode(false));
        vm.expectRevert(abi.encodeWithSelector(RevokeOperationNotDone.selector, id));
        executor.execute();
    }

    /// @notice The executor refuses an execution that leaves the service
    /// signer holding its roles.
    function testExecuteRefusesARevokeLeavingTheSignerHoldingItsRoles() external {
        batchReadyOnBase();
        ExecuteRevokeServiceSignerDepositWithdraw executor = new ExecuteRevokeServiceSignerDepositWithdraw();
        vm.mockCall(LibAuthoriserInvariants.authoriserForChainId(block.chainid), IAccessControl.revokeRole.selector, "");
        vm.expectRevert(
            abi.encodeWithSelector(
                AccountStillHoldsRole.selector, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C, keccak256("DEPOSIT")
            )
        );
        executor.execute();
    }

    /// @notice The executor refuses a key that holds the timelock's executor
    /// role, with the batch ready.
    function testExecuteRefusesAKeyHoldingTheExecutorRole() external {
        batchReadyOnBase();
        address timelock = LibTimelockInvariants.timelockForChainId(block.chainid);
        ExecuteRevokeServiceSignerDepositWithdraw executor = new ExecuteRevokeServiceSignerDepositWithdraw();
        bytes32 executorRole = LibTimelockInvariants.TIMELOCK_EXECUTOR_ROLE;
        vm.prank(timelock);
        TimelockController(payable(timelock)).grantRole(executorRole, address(this));
        vm.expectRevert(abi.encodeWithSelector(RevokeExecutorHoldsRole.selector, timelock, address(this)));
        executor.execute();
    }

    /// @notice After the batch executed, the record pre-flight refuses a
    /// service signer holding either role again.
    function testRecordPreflightRefusesTheSignerHoldingEitherRoleAgain() external {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = scheduleOnBase();
        executePrefix(schedule.callAuthorBundle(), 2);
        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        ExecuteRevokeServiceSignerDepositWithdrawHarness execution =
            new ExecuteRevokeServiceSignerDepositWithdrawHarness("refusals");
        execution.execute();
        execution.callPreflight();

        address timelock = LibTimelockInvariants.timelockForChainId(block.chainid);
        IAccessControl authoriser = IAccessControl(LibAuthoriserInvariants.authoriserForChainId(block.chainid));
        bytes32[2] memory roles = revokedRoles();
        for (uint256 roleIndex = 0; roleIndex < roles.length; roleIndex++) {
            uint256 snapshot = vm.snapshotState();
            vm.prank(timelock);
            authoriser.grantRole(roles[roleIndex], LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C);
            vm.expectRevert(
                abi.encodeWithSelector(
                    AccountStillHoldsRole.selector, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C, roles[roleIndex]
                )
            );
            execution.callPreflight();
            vm.revertToState(snapshot);
        }
    }

    /// @notice Base with the schedule bundle landed and the batch past its
    /// delay, not executed.
    function recordWithTheBatchReadyOnBase() internal returns (ExecuteRevokeServiceSignerDepositWithdrawHarness) {
        ScheduleRevokeServiceSignerDepositWithdrawHarness schedule = scheduleOnBase();
        SafeTx[] memory scheduleTxs = schedule.callAuthorBundle();
        executePrefix(scheduleTxs, scheduleTxs.length);
        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        assertTrue(revokeTimelock().isOperationReady(revokeId()), "ready");
        return new ExecuteRevokeServiceSignerDepositWithdrawHarness("record-ready");
    }

    /// @notice With the batch ready, the record bundle executes it through the
    /// Safe, then records: `run()` authors it, the artifact verifies, and the
    /// owners land it.
    function testRecordBundleExecutesAReadyBatchThenRecords() external {
        ExecuteRevokeServiceSignerDepositWithdrawHarness execution = recordWithTheBatchReadyOnBase();
        execution.callPreflight();
        SafeTx[] memory txs = execution.callAuthorBundle();
        assertEq(txs.length, 2, "execution then record");
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = LibTimelockRoleRevoke.batch(
            LibAuthoriserInvariants.authoriserForChainId(block.chainid),
            LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C,
            revokeServiceSignerRoles()
        );
        assertEq(txs[0].to, address(revokeTimelock()), "execution target");
        assertEq(txs[0].value, 0, "execution value");
        assertEq(
            txs[0].data,
            abi.encodeCall(
                TimelockController.executeBatch, (targets, values, payloads, bytes32(0), REVOKE_SERVICE_SIGNER_SALT)
            ),
            "execution calldata"
        );
        assertEq(uint8(txs[0].operation), uint8(Enum.Operation.Call), "execution operation");

        authorVerifyExecute(address(execution), execution.callArtifactPath());
        assertTrue(revokeTimelock().isOperationDone(revokeId()), "done");
        assertFalse(serviceSignerHolds(keccak256("DEPOSIT")), "DEPOSIT revoked");
        assertFalse(serviceSignerHolds(keccak256("WITHDRAW")), "WITHDRAW revoked");
        assertTrue(serviceSignerHolds(keccak256("CERTIFY")), "CERTIFY kept");
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER, "line at the execution");
        assertEq(
            LibStoxMigrations.applied(LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER),
            block.timestamp,
            "record stamped at the block"
        );
    }

    /// @notice With the batch ready, the record post-state refuses the record
    /// landed without the execution.
    function testRecordPostStateRefusesTheRecordWithoutTheExecution() external {
        ExecuteRevokeServiceSignerDepositWithdrawHarness execution = recordWithTheBatchReadyOnBase();
        SafeTx[] memory txs = execution.callAuthorBundle();
        SafeTx[] memory recordOnly = new SafeTx[](1);
        recordOnly[0] = txs[txs.length - 1];
        LibSafeFork.executeBundle(vm, Safe(payable(LibSafeInvariants.safeForChainId(block.chainid))), recordOnly);
        vm.expectRevert(
            abi.encodeWithSelector(
                AccountStillHoldsRole.selector, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C, keccak256("DEPOSIT")
            )
        );
        execution.callAssertPostState();
    }
}
