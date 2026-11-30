// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibMigrationRegistry} from "rain-deploy-0.1.43/src/lib/LibMigrationRegistry.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.43/src/lib/LibRegistryAuthority.sol";
import {SafeTx} from "rain-deploy-0.1.43/src/lib/LibSafeTx.sol";
import {LibSafeFork} from "rain-deploy-0.1.43/src/lib/LibSafeFork.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.43/src/lib/LibSafeTxBuilderJson.sol";

import {scheduleZerogOrchestratorRolesDeclaration} from "../../script/20261123-schedule-zerog-orchestrator-roles.s.sol";
import {executeZerogOrchestratorRolesDeclaration} from "../../script/20261123-execute-zerog-orchestrator-roles.s.sol";
import {bindBeaconInitialOwnerDeclaration} from "../../script/20261022-bind-beacon-initial-owner.s.sol";
import {orchestratorAdminToTimelockDeclaration} from "../../script/20261006-orchestrator-admin-to-timelock.s.sol";
import {
    handSafeOwnedBaseVaultsToTimelockDeclaration
} from "../../script/20261103-hand-safe-owned-base-vaults-to-timelock.s.sol";
import {
    scheduleUnderlyingNamingBeaconsDeclaration
} from "../../script/20261021-schedule-underlying-naming-beacons.s.sol";
import {scheduleUnderlyingNamingRenameDeclaration} from "../../script/20261021-schedule-underlying-naming-rename.s.sol";
import {executeUnderlyingNamingDeclaration} from "../../script/20261021-execute-underlying-naming.s.sol";
import {
    scheduleRevokeServiceSignerDeclaration
} from "../../script/20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol";
import {
    executeRevokeServiceSignerDeclaration
} from "../../script/20261109-execute-revoke-service-signer-deposit-withdraw.s.sol";
import {qsepSetFleetAuthoriserDeclaration} from "../../script/20261111-qsep-set-fleet-authoriser.s.sol";
import {bindOrchestratorConfigDeclaration} from "../../script/20261113-bind-orchestrator-config.s.sol";
import {BindAuthoriserInitialAdminHarness} from "./BindAuthoriserInitialAdminHarness.sol";
import {ZerogOrchestratorRolesFixture} from "./ZerogOrchestratorRolesFixture.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibStoxMigrations, UnexpectedMigrationLine} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibTestConfigRegistryDelegates} from "../lib/LibTestConfigRegistryDelegates.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";

/// @title BindAuthoriserInitialAdminZerogTest
/// @notice The bind on live 0G at the token creation's record, with the line's
/// later records written by the Safe through the orchestrator config and the
/// root's unscoped approval of the Safe written on the fork. The expected
/// admin is the timelock derived from 0G's Safe.
contract BindAuthoriserInitialAdminZerogTest is ZerogOrchestratorRolesFixture {
    function writeRecord(ScriptDeclaration memory declared) internal {
        LibTestRootLine.write(vm, address(zerogSafe()), declared.id, declared.onto);
    }

    function advanceRootLineToOrchestratorConfigOnto() internal {
        writeRecord(scheduleZerogOrchestratorRolesDeclaration());
        writeRecord(executeZerogOrchestratorRolesDeclaration());
        writeRecord(bindBeaconInitialOwnerDeclaration());
        writeRecord(orchestratorAdminToTimelockDeclaration());
        writeRecord(handSafeOwnedBaseVaultsToTimelockDeclaration());
        writeRecord(scheduleUnderlyingNamingBeaconsDeclaration());
        writeRecord(scheduleUnderlyingNamingRenameDeclaration());
        writeRecord(executeUnderlyingNamingDeclaration());
        writeRecord(scheduleRevokeServiceSignerDeclaration());
        writeRecord(executeRevokeServiceSignerDeclaration());
        writeRecord(qsepSetFleetAuthoriserDeclaration());
    }

    function testBindBundleOnZerog() external {
        forkZerogAtTheTokenRecord();
        BindAuthoriserInitialAdminHarness script = new BindAuthoriserInitialAdminHarness("zerog");
        address safe = address(zerogSafe());
        address timelock = LibTimelockInvariants.expectedTimelockAddress(safe);
        bytes32 id = LibStoxMigrations.BIND_AUTHORISER_INITIAL_ADMIN;
        LibTestConfigRegistryDelegates.approveUnscoped(vm, safe);

        vm.expectRevert(abi.encodeWithSelector(UnexpectedMigrationLine.selector, LibStoxMigrations.CREATE_ZEROG_TOKENS));
        script.callPreflight();
        advanceRootLineToOrchestratorConfigOnto();
        vm.expectRevert(
            abi.encodeWithSelector(UnexpectedMigrationLine.selector, LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER)
        );
        script.callPreflight();
        writeRecord(bindOrchestratorConfigDeclaration());

        uint256 preRun = vm.snapshotState();
        script.run();
        vm.revertToState(preRun);

        string memory artifactPath = script.callArtifactPath();
        script.verify(artifactPath);

        (, address artifactSafe, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(artifactPath));
        assertEq(artifactSafe, safe, "artifact Safe");
        LibSafeFork.executeBundle(vm, zerogSafe(), txs);

        assertEq(LibStoxConfig.authoriserInitialAdmin(), timelock, "bound admin");
        assertTrue(
            timelock != LibTimelockInvariants.timelockForChainId(LibSafeInvariants.BASE_CHAIN_ID), "not Base's admin"
        );
        assertEq(LibStoxMigrations.applied(id), block.timestamp, "record moment");
        assertEq(LibStoxMigrations.head(), id, "line head");
        assertEq(
            LibMigrationRegistry.appliedOntoV5(LibRegistryAuthority.ROOT_AUTHORITY, LibStoxMigrations.NAMESPACE, id),
            LibStoxMigrations.BIND_ORCHESTRATOR_CONFIG,
            "record onto"
        );
        assertEq(
            LibMigrationRegistry.appliedByV5(LibRegistryAuthority.ROOT_AUTHORITY, LibStoxMigrations.NAMESPACE, id),
            safe,
            "record writer"
        );

        vm.expectRevert(abi.encodeWithSelector(UnexpectedMigrationLine.selector, id));
        script.callPreflight();
    }
}
