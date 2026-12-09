// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {DeployDependency, NetworkDependency} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.57/src/lib/LibRegistryAuthority.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.34/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    RUNTIME_CODE as CLONE_FACTORY_V8_RUNTIME_CODE
} from "rain-factory-deploy-0.2.22/src/generated/0_2_5/CloneFactory.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "rain-deploy-0.1.57/src/generated/0_1_29/ConfigRegistry.sol";
import {LibProdDeployV4 as V4} from "../generated/LibProdDeployV4.sol";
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
        return LibBeaconInvariants.prodBeaconsForChainId(block.chainid)[
            LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX
        ];
    }

    /// @notice The V8 factory and the registry on every network, and each chain's live receipt-vault implementation.
    function tokenDependencies() internal pure returns (NetworkDependency[] memory) {
        DeployDependency[] memory invariant = new DeployDependency[](2);
        invariant[0] =
            DeployDependency({deployedAddress: CLONE_FACTORY_V8_ADDRESS, runtimeCode: CLONE_FACTORY_V8_RUNTIME_CODE});
        invariant[1] =
            DeployDependency({deployedAddress: CONFIG_REGISTRY_ADDRESS, runtimeCode: CONFIG_REGISTRY_RUNTIME_CODE});
        return LibStoxBeaconPerNetwork.dependencies(
            invariant, LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX, V4.STOX_RECEIPT_VAULT_RUNTIME_CODE_0_1_30
        );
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
        return LibBeaconInvariants.prodBeaconsForChainId(block.chainid)[
            LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX
        ];
    }

    /// @notice The V8 factory and the registry on every network, and on each chain `token` with that chain's
    /// token proxy runtime code and its live wrapped-token-vault implementation.
    function wrapperDependencies(address token) internal pure returns (NetworkDependency[] memory) {
        DeployDependency[] memory invariant = new DeployDependency[](2);
        invariant[0] =
            DeployDependency({deployedAddress: CLONE_FACTORY_V8_ADDRESS, runtimeCode: CLONE_FACTORY_V8_RUNTIME_CODE});
        invariant[1] =
            DeployDependency({deployedAddress: CONFIG_REGISTRY_ADDRESS, runtimeCode: CONFIG_REGISTRY_RUNTIME_CODE});
        NetworkDependency[] memory base = LibStoxBeaconPerNetwork.dependencies(
            invariant,
            LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX,
            V4.STOX_WRAPPED_TOKEN_VAULT_RUNTIME_CODE_0_1_1
        );
        RegistryBeaconOnNetwork[] memory tokenBeacons = tokenBeaconPerNetwork();
        string[] memory names = LibStoxBeaconPerNetwork.networks();
        NetworkDependency[] memory out = new NetworkDependency[](base.length + names.length);
        for (uint256 i = 0; i < base.length; i++) {
            out[i] = base[i];
        }
        for (uint256 i = 0; i < names.length; i++) {
            out[base.length + i] = NetworkDependency({
                network: names[i],
                dependency: DeployDependency({deployedAddress: token, runtimeCode: tokenBeacons[i].proxyRuntimeCode})
            });
        }
        return out;
    }
}
