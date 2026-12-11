// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeTx} from "rain-deploy-0.1.56/src/lib/LibSafeTx.sol";
import {LibSafeFork} from "rain-deploy-0.1.56/src/lib/LibSafeFork.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.56/src/lib/LibSafeTxBuilderJson.sol";
import {SafeBundleScript} from "rain-deploy-0.1.56/src/abstract/SafeBundleScript.sol";

import {
    scheduleBeaconUpgradeDeclaration,
    BEACON_UPGRADE_FACET,
    BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION,
    BEACON_UPGRADE_WRAPPED_TOKEN_VAULT_IMPLEMENTATION
} from "../../script/20261021-schedule-beacon-upgrade.s.sol";
import {
    handSafeOwnedBaseVaultsToTimelockDeclaration
} from "../../script/20261103-hand-safe-owned-base-vaults-to-timelock.s.sol";
import {qsepSetFleetAuthoriserDeclaration} from "../../script/20261111-qsep-set-fleet-authoriser.s.sol";
import {bindOrchestratorConfigDeclaration} from "../../script/20261113-bind-orchestrator-config.s.sol";
import {bindAuthoriserInitialAdminDeclaration} from "../../script/20261130-bind-authoriser-initial-admin.s.sol";
import {fillZerogTokenSlotsDeclaration} from "../../script/20261207-fill-zerog-token-slots.s.sol";
import {createZerogAntZerostackDeclaration} from "../../script/20261208-create-zerog-ant-zerostack.s.sol";
import {ScheduleBeaconUpgradeHarness} from "./ScheduleBeaconUpgradeHarness.sol";
import {BackfillMigrationRegistryV5Harness} from "./BackfillMigrationRegistryV5Harness.sol";
import {OrchestratorAdminToTimelockHarness} from "./OrchestratorAdminToTimelockHarness.sol";
import {HandSafeOwnedBaseVaultsToTimelockHarness} from "./HandSafeOwnedBaseVaultsToTimelockHarness.sol";
import {LibTestBeaconInitialOwnerBind} from "../lib/LibTestBeaconInitialOwnerBind.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";

/// @title BeaconUpgradeFixture
/// @notice Brings a forked deployment network to the beacon upgrade's onto,
/// and through the beacon upgrade's steps, as the Safe and the executing key
/// would.
abstract contract BeaconUpgradeFixture is Test {
    function writeRecord(ScriptDeclaration memory declared) internal {
        LibTestRootLine.write(vm, LibSafeInvariants.safeForChainId(block.chainid), declared.id, declared.onto);
    }

    function writeTimelockRecord(ScriptDeclaration memory declared) internal {
        LibTestRootLine.write(vm, LibTimelockInvariants.timelockForChainId(block.chainid), declared.id, declared.onto);
    }

    /// @notice Lands, as the Safe would, the root-line records before the 0G
    /// orchestrator roles' schedule: the V5 backfill, then the 0G token
    /// creation record.
    function advanceRootLineToTokenCreation() internal {
        address safe = LibSafeInvariants.safeForChainId(block.chainid);
        BackfillMigrationRegistryV5Harness backfill = new BackfillMigrationRegistryV5Harness("revoke");
        backfill.callPreflight();
        LibSafeFork.executeBundle(vm, Safe(payable(safe)), backfill.callAuthorBundle());
        LibTestBeaconInitialOwnerBind.executeZerogTokensRecord(vm, safe, "revoke");
    }

    function landZerogOrchestratorRolesSchedule() internal {
        LibTestBeaconInitialOwnerBind.executeZerogOrchestratorRolesScheduleRecord(
            vm, LibSafeInvariants.safeForChainId(block.chainid), "revoke"
        );
    }

    /// @notice Lands the root line up to the tQSEP record's onto.
    function advanceRootLineToQsepOnto() internal {
        advanceRootLineToTokenCreation();
        landZerogOrchestratorRolesSchedule();
        assertEq(LibStoxMigrations.head(), qsepSetFleetAuthoriserDeclaration().onto, "line at the tQSEP onto");
    }

    function landQsepSetFleetAuthoriser() internal {
        LibTestBeaconInitialOwnerBind.executeQsepSetFleetAuthoriser(
            vm, LibSafeInvariants.safeForChainId(block.chainid), "revoke"
        );
    }

    /// @notice Lands, as the Safe would, the root line up to the Safe-owned
    /// Base vault handover's onto: the line to the tQSEP record's onto, the
    /// tQSEP bundle, the 0G orchestrator roles' execution record, the
    /// beacon-initial-owner bind, then the orchestrator admin move.
    function advanceRootLineToHandoverOnto() internal {
        advanceRootLineToQsepOnto();
        landQsepSetFleetAuthoriser();
        address safe = LibSafeInvariants.safeForChainId(block.chainid);
        LibTestBeaconInitialOwnerBind.executeZerogOrchestratorRolesExecutionRecord(vm, safe, "revoke");
        LibTestBeaconInitialOwnerBind.executeBind(vm, safe, "revoke");
        OrchestratorAdminToTimelockHarness adminMove = new OrchestratorAdminToTimelockHarness("revoke");
        adminMove.callPreflight();
        LibSafeFork.executeBundle(vm, Safe(payable(safe)), adminMove.callAuthorBundle());
        assertEq(
            LibStoxMigrations.head(), handSafeOwnedBaseVaultsToTimelockDeclaration().onto, "line at the handover onto"
        );
    }

    function landHandover() internal {
        HandSafeOwnedBaseVaultsToTimelockHarness handover = new HandSafeOwnedBaseVaultsToTimelockHarness("revoke");
        handover.callPreflight();
        LibSafeFork.executeBundle(
            vm, Safe(payable(LibSafeInvariants.safeForChainId(block.chainid))), handover.callAuthorBundle()
        );
    }

    /// @notice Lands the root line up to the orchestrator config bind's onto:
    /// the line to the Safe-owned Base vault handover's onto, then the
    /// handover.
    function advanceRootLineToOrchestratorConfigOnto() internal {
        advanceRootLineToHandoverOnto();
        landHandover();
        assertEq(
            LibStoxMigrations.head(), bindOrchestratorConfigDeclaration().onto, "line at the orchestrator config onto"
        );
    }

    /// @notice Lands the root line up to the beacon schedule's onto: the line
    /// to the orchestrator config bind's onto, then the records of the two
    /// binds, the 0G token slot fill and the 0G tANT and tZSTK creation,
    /// written by the Safe; then the root approves the timelock, which writes
    /// each beacon batch's record.
    function advanceRootLineToBeaconSchedule() internal {
        advanceRootLineToOrchestratorConfigOnto();
        writeRecord(bindOrchestratorConfigDeclaration());
        writeRecord(bindAuthoriserInitialAdminDeclaration());
        writeRecord(fillZerogTokenSlotsDeclaration());
        writeRecord(createZerogAntZerostackDeclaration());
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

    /// @notice Plants the three implementations at their pinned addresses,
    /// running their constructors there (the facet's `_SELF`).
    function plantImplementations() internal {
        deployCodeTo("src/concrete/StoxCorporateActionsFacet.sol:StoxCorporateActionsFacet", BEACON_UPGRADE_FACET);
        deployCodeTo("src/concrete/StoxReceiptVault.sol:StoxReceiptVault", BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION);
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
