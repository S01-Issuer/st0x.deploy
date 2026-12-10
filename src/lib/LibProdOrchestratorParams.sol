// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {DeployDependency, NetworkDependency} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";
import {RegistryBeaconProxyParams} from "rain-factory-0.2.34/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    RUNTIME_CODE as CLONE_FACTORY_V8_RUNTIME_CODE
} from "rain-factory-deploy-0.2.23/src/generated/0_2_5/CloneFactory.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "rain-deploy-0.1.57/src/generated/0_1_29/ConfigRegistry.sol";
import {LibProdDeployV4 as V4} from "../generated/LibProdDeployV4.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.57/src/lib/LibRegistryAuthority.sol";
import {LibStoxConfig} from "./LibStoxConfig.sol";
import {LibStoxBeaconPerNetwork} from "./LibStoxBeaconPerNetwork.sol";
import {LibBeaconInvariants} from "./LibBeaconInvariants.sol";

library LibProdOrchestratorParams {
    string constant ORCHESTRATOR = "stox-orchestrator";

    function orchestratorParams() internal pure returns (RegistryBeaconProxyParams memory) {
        return RegistryBeaconProxyParams({
            factory: CLONE_FACTORY_V8_ADDRESS,
            registry: CONFIG_REGISTRY_ADDRESS,
            authority: LibRegistryAuthority.ROOT_AUTHORITY,
            beaconName: LibStoxConfig.ORCHESTRATOR_BEACON_NAME,
            beaconPerNetwork: LibStoxBeaconPerNetwork.live(LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX),
            data: "",
            salt: keccak256(bytes(ORCHESTRATOR))
        });
    }

    /// @notice The V8 factory and the registry on every network, and each chain's live orchestrator implementation.
    function orchestratorDependencies() internal pure returns (NetworkDependency[] memory) {
        DeployDependency[] memory invariant = new DeployDependency[](2);
        invariant[0] =
            DeployDependency({deployedAddress: CLONE_FACTORY_V8_ADDRESS, runtimeCode: CLONE_FACTORY_V8_RUNTIME_CODE});
        invariant[1] =
            DeployDependency({deployedAddress: CONFIG_REGISTRY_ADDRESS, runtimeCode: CONFIG_REGISTRY_RUNTIME_CODE});
        return LibStoxBeaconPerNetwork.dependencies(
            invariant, LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX, V4.ST0X_ORCHESTRATOR_RUNTIME_CODE_0_1_30
        );
    }
}
