// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {MIGRATION_HEAD_GENESIS} from "rain-deploy-0.1.57/src/interface/IMigrationRegistryV5.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";
import {SafeTx} from "rain-deploy-0.1.57/src/lib/LibSafeTx.sol";
import {LibSafeFork} from "rain-deploy-0.1.57/src/lib/LibSafeFork.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.57/src/lib/LibSafeTxBuilderJson.sol";

import {ITimelockControllerState, LibTimelockController} from "rain-deploy-0.1.57/src/lib/LibTimelockController.sol";

import {
    OrchestratorBeaconCodehashMismatch,
    SafeNotOrchestratorConfigDelegate
} from "../../script/20261113-bind-orchestrator-config.s.sol";
import {BindOrchestratorConfigHarness} from "./BindOrchestratorConfigHarness.sol";
import {RevokeServiceSignerDepositWithdrawFixture} from "./RevokeServiceSignerDepositWithdrawFixture.sol";
import {LibProdDeployCurrent} from "../../src/generated/LibProdDeployCurrent.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations, UnexpectedMigrationLine} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibTestConfigRegistryDelegates} from "../lib/LibTestConfigRegistryDelegates.sol";
import {LibTestOrchestratorConfigBind} from "../lib/LibTestOrchestratorConfigBind.sol";
import {LibTestPreBackfillFork} from "../lib/LibTestPreBackfillFork.sol";

