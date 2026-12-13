// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.59/src/lib/LibRegistryAuthority.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.36/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    RUNTIME_CODE as CLONE_FACTORY_RUNTIME_CODE
} from "rain-factory-deploy-0.2.25/src/generated/0_2_5/CloneFactory.sol";

import {LibBeaconInvariants} from "../../src/lib/LibBeaconInvariants.sol";
import {LibProdOrchestratorParams} from "../../src/lib/LibProdOrchestratorParams.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "./LibTestDeploy.sol";
import {LibLocalProdState} from "./LibLocalProdState.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";

/// @title LibTestOrchestratorDeploy
/// @notice The orchestrator as production deploys it: Base's live orchestrator
/// beacon serving the `LibLiveBeaconUpgrade` orchestrator, the root authority
/// binding `LibStoxConfig.ORCHESTRATOR_BEACON_NAME` to it, and the instance
/// the pinned clone factory deploys as the registry beacon proxy of
/// `LibProdOrchestratorParams.orchestratorParams()`. The orchestrator initial
/// admin MUST be bound first: the instance's admin is resolved at
/// `initialize`.
library LibTestOrchestratorDeploy {
    /// Base's live beacons built locally and upgraded.
    /// @return Base's live orchestrator beacon.
    function deployBeacon(Vm vm) internal returns (address) {
        LibLocalProdState.upgradedBeacons(vm, LibSafeInvariants.BASE_CHAIN_ID);
        return liveBeacon();
    }

    /// Base's live orchestrator beacon.
    function liveBeacon() internal pure returns (address) {
        return LibBeaconInvariants.prodDerivedBeaconsForChainId(
            LibSafeInvariants.BASE_CHAIN_ID
        )[LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX];
    }

    /// The root authority binds the beacon name to the deployed beacon, then
    /// `deployer` runs the production deploy step of the orchestrator params.
    function deployInstance(Vm vm, address deployer) internal returns (address) {
        vm.chainId(LibSafeInvariants.BASE_CHAIN_ID);
        RegistryBeaconProxyParams memory params = LibProdOrchestratorParams.orchestratorParams();
        vm.etch(params.factory, CLONE_FACTORY_RUNTIME_CODE);
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.ORCHESTRATOR_BEACON_NAME,
            "address",
            abi.encode(params.beaconPerNetwork[0].beacon)
        );
        return LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStep(vm, "base", deployer, abi.encode(params));
    }

    /// The beacon, then the instance.
    function deployAll(Vm vm, address deployer) internal returns (address) {
        deployBeacon(vm);
        return deployInstance(vm, deployer);
    }
}
