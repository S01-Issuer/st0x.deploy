// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
<<<<<<< HEAD
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {LibRainDeploy} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.33/src/lib/LibRainDeployRegistryBeaconProxy.sol";
=======
import {LibRainDeploy} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.33/src/lib/LibRainDeployRegistryBeaconProxy.sol";
>>>>>>> origin/main
import {
    RUNTIME_CODE as CLONE_FACTORY_RUNTIME_CODE
} from "rain-factory-deploy-0.2.22/src/generated/0_2_5/CloneFactory.sol";

import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {LibBeaconInvariants} from "../../src/lib/LibBeaconInvariants.sol";
import {LibProdOrchestratorParams} from "../../src/lib/LibProdOrchestratorParams.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibLocalProdState} from "./LibLocalProdState.sol";
import {LibTestDeploy} from "./LibTestDeploy.sol";
<<<<<<< HEAD
import {LibTestRegistryBeaconProxy} from "./LibTestRegistryBeaconProxy.sol";
=======
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
>>>>>>> origin/main

/// @title LibTestOrchestratorDeploy
/// @notice The orchestrator as production deploys it: the active chain's live
/// orchestrator beacon, upgraded by its owner to the candidate
/// `ST0xOrchestrator`, the root authority binding
/// `LibStoxConfig.ORCHESTRATOR_BEACON_NAME` to a beacon, and the instance the
/// pinned clone factory deploys over it as the registry beacon proxy of
/// `LibProdOrchestratorParams.orchestratorParams()`. The orchestrator initial
/// admin MUST be bound first: the instance resolves it at `initialize`.
library LibTestOrchestratorDeploy {
    /// Zoltu-deploys the candidate orchestrator, refusing it off its pinned
    /// address, builds the active chain's live beacons unless the chain has
    /// them, and has the live orchestrator beacon's owner point it at the
    /// candidate.
    /// @return The live orchestrator beacon.
    function deployBeacon(Vm vm) internal returns (address) {
        address implementation = LibRainDeploy.deployZoltu(LibProdDeployV4.ST0X_ORCHESTRATOR_CREATION_CODE_CANDIDATE);
        require(implementation == LibProdDeployV4.ST0X_ORCHESTRATOR_CANDIDATE, "ST0xOrchestrator address mismatch");
        address beacon =
            LibBeaconInvariants.prodBeaconsForChainId(block.chainid)[LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX];
        if (beacon.code.length == 0) {
            LibLocalProdState.beacons(vm, block.chainid);
        }
        vm.prank(UpgradeableBeacon(beacon).owner());
        UpgradeableBeacon(beacon).upgradeTo(implementation);
        return beacon;
    }

<<<<<<< HEAD
    /// The root authority binds the beacon name to `beacon`, then `deployer`
    /// runs the production deploy step of the orchestrator params over it on
    /// the active chain.
    function deployInstance(Vm vm, address beacon, address deployer) internal returns (address) {
=======
    /// The root authority binds the beacon name to the deployed beacon, then
    /// `deployer` runs the production deploy step of the orchestrator params.
    function deployInstance(Vm vm, address deployer) internal returns (address) {
        // The deploy step reads the current chain's entry; every entry holds the one new beacon.
        vm.chainId(LibSafeInvariants.BASE_CHAIN_ID);
>>>>>>> origin/main
        RegistryBeaconProxyParams memory params = LibProdOrchestratorParams.orchestratorParams();
        params.beaconPerNetwork = LibTestRegistryBeaconProxy.onActiveChain(beacon);
        vm.etch(params.factory, CLONE_FACTORY_RUNTIME_CODE);
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.ORCHESTRATOR_BEACON_NAME,
            "address",
<<<<<<< HEAD
            abi.encode(beacon)
=======
            abi.encode(params.beaconPerNetwork[0].beacon)
>>>>>>> origin/main
        );
        return LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStep(vm, "base", deployer, abi.encode(params));
    }

    /// The beacon, then the instance over it.
    function deployAll(Vm vm, address deployer) internal returns (address) {
        LibRainDeploy.etchZoltuFactory(vm);
        return deployInstance(vm, deployBeacon(vm), deployer);
    }
}
