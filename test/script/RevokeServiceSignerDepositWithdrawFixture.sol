// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {LibSafeFork} from "rain-deploy-0.1.62/src/lib/LibSafeFork.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.62/src/lib/LibSafeTxBuilderJson.sol";
import {SafeBundleScript} from "rain-deploy-0.1.62/src/abstract/SafeBundleScript.sol";

import {
    handSafeOwnedBaseVaultsToTimelockDeclaration
} from "../../script/20261103-hand-safe-owned-base-vaults-to-timelock.s.sol";
import {
    scheduleRevokeServiceSignerDeclaration
} from "../../script/20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol";
import {qsepSetFleetAuthoriserDeclaration} from "../../script/20261111-qsep-set-fleet-authoriser.s.sol";
import {bindOrchestratorConfigDeclaration} from "../../script/20261113-bind-orchestrator-config.s.sol";
import {bindAuthoriserInitialAdminDeclaration} from "../../script/20261130-bind-authoriser-initial-admin.s.sol";
import {fillZerogTokenSlotsDeclaration} from "../../script/20261207-fill-zerog-token-slots.s.sol";
import {createZerogAntZerostackDeclaration} from "../../script/20261208-create-zerog-ant-zerostack.s.sol";
import {createZerogAioDeclaration} from "../../script/20261223-create-zerog-aio.s.sol";
import {
    ScheduleRevokeServiceSignerDepositWithdrawHarness
} from "./ScheduleRevokeServiceSignerDepositWithdrawHarness.sol";
import {BackfillMigrationRegistryV5Harness} from "./BackfillMigrationRegistryV5Harness.sol";
import {OrchestratorAdminToTimelockHarness} from "./OrchestratorAdminToTimelockHarness.sol";
import {HandSafeOwnedBaseVaultsToTimelockHarness} from "./HandSafeOwnedBaseVaultsToTimelockHarness.sol";
import {LibTestBeaconInitialOwnerBind} from "../lib/LibTestBeaconInitialOwnerBind.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";

/// @title RevokeServiceSignerDepositWithdrawFixture
/// @notice Brings a forked deployment network to the service-signer revoke's
/// onto as the Safe would.
abstract contract RevokeServiceSignerDepositWithdrawFixture is Test {
    function writeRecord(ScriptDeclaration memory declared) internal {
        LibTestRootLine.write(vm, LibSafeInvariants.safeForChainId(block.chainid), declared.id, declared.onto);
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

    /// @notice Lands the root line up to the revoke schedule's onto: the line
    /// to the orchestrator config bind's onto, then the records of the two
    /// binds, the 0G token slot fill, the 0G tANT and tZSTK creation and
    /// the 0G tAIO creation, written by the Safe.
    function advanceRootLineToRevokeSchedule() internal {
        advanceRootLineToOrchestratorConfigOnto();
        writeRecord(bindOrchestratorConfigDeclaration());
        writeRecord(bindAuthoriserInitialAdminDeclaration());
        writeRecord(fillZerogTokenSlotsDeclaration());
        writeRecord(createZerogAntZerostackDeclaration());
        writeRecord(createZerogAioDeclaration());
        assertEq(LibStoxMigrations.head(), scheduleRevokeServiceSignerDeclaration().onto, "line at the revoke onto");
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

    /// @notice Lands the schedule bundle's batch without its record.
    function scheduleRevokeBatch() internal {
        executePrefix(new ScheduleRevokeServiceSignerDepositWithdrawHarness("schedule-batch").callAuthorBundle(), 1);
    }

    function serviceSignerHolds(bytes32 role) internal view returns (bool) {
        return IAccessControl(LibAuthoriserInvariants.authoriserForChainId(block.chainid))
            .hasRole(role, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C);
    }
}
