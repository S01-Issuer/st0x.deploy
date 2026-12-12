// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibRainDeploy} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.57/src/lib/LibRegistryAuthority.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.34/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    RUNTIME_CODE as CLONE_FACTORY_RUNTIME_CODE
} from "rain-factory-deploy-0.2.23/src/generated/0_2_5/CloneFactory.sol";

import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {LibProdOrchestratorParams} from "../../src/lib/LibProdOrchestratorParams.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "./LibTestDeploy.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibBeaconInvariants} from "../../src/lib/LibBeaconInvariants.sol";
import {LibLocalProdState} from "./LibLocalProdState.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";

/// @title LibTestOrchestratorDeploy
/// @notice The orchestrator as production deploys it: the root authority
/// binding `LibStoxConfig.ORCHESTRATOR_BEACON_NAME` to Base's live
/// orchestrator beacon, and the instance the pinned clone factory deploys as
/// the registry beacon proxy of `LibProdOrchestratorParams.orchestratorParams()`.
/// The orchestrator initial admin MUST be bound first: the instance's admin is
/// resolved at `initialize`.
library LibTestOrchestratorDeploy {
    /// The active chain's live orchestrator beacon, built locally as
    /// `LibLocalProdState.beacons` builds it.
    function deployBeacon(Vm vm) internal returns (address) {
        LibLocalProdState.beacons(vm, block.chainid);
        return liveBeacon();
    }

    function liveBeacon() internal view returns (address) {
        return LibBeaconInvariants.prodBeaconsForChainId(block.chainid)[LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX];
    }

    /// The live beacon upgraded by its owner to the candidate orchestrator,
    /// Zoltu-deployed and refused off its pinned address.
    function upgradeBeaconToCandidate(Vm vm) internal returns (address) {
        address implementation = LibProdDeployV4.ST0X_ORCHESTRATOR_CANDIDATE;
        if (implementation.code.length == 0) {
            require(
                LibRainDeploy.deployZoltu(LibProdDeployV4.ST0X_ORCHESTRATOR_CREATION_CODE_CANDIDATE) == implementation,
                "ST0xOrchestrator address mismatch"
            );
        }
        UpgradeableBeacon beacon = UpgradeableBeacon(liveBeacon());
        vm.prank(beacon.owner());
        beacon.upgradeTo(implementation);
        return address(beacon);
    }

    /// The root authority binds the beacon name to Base's live beacon, then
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
            abi.encode(liveBeacon())
        );
        return LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStep(vm, "base", deployer, abi.encode(params));
    }

    /// Base's live beacon serving the candidate orchestrator, then the instance.
    function deployAll(Vm vm, address deployer) internal returns (address) {
        vm.chainId(LibSafeInvariants.BASE_CHAIN_ID);
        deployBeacon(vm);
        upgradeBeaconToCandidate(vm);
        return deployInstance(vm, deployer);
    }
}
