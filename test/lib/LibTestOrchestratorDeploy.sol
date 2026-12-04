// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibRainDeploy} from "rain-deploy-0.1.47/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.47/src/lib/LibRegistryAuthority.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.24/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    RUNTIME_CODE as CLONE_FACTORY_RUNTIME_CODE
} from "rain-factory-deploy-0.2.15/src/generated/0_2_5/CloneFactory.sol";

import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {LibProdOrchestratorParams} from "../../src/lib/LibProdOrchestratorParams.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "./LibTestDeploy.sol";
import {LibLocalProdState} from "./LibLocalProdState.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibBeaconInvariants} from "../../src/lib/LibBeaconInvariants.sol";
import {LibStoxBeaconPerNetwork} from "../../src/lib/LibStoxBeaconPerNetwork.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";

/// @title LibTestOrchestratorDeploy
/// @notice The orchestrator as production deploys it: the candidate
/// `ST0xOrchestrator` and `ST0xOrchestratorBeacon` Zoltu-deployed, the root
/// authority binding `LibStoxConfig.ORCHESTRATOR_BEACON_NAME` to the beacon,
/// and the instance the pinned clone factory deploys as the registry beacon
/// proxy of `LibProdOrchestratorParams.orchestratorParams()`. The beacon
/// initial owner and the orchestrator initial admin MUST be bound first: the
/// beacon's owner is resolved at construction and the instance's admin at
/// `initialize`.
library LibTestOrchestratorDeploy {
    /// As Base: the live orchestrator beacon (built locally unless a fork already has it), upgraded by its owner to
    /// the Zoltu-deployed candidate orchestrator so the instance runs this repo's source.
    function deployBeacon(Vm vm) internal returns (address) {
        uint256 chainId = LibSafeInvariants.BASE_CHAIN_ID;
        vm.chainId(chainId);
        address beacon = LibStoxBeaconPerNetwork.liveBeacon(chainId, LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX);
        if (beacon.code.length == 0) {
            LibLocalProdState.timelock(vm, chainId);
            LibLocalProdState.beacons(vm, chainId);
        }
        address implementation = LibProdDeployV4.ST0X_ORCHESTRATOR_CANDIDATE;
        if (implementation.code.length == 0) {
            require(
                LibRainDeploy.deployZoltu(LibProdDeployV4.ST0X_ORCHESTRATOR_CREATION_CODE_CANDIDATE) == implementation,
                "ST0xOrchestrator address mismatch"
            );
        }
        vm.prank(UpgradeableBeacon(beacon).owner());
        UpgradeableBeacon(beacon).upgradeTo(implementation);
        return beacon;
    }

    /// The root authority binds the beacon name to the deployed beacon, then
    /// `deployer` runs the production deploy step of the orchestrator params.
    function deployInstance(Vm vm, address deployer) internal returns (address) {
        RegistryBeaconProxyParams memory params = LibProdOrchestratorParams.orchestratorParams();
        vm.etch(params.factory, CLONE_FACTORY_RUNTIME_CODE);
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.ORCHESTRATOR_BEACON_NAME,
            "address",
            abi.encode(LibStoxBeaconPerNetwork.liveBeacon(block.chainid, LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX))
        );
        return LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStep(vm, "base", deployer, abi.encode(params));
    }

    /// The beacon, then the instance.
    function deployAll(Vm vm, address deployer) internal returns (address) {
        LibRainDeploy.etchZoltuFactory(vm);
        deployBeacon(vm);
        return deployInstance(vm, deployer);
    }
}
