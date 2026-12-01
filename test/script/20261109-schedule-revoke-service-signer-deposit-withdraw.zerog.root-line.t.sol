// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";

import {
    RevokeNotPendingInsideDelay,
    TimelockLacksAdminRole
} from "../../script/20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {IRecordScriptHooks} from "../lib/RootLineRecordScriptTest.sol";
import {
    ScheduleRevokeServiceSignerDepositWithdrawHarness
} from "./ScheduleRevokeServiceSignerDepositWithdrawHarness.sol";
import {ZerogServiceSignerState} from "./ZerogServiceSignerState.sol";

/// @title ScheduleRevokeServiceSignerDepositWithdrawZerogRootLineTest
/// @notice The revoke's schedule on 0G, onto the Safe-owned Base vault handover: the record alone while 0G's US
/// authoriser grants the service signer neither `DEPOSIT` nor `WITHDRAW`, and the schedule then the record once it
/// grants either.
contract ScheduleRevokeServiceSignerDepositWithdrawZerogRootLineTest is ZerogServiceSignerState {
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new ScheduleRevokeServiceSignerDepositWithdrawHarness("zerog-root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.SCHEDULE_REVOKE_SERVICE_SIGNER;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.HAND_SAFE_OWNED_BASE_VAULTS_TO_TIMELOCK;
    }

    function testZerogSchedulesWhileTheSignerHoldsEitherRole(bool deposit) external {
        grantSigner(deposit);
        sScript.callPreflight();
        assertEq(sScript.callAuthorBundle().length, 2, "schedule then record");
        executeBundle();
        sScript.callAssertPostState();
        TimelockController timelock = TimelockController(payable(zerogTimelock()));
        assertTrue(timelock.isOperationPending(revokeId()) && !timelock.isOperationReady(revokeId()), "in the delay");
    }

    /// A registered revoke with neither role held leaves the record alone to land, and the revoke stays pending.
    function testZerogIsTheRecordAloneWithARevokePending() external {
        scheduleRevoke();
        sScript.callPreflight();
        assertEq(sScript.callAuthorBundle().length, 1, "record alone");
        executeBundle();
        sScript.callAssertPostState();
        assertTrue(TimelockController(payable(zerogTimelock())).isOperationPending(revokeId()), "still pending");
    }

    function testZerogPreflightRefusesATimelockWithoutEitherAdmin(bool deposit) external {
        bytes32 admin = deposit ? keccak256("DEPOSIT_ADMIN") : keccak256("WITHDRAW_ADMIN");
        vm.prank(zerogTimelock());
        IAccessControl(usAuthoriser()).renounceRole(admin, zerogTimelock());
        vm.expectRevert(abi.encodeWithSelector(TimelockLacksAdminRole.selector, zerogTimelock(), admin));
        sScript.callPreflight();
    }

    function testZerogPostStateRefusesASignerHoldingEitherRoleWithNothingPending(bool deposit) external {
        executeBundle();
        grantSigner(deposit);
        vm.expectRevert(abi.encodeWithSelector(RevokeNotPendingInsideDelay.selector, revokeId()));
        sScript.callAssertPostState();
    }
}
