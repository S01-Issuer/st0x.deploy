// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {DeployDependency} from "rain-deploy-0.1.47/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.47/src/lib/LibRegistryAuthority.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.25/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    RUNTIME_CODE as CLONE_FACTORY_V8_RUNTIME_CODE
} from "rain-factory-deploy-0.2.16/src/generated/0_2_5/CloneFactory.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "rain-deploy-0.1.47/src/generated/0_1_29/ConfigRegistry.sol";
import {LibProdDeployV4 as V4} from "../generated/LibProdDeployV4.sol";
import {LibStoxTokenProxy} from "../generated/LibStoxTokenProxy.sol";
import {LibStoxWrapperProxy} from "../generated/LibStoxWrapperProxy.sol";
import {LibStoxBeaconPerNetwork} from "./LibStoxBeaconPerNetwork.sol";
import {LibBeaconInvariants} from "./LibBeaconInvariants.sol";
import {LibStoxConfig} from "./LibStoxConfig.sol";
import {StoxTokenConfigV1, STOX_TOKEN_CONFIG_V1_TAG} from "../interface/IStoxTokenConfigV1.sol";
import {Region, TokenConfig} from "./LibProdTokenConfig.sol";

library LibProdTokenParams {
    function tokenParams(TokenConfig[] memory configs) internal pure returns (RegistryBeaconProxyParams[] memory) {
        RegistryBeaconProxyParams[] memory params = new RegistryBeaconProxyParams[](configs.length);
        RegistryBeaconOnNetwork[] memory beaconPerNetwork = tokenBeaconPerNetwork();
        for (uint256 i = 0; i < configs.length; i++) {
            params[i] = tokenParam(configs[i], beaconPerNetwork);
        }
        return params;
    }

    function tokenBeaconPerNetwork() internal pure returns (RegistryBeaconOnNetwork[] memory) {
        return LibStoxBeaconPerNetwork.live(
            LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX,
            LibStoxTokenProxy.RUNTIME_CODE_BASE,
            LibStoxTokenProxy.RUNTIME_CODE_0_1_1
        );
    }

    function tokenParam(TokenConfig memory config) internal pure returns (RegistryBeaconProxyParams memory) {
        return tokenParam(config, tokenBeaconPerNetwork());
    }

    function tokenParam(TokenConfig memory config, RegistryBeaconOnNetwork[] memory beaconPerNetwork)
        internal
        pure
        returns (RegistryBeaconProxyParams memory)
    {
        return RegistryBeaconProxyParams({
            factory: CLONE_FACTORY_V8_ADDRESS,
            registry: CONFIG_REGISTRY_ADDRESS,
            authority: LibRegistryAuthority.ROOT_AUTHORITY,
            beaconName: LibStoxConfig.VAULT_BEACON_NAME,
            beaconPerNetwork: beaconPerNetwork,
            data: tokenData(config),
            // The clone factory's effective salt already hashes `data`.
            salt: bytes32(0)
        });
    }

    /// @notice The address the token suite deploys `config`'s receipt vault
    /// to. It commits to the `StoxTokenConfigV1` init data, so a vault at it
    /// was initialized from the row's listing facts.
    function tokenAddress(TokenConfig memory config) internal pure returns (address) {
        return LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(tokenParam(config));
    }

    function tokenData(TokenConfig memory config) internal pure returns (bytes memory) {
        return abi.encode(
            STOX_TOKEN_CONFIG_V1_TAG,
            StoxTokenConfigV1({
                assetId: config.assetId,
                listingTicker: config.listingTicker,
                listingName: config.listingName,
                region: config.region,
                authority: LibRegistryAuthority.ROOT_AUTHORITY,
                rbacName: config.region == Region.US ? LibStoxConfig.RBAC_US_NAME : LibStoxConfig.RBAC_EU_NAME,
                receiptBeaconName: LibStoxConfig.RECEIPT_BEACON_NAME,
                metadata: ""
            })
        );
    }

    /// @notice The live receipt-vault beacon on `chainId`.
    function vaultBeacon(uint256 chainId) internal pure returns (address) {
        return LibStoxBeaconPerNetwork.liveBeacon(chainId, LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX);
    }

    function tokenDependencies(RegistryBeaconOnNetwork[] memory beaconPerNetwork)
        internal
        pure
        returns (DeployDependency[] memory)
    {
        DeployDependency[] memory dependencies = new DeployDependency[](2);
        dependencies[0] =
            DeployDependency({deployedAddress: CLONE_FACTORY_V8_ADDRESS, runtimeCode: CLONE_FACTORY_V8_RUNTIME_CODE});
        dependencies[1] =
            DeployDependency({deployedAddress: CONFIG_REGISTRY_ADDRESS, runtimeCode: CONFIG_REGISTRY_RUNTIME_CODE});
        return LibStoxBeaconPerNetwork.withImplementations(
            dependencies, beaconPerNetwork, V4.STOX_RECEIPT_VAULT_RUNTIME_CODE_0_1_30
        );
    }

    function wrapperParams(TokenConfig[] memory configs) internal pure returns (RegistryBeaconProxyParams[] memory) {
        RegistryBeaconProxyParams[] memory params = tokenParams(configs);
        RegistryBeaconOnNetwork[] memory beaconPerNetwork = LibStoxBeaconPerNetwork.live(
            LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX,
            LibStoxWrapperProxy.RUNTIME_CODE_BASE,
            LibStoxWrapperProxy.RUNTIME_CODE_0_1_1
        );
        for (uint256 i = 0; i < params.length; i++) {
            address token = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params[i]);
            params[i].beaconName = LibStoxConfig.WRAPPER_BEACON_NAME;
            params[i].beaconPerNetwork = beaconPerNetwork;
            params[i].data = abi.encode(token);
        }
        return params;
    }

    /// @notice The live wrapped-token-vault beacon on `chainId`.
    function wrapperBeacon(uint256 chainId) internal pure returns (address) {
        return LibStoxBeaconPerNetwork.liveBeacon(chainId, LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX);
    }

    function wrapperDependencies(address token, RegistryBeaconOnNetwork[] memory beaconPerNetwork)
        internal
        pure
        returns (DeployDependency[] memory)
    {
        DeployDependency[] memory dependencies = new DeployDependency[](3);
        dependencies[0] =
            DeployDependency({deployedAddress: CLONE_FACTORY_V8_ADDRESS, runtimeCode: CLONE_FACTORY_V8_RUNTIME_CODE});
        dependencies[1] =
            DeployDependency({deployedAddress: CONFIG_REGISTRY_ADDRESS, runtimeCode: CONFIG_REGISTRY_RUNTIME_CODE});
        dependencies[2] = DeployDependency({deployedAddress: token, runtimeCode: LibStoxTokenProxy.RUNTIME_CODE_BASE});
        return LibStoxBeaconPerNetwork.withImplementations(
            dependencies, beaconPerNetwork, V4.STOX_WRAPPED_TOKEN_VAULT_RUNTIME_CODE_0_1_1
        );
    }
}
