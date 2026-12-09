// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

<<<<<<< HEAD
import {SafeTx} from "rain-deploy-0.1.56/src/lib/LibSafeTx.sol";
import {LibSafeFork} from "rain-deploy-0.1.56/src/lib/LibSafeFork.sol";
=======
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeTx} from "rain-deploy-0.1.56/src/lib/LibSafeTx.sol";
import {LibSafeFork} from "rain-deploy-0.1.56/src/lib/LibSafeFork.sol";
>>>>>>> origin/main

import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibZerogOrchestratorRoles, ZerogOrchestratorRoleNotGranted} from "../../src/lib/LibZerogOrchestratorRoles.sol";
import {RoleGrant} from "../../src/lib/RoleGrant.sol";
import {LibTestBeaconInitialOwnerBind} from "../lib/LibTestBeaconInitialOwnerBind.sol";
import {LibTestPreBackfillFork} from "../lib/LibTestPreBackfillFork.sol";
import {IRecordScriptHooks, RootLineRecordScriptTest} from "../lib/RootLineRecordScriptTest.sol";
import {BackfillMigrationRegistryV5Harness} from "./BackfillMigrationRegistryV5Harness.sol";
import {CreateZerogTokensHarness} from "./CreateZerogTokensHarness.sol";
import {ExecuteZerogOrchestratorRolesHarness} from "./ExecuteZerogOrchestratorRolesHarness.sol";

/// @title ExecuteZerogOrchestratorRolesOffZerogRootLineTest
/// @notice On HyperEVM the five grants already hold and nothing is scheduled, so the bundle is the record alone, right
/// after the service-signer revoke's execution. HyperEVM at its pinned pre-backfill block, with the executed V5
/// backfill bundle, the 0G token creation's record, the 0G orchestrator roles' schedule record and the revoke's
/// schedule bundle.
contract ExecuteZerogOrchestratorRolesOffZerogRootLineTest is RootLineRecordScriptTest {
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new ExecuteZerogOrchestratorRolesHarness("off-zerog-root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER;
    }

    function landBeforeOnto() internal override {
        LibTestPreBackfillFork.select(vm, LibStoxDeployNetworks.HYPEREVM);
        assertEq(block.chainid, LibSafeInvariants.HYPEREVM_CHAIN_ID, "HyperEVM");
        Safe chainSafe = Safe(payable(safeAddress()));
        LibSafeFork.executeBundle(
            vm, chainSafe, new BackfillMigrationRegistryV5Harness("off-zerog-execute").callAuthorBundle()
        );
        CreateZerogTokensHarness creation = new CreateZerogTokensHarness("off-zerog-execute");
        creation.callPreflight();
        LibSafeFork.executeBundle(vm, chainSafe, creation.callAuthorBundle());
        creation.callAssertPostState();
        LibTestBeaconInitialOwnerBind.executeZerogOrchestratorRolesScheduleRecord(
            vm, safeAddress(), "off-zerog-execute"
        );
        LibTestBeaconInitialOwnerBind.executeServiceSignerRevokeSchedule(vm, safeAddress(), "off-zerog-execute");
    }

    /// @dev The revoke's execution bundle, after the delay.
    function landOnto() internal override {
        LibTestBeaconInitialOwnerBind.executeServiceSignerRevokeExecution(vm, safeAddress(), "off-zerog-onto");
    }

    function testBundleIsTheRecordAlone() external view {
        LibZerogOrchestratorRoles.assertGranted();
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 1, "bundle length");
    }

    /// @notice With nothing scheduled, the preflight refuses each grant missing while the other four hold.
    function testPreflightRefusesEachGrantMissing() external {
        (address[] memory targets, RoleGrant[] memory grants) = LibZerogOrchestratorRoles.grants();
        for (uint256 grantIndex = 0; grantIndex < targets.length; grantIndex++) {
            vm.mockCall(
                targets[grantIndex],
                abi.encodeCall(IAccessControl.hasRole, (grants[grantIndex].role, grants[grantIndex].grantee)),
                abi.encode(false)
            );
            vm.expectRevert(
                abi.encodeWithSelector(
                    ZerogOrchestratorRoleNotGranted.selector,
                    targets[grantIndex],
                    grants[grantIndex].role,
                    grants[grantIndex].grantee
                )
            );
            sScript.callPreflight();
            vm.clearMockedCalls();
        }
    }
}
