// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.56/src/interface/IConfigRegistryV5.sol";
import {LibConfigRegistry} from "rain-deploy-0.1.56/src/lib/LibConfigRegistry.sol";
import {LibConfigRegistryDeploy} from "rain-deploy-0.1.56/src/lib/LibConfigRegistryDeploy.sol";
import {SafeTx} from "rain-deploy-0.1.56/src/lib/LibSafeTx.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
import {LibSafe} from "rain-deploy-0.1.56/src/lib/LibSafe.sol";

import {OrchestratorConfigBindingMismatch} from "../../script/20261113-bind-orchestrator-config.s.sol";
import {
    scheduleRevokeServiceSignerDeclaration
} from "../../script/20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol";
import {
    executeRevokeServiceSignerDeclaration
} from "../../script/20261109-execute-revoke-service-signer-deposit-withdraw.s.sol";
import {qsepSetFleetAuthoriserDeclaration} from "../../script/20261111-qsep-set-fleet-authoriser.s.sol";
import {BindOrchestratorConfigHarness} from "./BindOrchestratorConfigHarness.sol";
import {RevokeServiceSignerDepositWithdrawFixture} from "./RevokeServiceSignerDepositWithdrawFixture.sol";
<<<<<<< HEAD
import {LibProdDeployCurrent} from "../../src/generated/LibProdDeployCurrent.sol";
=======
import {RootNameBoundToOther} from "../../src/lib/LibRootConfigBinding.sol";
>>>>>>> origin/main
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibTestConfigRegistryDelegates} from "../lib/LibTestConfigRegistryDelegates.sol";
import {LibTestOrchestratorConfigBind} from "../lib/LibTestOrchestratorConfigBind.sol";
import {LibTestPreBackfillFork} from "../lib/LibTestPreBackfillFork.sol";
import {IRecordScriptHooks, RootLineRecordScriptTest} from "../lib/RootLineRecordScriptTest.sol";

