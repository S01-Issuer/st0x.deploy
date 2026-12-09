// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

<<<<<<< HEAD
import {SafeTx} from "rain-deploy-0.1.56/src/lib/LibSafeTx.sol";
=======
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {SafeTx} from "rain-deploy-0.1.56/src/lib/LibSafeTx.sol";
>>>>>>> origin/main

import {ExpectedGrantMissing, LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibOrchestratorInvariants, OrchestratorRoleMissing} from "../../src/lib/LibOrchestratorInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {RoleGrant} from "../../src/lib/RoleGrant.sol";
import {IRecordScriptHooks, RootLineRecordScriptTest} from "../lib/RootLineRecordScriptTest.sol";
import {ExecuteZerogOrchestratorRolesHarness} from "./ExecuteZerogOrchestratorRolesHarness.sol";
import {ZerogRootLineFixture} from "./ZerogRootLineFixture.sol";

/// @title ExecuteZerogOrchestratorRolesRootLineTest
/// @notice The execution's record on live 0G, onto the service-signer revoke's execution record, once the batch has
/// executed.
contract ExecuteZerogOrchestratorRolesRootLineTest is ZerogRootLineFixture, RootLineRecordScriptTest {
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new ExecuteZerogOrchestratorRolesHarness("root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER;
    }

    /// @dev The schedule as the signers land it, then the revoke's schedule record alone.
    function landBeforeOnto() internal override {
        forkZerogAtTheTokenRecord();
        landZerogLineBefore(LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER);
    }

    /// @dev The revoke's execution record alone, then the batch executed after the delay.
    function landOnto() internal override {
        landZerogLineThrough(LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER);
        executeAfterTheDelay();
    }

    function testBundleIsTheRecordAlone() external view {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 1, "bundle length");
    }

    /// @dev The landed post-state with `role` on `target` reading as not held by `holder`.
    function postStateWithoutRole(address target, bytes32 role, address holder, bytes memory refusal) internal {
        vm.mockCall(target, abi.encodeCall(IAccessControl.hasRole, (role, holder)), abi.encode(false));
        vm.expectRevert(refusal);
        sScript.callAssertPostState();
        vm.clearMockedCalls();
    }

    /// The post-state refuses the US authoriser missing any pair `LibIdealRoles` expects of it, not only the batch's.
    function testPostStateRefusesTheAuthoriserMissingAnExpectedGrant() external {
        executeBundle();
        sScript.callAssertPostState();
        address authoriser = LibAuthoriserInvariants.activeChainAuthoriser();
        RoleGrant[] memory expected = LibAuthoriserInvariants.expectedGrants(
            safeAddress(), LibTimelockInvariants.timelockForChainId(block.chainid)
        );
        for (uint256 i = 0; i < expected.length; i++) {
            if (i == LibAuthoriserInvariants.ORCHESTRATOR_GRANT_INDEX) continue;
            if (i == LibAuthoriserInvariants.ORCHESTRATOR_GRANT_INDEX + 1) continue;
            postStateWithoutRole(
                authoriser,
                expected[i].role,
                expected[i].grantee,
                abi.encodeWithSelector(ExpectedGrantMissing.selector, authoriser, expected[i].role, expected[i].grantee)
            );
        }
    }

    /// The post-state refuses the orchestrator without the timelock as its admin, a pair outside the batch.
    function testPostStateRefusesTheOrchestratorWithoutItsTimelockAdmin() external {
        executeBundle();
        sScript.callAssertPostState();
        address orchestrator = LibOrchestratorInvariants.ST0X_ORCHESTRATOR_INSTANCE;
        address timelock = LibTimelockInvariants.timelockForChainId(block.chainid);
        postStateWithoutRole(
            orchestrator,
            bytes32(0),
            timelock,
            abi.encodeWithSelector(OrchestratorRoleMissing.selector, orchestrator, bytes32(0), timelock)
        );
    }
}
