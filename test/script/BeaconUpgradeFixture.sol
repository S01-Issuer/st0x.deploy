// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeTx} from "rain-deploy-0.1.38/src/lib/LibSafeTx.sol";
import {LibSafeFork} from "rain-deploy-0.1.38/src/lib/LibSafeFork.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.38/src/lib/LibSafeTxBuilderJson.sol";
import {SafeBundleScript} from "rain-deploy-0.1.38/src/abstract/SafeBundleScript.sol";

import {scheduleBeaconUpgradeDeclaration, BEACON_UPGRADE_FACET, BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION, BEACON_UPGRADE_WRAPPED_TOKEN_VAULT_IMPLEMENTATION} from "../../script/20261021-schedule-beacon-upgrade.s.sol";
import {ScheduleBeaconUpgradeHarness} from "./ScheduleBeaconUpgradeHarness.sol";
import {BackfillMigrationRegistryV5Harness} from "./BackfillMigrationRegistryV5Harness.sol";
import {OrchestratorAdminToTimelockHarness} from "./OrchestratorAdminToTimelockHarness.sol";
import {LibTestBeaconInitialOwnerBind} from "../lib/LibTestBeaconInitialOwnerBind.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {HandSafeOwnedBaseVaultsToTimelockHarness} from "./HandSafeOwnedBaseVaultsToTimelockHarness.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibBeaconUpgrade} from "../../src/lib/LibBeaconUpgrade.sol";
import {LibTestDeploy} from "../lib/LibTestDeploy.sol";

/// @title BeaconUpgradeFixture
/// @notice Brings a forked deployment network through the beacon upgrade's
/// steps as the Safe and the executing key would.
abstract contract BeaconUpgradeFixture is Test {
    /// @notice Lands, as the Safe would, the root-line records before the
    /// beacon schedule: the V5 backfill, the 0G token creation record, the
    /// beacon-initial-owner bind, the orchestrator admin move, then the
    /// Safe-owned Base vault handover; then the root approves the timelock,
    /// which writes each batch's record.
    function advanceRootLineToBeaconSchedule() internal {
        Safe safe = Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
        BackfillMigrationRegistryV5Harness backfill = new BackfillMigrationRegistryV5Harness("beacon-upgrade");
        backfill.callPreflight();
        LibSafeFork.executeBundle(vm, safe, backfill.callAuthorBundle());
        LibTestBeaconInitialOwnerBind.execute(vm, address(safe), "beacon-upgrade");
        OrchestratorAdminToTimelockHarness adminMove = new OrchestratorAdminToTimelockHarness("beacon-upgrade");
        adminMove.callPreflight();
        LibSafeFork.executeBundle(vm, safe, adminMove.callAuthorBundle());
        HandSafeOwnedBaseVaultsToTimelockHarness handover =
            new HandSafeOwnedBaseVaultsToTimelockHarness("beacon-upgrade");
        handover.callPreflight();
        LibSafeFork.executeBundle(vm, safe, handover.callAuthorBundle());
        LibTestRootLine.approve(vm, LibTimelockInvariants.timelockForChainId(block.chainid));
        assertEq(LibStoxMigrations.head(), scheduleBeaconUpgradeDeclaration().onto, "line at the beacon onto");
    }

    /// @notice `run()` authors and proves the bundle on a snapshot, `verify`
    /// holds the artifact to the live re-derivation, and the artifact is then
    /// executed by the owners as the Safe UI would.
    function authorVerifyExecute(address script, string memory artifactPath) internal {
        uint256 preRun = vm.snapshotState();
        SafeBundleScript(script).run();
        vm.revertToState(preRun);
        SafeBundleScript(script).verify(artifactPath);
        (, address artifactSafe, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(artifactPath));
        assertEq(artifactSafe, LibSafeInvariants.safeForChainId(block.chainid), "artifact Safe");
        uint256 gasBefore = gasleft();
        LibSafeFork.executeBundle(vm, Safe(payable(artifactSafe)), txs);
        console2.log("Safe bundle execution gas (upper bound, includes signing):", gasBefore - gasleft());
    }

    /// @notice Executes `txs[0 .. count)` from the chain's Safe.
    function executePrefix(SafeTx[] memory txs, uint256 count) internal {
        SafeTx[] memory prefix = new SafeTx[](count);
        for (uint256 txIndex = 0; txIndex < count; txIndex++) {
            prefix[txIndex] = txs[txIndex];
        }
        LibSafeFork.executeBundle(vm, Safe(payable(LibSafeInvariants.safeForChainId(block.chainid))), prefix);
    }

    /// @notice Deploys the underlying snapshot and plants the three
    /// implementations at their pinned addresses, running their constructors
    /// there (the facet's `_SELF`).
    function plantImplementations() internal {
        LibTestDeploy.deployUnderlyingSnapshot(vm);
        deployCodeTo("src/concrete/StoxCorporateActionsFacet.sol:StoxCorporateActionsFacet", BEACON_UPGRADE_FACET);
        deployCodeTo(
            "src/concrete/StoxReceiptVault.sol:StoxReceiptVault", BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION
        );
        deployCodeTo(
            "src/concrete/StoxWrappedTokenVault.sol:StoxWrappedTokenVault",
            BEACON_UPGRADE_WRAPPED_TOKEN_VAULT_IMPLEMENTATION
        );
    }

    /// @notice From the line at the beacon onto: plants the implementations
    /// and lands the beacon bundle.
    function landBeaconSchedule() internal {
        plantImplementations();
        ScheduleBeaconUpgradeHarness beacons = new ScheduleBeaconUpgradeHarness("prepare");
        LibSafeFork.executeBundle(
            vm, Safe(payable(LibSafeInvariants.safeForChainId(block.chainid))), beacons.callAuthorBundle()
        );
    }
}
