// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";

import {
    ExecuteRevokeServiceSignerDepositWithdraw,
    ExecuteRevokeServiceSignerRecorded,
    RevokeOperationNotReady
} from "../../script/20261109-execute-revoke-service-signer-deposit-withdraw.s.sol";
import {AccountStillHoldsRole, RevokePending} from "../../src/lib/LibTimelockRoleRevoke.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {IRecordScriptHooks} from "../lib/RootLineRecordScriptTest.sol";
import {ExecuteRevokeServiceSignerDepositWithdrawHarness} from "./ExecuteRevokeServiceSignerDepositWithdrawHarness.sol";
import {ZerogServiceSignerState} from "./ZerogServiceSignerState.sol";

/// @title ExecuteRevokeServiceSignerDepositWithdrawZerogRootLineTest
/// @notice The revoke's execution record on 0G, onto the schedule's 0G record: no batch exists, so `execute()` refuses
/// and the record lands alone once the service signer holds neither role. A batch scheduled there and ready is
/// executed by the bundle before the record.
contract ExecuteRevokeServiceSignerDepositWithdrawZerogRootLineTest is ZerogServiceSignerState {
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new ExecuteRevokeServiceSignerDepositWithdrawHarness("zerog-root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.SCHEDULE_REVOKE_SERVICE_SIGNER;
    }

    function ownRecordPreflightRefusal() internal pure override returns (bytes memory) {
        return abi.encodeWithSelector(ExecuteRevokeServiceSignerRecorded.selector, declaredId());
    }

    function testZerogPreflightRefusesAScheduledRevoke() external {
        scheduleRevoke();
        vm.expectRevert(abi.encodeWithSelector(RevokePending.selector, revokeId()));
        sScript.callPreflight();
    }

    function testZerogExecuteRefusesWithNothingScheduled() external {
        ExecuteRevokeServiceSignerDepositWithdraw execution = new ExecuteRevokeServiceSignerDepositWithdraw();
        vm.expectRevert(abi.encodeWithSelector(RevokeOperationNotReady.selector, revokeId(), false, false));
        execution.execute();
    }

    function testZerogPreflightRefusesASignerWithEitherRole(bool deposit) external {
        bytes32 role = grantSigner(deposit);
        vm.expectRevert(abi.encodeWithSelector(AccountStillHoldsRole.selector, signer(), role));
        sScript.callPreflight();
    }

    function testZerogPostStateRefusesASignerWithEitherRole(bool deposit) external {
        executeBundle();
        bytes32 role = grantSigner(deposit);
        vm.expectRevert(abi.encodeWithSelector(AccountStillHoldsRole.selector, signer(), role));
        sScript.callAssertPostState();
    }

    /// A ready batch, here revoking a role granted after the schedule, is executed by the bundle before the record.
    function testZerogBundleExecutesAReadyBatchThenRecords(bool deposit) external {
        scheduleRevoke();
        grantSigner(deposit);
        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        sScript.callPreflight();
        assertEq(sScript.callAuthorBundle().length, 2, "execution then record");
        executeBundle();
        sScript.callAssertPostState();
        assertTrue(TimelockController(payable(zerogTimelock())).isOperationDone(revokeId()), "done");
    }
}
