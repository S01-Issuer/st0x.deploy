// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {DeployDependency, NetworkDependency} from "rain-deploy-0.1.59/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.59/src/lib/LibRegistryAuthority.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.36/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    RUNTIME_CODE as CLONE_FACTORY_V8_RUNTIME_CODE
} from "rain-factory-deploy-0.2.25/src/generated/0_2_5/CloneFactory.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "rain-deploy-0.1.59/src/generated/0_1_29/ConfigRegistry.sol";
import {LibBeaconInvariants} from "./LibBeaconInvariants.sol";
import {LibStoxBeaconPerNetwork} from "./LibStoxBeaconPerNetwork.sol";
import {LibStoxConfig} from "./LibStoxConfig.sol";
import {LibStoxDeployNetworks} from "./LibStoxDeployNetworks.sol";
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
        return LibStoxBeaconPerNetwork.live(LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX);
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

    /// @notice The receipt-vault beacon new tokens deploy behind on this chain.
    function vaultBeacon() internal view returns (address) {
        return LibBeaconInvariants.prodBeaconsForChainId(block.chainid)[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX];
    }

    /// @notice The V8 factory and the registry on every network, and the receipt-vault implementation the live beacons are upgraded to.
    function tokenDependencies() internal pure returns (NetworkDependency[] memory) {
        return
            LibStoxBeaconPerNetwork.dependencies(factoryAndRegistry(), LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX);
    }

    function wrapperParams(TokenConfig[] memory configs) internal pure returns (RegistryBeaconProxyParams[] memory) {
        RegistryBeaconProxyParams[] memory params = tokenParams(configs);
        RegistryBeaconOnNetwork[] memory beaconPerNetwork =
            LibStoxBeaconPerNetwork.live(LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX);
        for (uint256 i = 0; i < params.length; i++) {
            address token = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params[i]);
            params[i].beaconName = LibStoxConfig.WRAPPER_BEACON_NAME;
            params[i].beaconPerNetwork = beaconPerNetwork;
            params[i].data = abi.encode(token);
        }
        return params;
    }

    /// @notice The wrapped-token-vault beacon new wrappers deploy behind on this chain.
    function wrapperBeacon() internal view returns (address) {
        return
            LibBeaconInvariants.prodBeaconsForChainId(
                block.chainid
            )[LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX];
    }

    /// @notice The V8 factory and the registry on every network, the wrapped-token-vault implementation the live
    /// beacons are upgraded to, and on each chain `token` with that chain's token proxy runtime code.
    function wrapperDependencies(address token) internal pure returns (NetworkDependency[] memory) {
        address[] memory tokens = new address[](1);
        tokens[0] = token;
        return wrapperDependencies(tokens)[0];
    }

    /// @notice `wrapperDependencies` of each of `tokens`, sharing one copy of every runtime code between them.
    function wrapperDependencies(address[] memory tokens) internal pure returns (NetworkDependency[][] memory) {
        NetworkDependency[] memory shared = LibStoxBeaconPerNetwork.dependencies(
            factoryAndRegistry(), LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX
        );
        RegistryBeaconOnNetwork[] memory tokenBeacons = tokenBeaconPerNetwork();
        string[] memory names = LibStoxDeployNetworks.deploymentNetworks();
        NetworkDependency[][] memory perToken = new NetworkDependency[][](tokens.length);
        for (uint256 t = 0; t < tokens.length; t++) {
            NetworkDependency[] memory out = new NetworkDependency[](shared.length + names.length);
            for (uint256 i = 0; i < shared.length; i++) {
                out[i] = shared[i];
            }
            for (uint256 i = 0; i < names.length; i++) {
                out[shared.length + i] = LibStoxBeaconPerNetwork.onNetwork(
                    names[i],
                    DeployDependency({deployedAddress: tokens[t], runtimeCode: tokenBeacons[i].proxyRuntimeCode})
                );
            }
            perToken[t] = out;
        }
        return perToken;
    }

    /// @notice The V8 factory and the registry.
    function factoryAndRegistry() internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory dependencies = new DeployDependency[](2);
        dependencies[0] =
            DeployDependency({deployedAddress: CLONE_FACTORY_V8_ADDRESS, runtimeCode: CLONE_FACTORY_V8_RUNTIME_CODE});
        dependencies[1] =
            DeployDependency({deployedAddress: CONFIG_REGISTRY_ADDRESS, runtimeCode: CONFIG_REGISTRY_RUNTIME_CODE});
        return dependencies;
    }
}