/// @title BindOrchestratorConfigTest
/// @notice The bind on every deployment network at its pinned pre-backfill
/// block, with the root line advanced through the Safe-owned Base vault
/// handover and the root's unscoped approval of the Safe written on the fork.
contract BindOrchestratorConfigTest is RevokeServiceSignerDepositWithdrawFixture {
    function onChain(string memory message) internal view returns (string memory) {
        return string.concat(vm.toString(block.chainid), ": ", message);
    }

    function assertBundle(string memory network) internal {
        LibTestPreBackfillFork.select(vm, network);
        BindOrchestratorConfigHarness script = new BindOrchestratorConfigHarness(network);
        address safe = LibSafeInvariants.safeForChainId(block.chainid);
        bytes32 id = LibStoxMigrations.BIND_ORCHESTRATOR_CONFIG;
        LibTestOrchestratorConfigBind.approveSafe(vm, safe);

        vm.expectRevert(abi.encodeWithSelector(UnexpectedMigrationLine.selector, MIGRATION_HEAD_GENESIS));
        script.callPreflight();
        advanceRootLineToHandoverOnto();
        vm.expectRevert(
            abi.encodeWithSelector(UnexpectedMigrationLine.selector, LibStoxMigrations.ORCHESTRATOR_ADMIN_TO_TIMELOCK)
        );
        script.callPreflight();
        landHandover();

        uint256 preRun = vm.snapshotState();
        script.run();
        vm.revertToState(preRun);

        string memory artifactPath = script.callArtifactPath();
        script.verify(artifactPath);

        (, address artifactSafe, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(artifactPath));
        assertEq(artifactSafe, safe, onChain("artifact Safe"));
        LibSafeFork.executeBundle(vm, Safe(payable(safe)), txs);

        assertEq(
            LibTestOrchestratorConfigBind.boundBeacon(),
            LibTestOrchestratorConfigBind.liveBeacon(),
            onChain("bound beacon")
        );
        assertEq(
            LibStoxConfig.orchestratorInitialAdmin(),
            LibTimelockInvariants.timelockForChainId(block.chainid),
            onChain("bound initial admin")
        );
        assertEq(LibStoxMigrations.applied(id), block.timestamp, onChain("record moment"));
        assertEq(LibStoxMigrations.head(), id, onChain("line head"));

        vm.expectRevert(abi.encodeWithSelector(UnexpectedMigrationLine.selector, id));
        script.callPreflight();
    }

    function handoverRecordedWithoutUnscopedApproval(string memory tag)
        internal
        returns (BindOrchestratorConfigHarness, address)
    {
        LibTestPreBackfillFork.select(vm, LibStoxDeployNetworks.HYPEREVM);
        BindOrchestratorConfigHarness script = new BindOrchestratorConfigHarness(tag);
        address safe = LibSafeInvariants.safeForChainId(block.chainid);
        advanceRootLineToHandoverOnto();
        landHandover();
        LibTestConfigRegistryDelegates.revokeUnscoped(vm, safe);
        return (script, safe);
    }

    function handoverRecordedApproved(string memory tag) internal returns (BindOrchestratorConfigHarness, address) {
        LibTestPreBackfillFork.select(vm, LibStoxDeployNetworks.HYPEREVM);
        BindOrchestratorConfigHarness script = new BindOrchestratorConfigHarness(tag);
        address safe = LibSafeInvariants.safeForChainId(block.chainid);
        LibTestOrchestratorConfigBind.approveSafe(vm, safe);
        advanceRootLineToHandoverOnto();
        landHandover();
        return (script, safe);
    }

    /// The chain's own timelock, not the candidate suite timelock, is the one checked.
    function testPreflightRefusesTheChainsTimelockOffState() external {
        (BindOrchestratorConfigHarness script,) = handoverRecordedApproved("timelock-off-state");
        address timelock = LibTimelockInvariants.timelockForChainId(block.chainid);
        assertTrue(timelock != LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK, "not the candidate timelock");
        script.callPreflight();
        vm.mockCall(timelock, abi.encodeCall(ITimelockControllerState.getMinDelay, ()), abi.encode(uint256(1)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockMinDelayMismatch.selector,
                timelock,
                LibTimelockInvariants.TIMELOCK_MIN_DELAY,
                1
            )
        );
        script.callPreflight();
    }

    /// The chain's live orchestrator beacon, not the current-source candidate, must have its pinned codehash.
    function testPreflightRefusesTheLiveBeaconOffItsCodehash() external {
        (BindOrchestratorConfigHarness script,) = handoverRecordedApproved("beacon-codehash");
        address beacon = LibTestOrchestratorConfigBind.liveBeacon();
        assertTrue(beacon != LibProdDeployCurrent.ST0X_ORCHESTRATOR_BEACON, "not the candidate beacon");
        script.callPreflight();
        vm.etch(beacon, hex"00");
        vm.expectRevert(
            abi.encodeWithSelector(
                OrchestratorBeaconCodehashMismatch.selector,
                beacon,
                LibTestOrchestratorConfigBind.liveBeaconCodehash(),
                keccak256(hex"00")
            )
        );
        script.callPreflight();
    }

    function testBindLandsFromASafeTheRootApprovesForEachNameAlone() external {
        (BindOrchestratorConfigHarness script, address safe) = handoverRecordedWithoutUnscopedApproval("scoped");
        LibTestConfigRegistryDelegates.approve(vm, LibStoxConfig.ORCHESTRATOR_BEACON_NAME, safe);
        LibTestConfigRegistryDelegates.approve(vm, LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, safe);
        script.callPreflight();
        LibSafeFork.executeBundle(vm, Safe(payable(safe)), script.callAuthorBundle());
        script.callAssertPostState();
    }

    function testPreflightRefusesASafeTheRootDoesNotApprove() external {
        (BindOrchestratorConfigHarness script, address safe) = handoverRecordedWithoutUnscopedApproval("unapproved");
        vm.expectRevert(
            abi.encodeWithSelector(
                SafeNotOrchestratorConfigDelegate.selector, LibStoxConfig.ORCHESTRATOR_BEACON_NAME, safe
            )
        );
        script.callPreflight();
    }

    function assertPreflightRefusesASafeApprovedOnlyFor(bytes32 approved, bytes32 unapproved) internal {
        (BindOrchestratorConfigHarness script, address safe) = handoverRecordedWithoutUnscopedApproval("unapproved");
        LibTestConfigRegistryDelegates.approve(vm, approved, safe);
        vm.expectRevert(abi.encodeWithSelector(SafeNotOrchestratorConfigDelegate.selector, unapproved, safe));
        script.callPreflight();
    }

    function testPreflightRefusesASafeTheRootDoesNotApproveAsBeaconBinder() external {
        assertPreflightRefusesASafeApprovedOnlyFor(
            LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, LibStoxConfig.ORCHESTRATOR_BEACON_NAME
        );
    }

    function testPreflightRefusesASafeTheRootDoesNotApproveAsInitialAdminBinder() external {
        assertPreflightRefusesASafeApprovedOnlyFor(
            LibStoxConfig.ORCHESTRATOR_BEACON_NAME, LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME
        );
    }

    function testBindBundleOnEveryDeploymentNetwork() external {
        string[] memory networks = LibStoxDeployNetworks.networksBeforeZerog();
        for (uint256 i = 0; i < networks.length; i++) {
            assertBundle(networks[i]);
        }
    }

    function testArtifactIsTheChainsJsonUnderOut() external {
        BindOrchestratorConfigHarness script = new BindOrchestratorConfigHarness("path");
        SupportedNetwork[] memory networks =
            LibRainDeploy.declaredNetworkConfigs(LibStoxDeployNetworks.networksBeforeZerog());
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            assertEq(
                script.callScriptArtifactPath(),
                string.concat("out/20261113-bind-orchestrator-config-", vm.toString(networks[i].chainId), ".json")
            );
        }
    }
}
