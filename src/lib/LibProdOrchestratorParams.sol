// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {RegistryBeaconProxyParams} from "rain-factory-0.2.24/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS
} from "rain-factory-deploy-0.2.15/src/generated/0_2_5/CloneFactory.sol";
import {DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS} from "rain-deploy-0.1.47/src/generated/0_1_29/ConfigRegistry.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.47/src/lib/LibRegistryAuthority.sol";
import {LibProdDeployV4 as V4} from "../generated/LibProdDeployV4.sol";
import {LibStoxConfig} from "./LibStoxConfig.sol";
import {LibST0xOrchestratorProxy} from "../generated/LibST0xOrchestratorProxy.sol";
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
            beaconPerNetwork: LibStoxBeaconPerNetwork.live(
                LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX,
                LibST0xOrchestratorProxy.RUNTIME_CODE_BASE,
                LibST0xOrchestratorProxy.RUNTIME_CODE_0_1_1,
                V4.ST0X_ORCHESTRATOR_RUNTIME_CODE_0_1_30
            ),
            data: "",
            salt: keccak256(bytes(ORCHESTRATOR))
        });
    }
}