/// @title BindOrchestratorConfigRootLineTest
/// @notice The bind on HyperEVM at its pinned pre-backfill block, with the
/// root line advanced through the service-signer revoke and the root's
/// unscoped approval of the Safe written on the fork, onto the tQSEP record.
contract BindOrchestratorConfigRootLineTest is RevokeServiceSignerDepositWithdrawFixture, RootLineRecordScriptTest {
    IConfigRegistryV5 internal constant CONFIG_REGISTRY =
        IConfigRegistryV5(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);

    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new BindOrchestratorConfigHarness("root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.BIND_ORCHESTRATOR_CONFIG;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER;
    }

    function landBeforeOnto() internal override {
        LibTestPreBackfillFork.select(vm, LibStoxDeployNetworks.HYPEREVM);
        advanceRootLineToRevokeSchedule();
        writeRecord(scheduleRevokeServiceSignerDeclaration());
        writeRecord(executeRevokeServiceSignerDeclaration());
        advanceRootLineFromRevokeToQsepOnto();
        LibTestOrchestratorConfigBind.approveSafe(vm, safeAddress());
    }

    function landOnto() internal override {
        writeRecord(qsepSetFleetAuthoriserDeclaration());
    }

    function beacon() internal view returns (address) {
        return LibTestOrchestratorConfigBind.liveBeacon();
    }

<<<<<<< HEAD
    function beacon() internal view returns (address) {
        return LibTestOrchestratorConfigBind.liveBeacon();
=======
    function timelock() internal view returns (address) {
        return LibTimelockInvariants.timelockForChainId(block.chainid);
>>>>>>> origin/main
    }

    function bind(bytes32 name, address value) internal {
        bindAs(name, "address", value);
    }

    function bindAs(bytes32 name, string memory valueType, address value) internal {
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        CONFIG_REGISTRY.registerV5(LibRegistryAuthority.ROOT_AUTHORITY, name, valueType, abi.encode(value), "");
    }

    function executeProvenBundle() internal {
        executeBundle();
        sScript.callAssertPostState();
    }

    function testPostStateRefusesAnotherBeacon() external {
        address other = address(0xBEEF);
        executeProvenBundle();
        vm.warp(block.timestamp + 1);
        bind(LibStoxConfig.ORCHESTRATOR_BEACON_NAME, other);
        vm.expectRevert(
            abi.encodeWithSelector(
                OrchestratorConfigBindingMismatch.selector,
                LibStoxConfig.ORCHESTRATOR_BEACON_NAME,
                abi.encode(other),
                block.timestamp
            )
        );
        sScript.callAssertPostState();
    }

    function testPostStateRefusesAnotherInitialAdmin() external {
        address other = address(0xBEEF);
        executeProvenBundle();
        vm.warp(block.timestamp + 1);
        bind(LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, other);
        vm.expectRevert(
            abi.encodeWithSelector(
                OrchestratorConfigBindingMismatch.selector,
                LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME,
                abi.encode(other),
                block.timestamp
            )
        );
        sScript.callAssertPostState();
    }

    function testPostStateRefusesTheBeaconBoundAsAnotherType() external {
        executeProvenBundle();
        vm.warp(block.timestamp + 1);
        bindAs(LibStoxConfig.ORCHESTRATOR_BEACON_NAME, "uint256", beacon());
        vm.expectRevert(
            abi.encodeWithSelector(
                OrchestratorConfigBindingMismatch.selector,
                LibStoxConfig.ORCHESTRATOR_BEACON_NAME,
                abi.encode(beacon()),
                block.timestamp
            )
        );
        sScript.callAssertPostState();
    }

    function testPostStateRefusesTheInitialAdminBoundAsAnotherType() external {
        executeProvenBundle();
        vm.warp(block.timestamp + 1);
        bindAs(LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, "uint256", timelock());
        vm.expectRevert(
            abi.encodeWithSelector(
                OrchestratorConfigBindingMismatch.selector,
                LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME,
                abi.encode(timelock()),
                block.timestamp
            )
        );
        sScript.callAssertPostState();
    }

    /// Both names bound in an earlier block to the values the bundle would bind, so it records alone, and the Safe
    /// needs no approval to bind.
    function testFuzzBothNamesBoundInAnEarlierBlockAreTheRecordAlone(uint32 age) external {
        bind(LibStoxConfig.ORCHESTRATOR_BEACON_NAME, beacon());
        bind(LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, timelock());
        uint256 boundAt = block.timestamp;
        vm.warp(boundAt + age);
        LibTestConfigRegistryDelegates.revokeUnscoped(vm, safeAddress());
        sScript.callPreflight();
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 1, "record alone");
        executeProvenBundle();
        (, uint256 beaconBoundAt,) =
            CONFIG_REGISTRY.getV5(LibRegistryAuthority.ROOT_AUTHORITY, LibStoxConfig.ORCHESTRATOR_BEACON_NAME);
        (, uint256 adminBoundAt,) =
            CONFIG_REGISTRY.getV5(LibRegistryAuthority.ROOT_AUTHORITY, LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME);
        assertEq(beaconBoundAt, boundAt, "beacon binding untouched");
        assertEq(adminBoundAt, boundAt, "initial admin binding untouched");
    }

    function testFuzzPreflightRefusesEitherNameBoundToAnother(bool beaconName, address other) external {
        bytes32 name =
            beaconName ? LibStoxConfig.ORCHESTRATOR_BEACON_NAME : LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME;
        vm.assume(other != (beaconName ? beacon() : timelock()));
        bind(name, other);
        bytes memory refusal =
            abi.encodeWithSelector(RootNameBoundToOther.selector, name, abi.encode(other), block.timestamp);
        vm.expectRevert(refusal);
        sScript.callPreflight();
        vm.expectRevert(refusal);
        sScript.callAuthorBundle();
    }

    function testPreflightRefusesAnUnpinnedRegistry() external {
        vm.etch(address(CONFIG_REGISTRY), hex"00");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibConfigRegistry.UnexpectedConfigRegistryCodeHash.selector,
                LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_CODEHASH,
                keccak256(hex"00")
            )
        );
        sScript.callPreflight();
    }

    function testPostStateRefusesADriftedSafe() external {
        executeProvenBundle();
        vm.mockCall(safeAddress(), abi.encodeCall(OwnerManager.getThreshold, ()), abi.encode(uint256(4)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeThresholdMismatch.selector,
                safeAddress(),
                LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD,
                4
            )
        );
        sScript.callAssertPostState();
    }

    function testPreflightRefusesASafeOffPolicy() external {
        vm.mockCall(safeAddress(), abi.encodeCall(OwnerManager.getThreshold, ()), abi.encode(uint256(1)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeThresholdMismatch.selector,
                safeAddress(),
                LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD,
                1
            )
        );
        sScript.callPreflight();
    }

    function testArtifactNamesTheBundleForItsSigners() external {
        BindOrchestratorConfigHarness script = BindOrchestratorConfigHarness(address(sScript));
        script.run();
        assertEq(
            vm.parseJsonString(vm.readFile(script.callArtifactPath()), ".meta.name"),
            "ST0x: bind the orchestrator config"
        );
    }

    function testBundleIsTheBindsThenItsRootLineRecord() external view {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 3, "bundle length");
        assertEq(txs[0].to, address(CONFIG_REGISTRY), "beacon bind target");
        assertEq(
            txs[0].data,
            abi.encodeCall(
                IConfigRegistryV5.registerV5,
                (
                    LibRegistryAuthority.ROOT_AUTHORITY,
                    LibStoxConfig.ORCHESTRATOR_BEACON_NAME,
                    "address",
                    abi.encode(beacon()),
                    ""
                )
            ),
            "beacon bind calldata"
        );
        assertEq(txs[1].to, address(CONFIG_REGISTRY), "initial admin bind target");
        assertEq(
            txs[1].data,
            abi.encodeCall(
                IConfigRegistryV5.registerV5,
                (
                    LibRegistryAuthority.ROOT_AUTHORITY,
                    LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME,
                    "address",
                    abi.encode(timelock()),
                    ""
                )
            ),
            "initial admin bind calldata"
        );
    }
}
