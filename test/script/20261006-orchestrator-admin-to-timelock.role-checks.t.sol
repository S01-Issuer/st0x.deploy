// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
<<<<<<< HEAD
import {MIGRATION_HEAD_GENESIS} from "rain-deploy-0.1.56/src/interface/IMigrationRegistryV5.sol";
=======
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {MIGRATION_HEAD_GENESIS} from "rain-deploy-0.1.56/src/interface/IMigrationRegistryV5.sol";
import {SafeTx} from "rain-deploy-0.1.56/src/lib/LibSafeTx.sol";
>>>>>>> origin/main

import {RoleHeld, RoleNotHeld} from "../../script/20261006-orchestrator-admin-to-timelock.s.sol";
import {LocalBaseOrchestratorFixture} from "./LocalBaseOrchestratorFixture.sol";
import {OrchestratorAdminToTimelockHarness} from "./OrchestratorAdminToTimelockHarness.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {IRecordScriptHooks, RootLineRecordScriptTest} from "../lib/RootLineRecordScriptTest.sol";
import {IST0xOrchestratorV1} from "../../src/interface/deprecated/IST0xOrchestratorV1.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";

/// @title OrchestratorAdminToTimelockLocalTest
/// @notice The move on a local Base whose root line is at the beacon-initial-owner
/// bind, after the V5 backfill, the 0G token creation record and the 0G
/// orchestrator roles schedule and execute records, so it runs whatever the
/// live chains have recorded.
contract OrchestratorAdminToTimelockLocalTest is LocalBaseOrchestratorFixture, RootLineRecordScriptTest {
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new OrchestratorAdminToTimelockHarness("local")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.ORCHESTRATOR_ADMIN_TO_TIMELOCK;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.BIND_BEACON_INITIAL_OWNER;
    }

    function landBeforeOnto() internal override {
        buildLocalBase();
        LibTestRootLine.approve(vm, address(safe));
        bytes32 emergency = ORCHESTRATOR.EMERGENCY_ROLE();
        vm.prank(address(safe));
        ORCHESTRATOR.grantRole(emergency, address(safe));
        LibTestRootLine.write(
            vm, address(safe), LibStoxMigrations.BACKFILL_MIGRATION_REGISTRY_V5, MIGRATION_HEAD_GENESIS
        );
        LibTestRootLine.write(
            vm, address(safe), LibStoxMigrations.CREATE_ZEROG_TOKENS, LibStoxMigrations.BACKFILL_MIGRATION_REGISTRY_V5
        );
        LibTestRootLine.write(
            vm,
            address(safe),
            LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES,
            LibStoxMigrations.CREATE_ZEROG_TOKENS
        );
        LibTestRootLine.write(
            vm,
            address(safe),
            LibStoxMigrations.SCHEDULE_REVOKE_SERVICE_SIGNER,
            LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES
        );
        LibTestRootLine.write(
            vm,
            address(safe),
            LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER,
            LibStoxMigrations.SCHEDULE_REVOKE_SERVICE_SIGNER
        );
        LibTestRootLine.write(
            vm,
            address(safe),
            LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES,
            LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER
        );
    }

    function landOnto() internal override {
        LibTestRootLine.write(
            vm,
            address(safe),
            LibStoxMigrations.BIND_BEACON_INITIAL_OWNER,
            LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES
        );
    }

    function testExecutedMoveHandsAdminToTheTimelock() external {
        executeBundle();
        assertTrue(ORCHESTRATOR.hasRole(bytes32(0), timelock));
        assertFalse(ORCHESTRATOR.hasRole(bytes32(0), address(safe)));
    }

    function assertOrchestratorCall(SafeTx memory safeTx, bytes memory data) internal pure {
        assertEq(safeTx.to, address(ORCHESTRATOR), "orchestrator");
        assertEq(safeTx.value, 0, "value");
        assertEq(safeTx.data, data, "calldata");
        assertEq(uint8(safeTx.operation), uint8(Enum.Operation.Call), "operation");
    }

    function assertMovedAndRecorded() internal {
        executeBundle();
        sScript.callAssertPostState();
        assertTrue(ORCHESTRATOR.hasRole(bytes32(0), timelock), "timelock admin");
        assertFalse(ORCHESTRATOR.hasRole(bytes32(0), address(safe)), "Safe not admin");
        assertEq(LibStoxMigrations.head(), declaredId(), "recorded");
    }

    /// With the Safe the only admin: the grant, the renounce, then the record.
    function testSafeAsSoleAdminIsGrantedThenRenouncedThenRecorded() external {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 3, "the grant, the renounce, then the record");
        assertOrchestratorCall(txs[0], abi.encodeCall(IAccessControl.grantRole, (bytes32(0), timelock)));
        assertOrchestratorCall(txs[1], abi.encodeCall(IAccessControl.renounceRole, (bytes32(0), address(safe))));
        assertMovedAndRecorded();
    }

    /// The timelock already holds `DEFAULT_ADMIN_ROLE`: the renounce, then the record.
    function testTimelockAlreadyAdminIsRenouncedThenRecorded() external {
        vm.prank(address(safe));
        ORCHESTRATOR.grantRole(bytes32(0), timelock);
        sScript.callPreflight();
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 2, "the renounce then the record");
        assertOrchestratorCall(txs[0], abi.encodeCall(IAccessControl.renounceRole, (bytes32(0), address(safe))));
        assertMovedAndRecorded();
    }

    /// The Safe already handed admin to the timelock and renounced it: the record alone.
    function testMoveAlreadyDoneIsTheRecordAlone() external {
        vm.startPrank(address(safe));
        ORCHESTRATOR.grantRole(bytes32(0), timelock);
        ORCHESTRATOR.renounceRole(bytes32(0), address(safe));
        vm.stopPrank();
        sScript.callPreflight();
        assertEq(sScript.callAuthorBundle().length, 1, "the record alone");
        assertMovedAndRecorded();
    }

    function testPreflightRefusesSafeWithoutEmergency() external {
        bytes32 emergency = ORCHESTRATOR.EMERGENCY_ROLE();
        sScript.callPreflight();
        vm.mockCall(
            address(ORCHESTRATOR), abi.encodeCall(IAccessControl.hasRole, (emergency, address(safe))), abi.encode(false)
        );
        vm.expectRevert(abi.encodeWithSelector(RoleNotHeld.selector, emergency, address(safe)));
        sScript.callPreflight();
    }

    function testPostStateRefusesMissingRole() external {
        executeBundle();
        sScript.callAssertPostState();

        bytes32[2] memory roles = [bytes32(0), ORCHESTRATOR.EMERGENCY_ROLE()];
        address[2] memory holders = [timelock, address(safe)];
        for (uint256 i = 0; i < roles.length; i++) {
            vm.clearMockedCalls();
            vm.mockCall(
                address(ORCHESTRATOR), abi.encodeCall(IST0xOrchestratorV1.vaultLogicIsExpected, ()), abi.encode(true)
            );
            vm.mockCall(
                address(ORCHESTRATOR), abi.encodeCall(IAccessControl.hasRole, (roles[i], holders[i])), abi.encode(false)
            );
            vm.expectRevert(abi.encodeWithSelector(RoleNotHeld.selector, roles[i], holders[i]));
            sScript.callAssertPostState();
        }
    }

    function testPostStateRefusesTheSafeAsAdmin() external {
        executeBundle();
        sScript.callAssertPostState();
        vm.prank(timelock);
        ORCHESTRATOR.grantRole(bytes32(0), address(safe));
        vm.expectRevert(abi.encodeWithSelector(RoleHeld.selector, bytes32(0), address(safe)));
        sScript.callAssertPostState();
    }
}
