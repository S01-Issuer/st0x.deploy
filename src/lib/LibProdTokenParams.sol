// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

<<<<<<< HEAD
import {DeployDependency} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconProxyParams,
    RegistryBeaconOnNetwork
} from "rain-factory-0.2.33/src/lib/LibRainDeployRegistryBeaconProxy.sol";
=======
import {DeployDependency} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.33/src/lib/LibRainDeployRegistryBeaconProxy.sol";
>>>>>>> origin/main
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    RUNTIME_CODE as CLONE_FACTORY_V8_RUNTIME_CODE
} from "rain-factory-deploy-0.2.22/src/generated/0_2_5/CloneFactory.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
<<<<<<< HEAD
} from "rain-deploy-0.1.56/src/generated/0_1_29/ConfigRegistry.sol";
=======
} from "rain-deploy-0.1.56/src/generated/0_1_29/ConfigRegistry.sol";
import {LibProdDeployV4 as V4} from "../generated/LibProdDeployV4.sol";
>>>>>>> origin/main
import {LibStoxTokenProxy} from "../generated/LibStoxTokenProxy.sol";
import {LibStoxWrapperProxy} from "../generated/LibStoxWrapperProxy.sol";
import {LibStoxBeaconPerNetwork} from "./LibStoxBeaconPerNetwork.sol";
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
        return LibStoxBeaconPerNetwork.everywhere(
            vaultBeacon(),
            V4.STOX_RECEIPT_VAULT_BEACON_CODEHASH_0_1_32,
            V4.STOX_RECEIPT_VAULT_0_1_32,
            LibStoxTokenProxy.RUNTIME_CODE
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
<<<<<<< HEAD
            beaconPerNetwork: new RegistryBeaconOnNetwork[](0),
=======
            beaconPerNetwork: beaconPerNetwork,
>>>>>>> origin/main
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

<<<<<<< HEAD
    function tokenDependencies() internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory dependencies = new DeployDependency[](2);
=======
    /// @notice The receipt-vault beacon new tokens deploy behind.
    function vaultBeacon() internal pure returns (address) {
        return V4.STOX_RECEIPT_VAULT_BEACON_0_1_32;
    }

    /// @notice The V8 factory, the registry, the vault beacon and its implementation, and what `initialize` reaches:
    /// the corporate actions facet, the receipt beacon and its implementation.
    function tokenDependencies() internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory dependencies = new DeployDependency[](9);
>>>>>>> origin/main
        dependencies[0] =
            DeployDependency({deployedAddress: CLONE_FACTORY_V8_ADDRESS, runtimeCode: CLONE_FACTORY_V8_RUNTIME_CODE});
        dependencies[1] =
            DeployDependency({deployedAddress: CONFIG_REGISTRY_ADDRESS, runtimeCode: CONFIG_REGISTRY_RUNTIME_CODE});
<<<<<<< HEAD
=======
        dependencies[2] = DeployDependency({
            deployedAddress: vaultBeacon(), runtimeCode: V4.STOX_RECEIPT_VAULT_BEACON_RUNTIME_CODE_0_1_32
        });
        dependencies[3] = DeployDependency({
            deployedAddress: V4.STOX_RECEIPT_VAULT_0_1_32, runtimeCode: V4.STOX_RECEIPT_VAULT_RUNTIME_CODE_0_1_32
        });
        dependencies[4] = DeployDependency({
            deployedAddress: V4.STOX_CORPORATE_ACTIONS_FACET_0_1_32,
            runtimeCode: V4.STOX_CORPORATE_ACTIONS_FACET_RUNTIME_CODE_0_1_32
        });
        dependencies[5] = DeployDependency({
            deployedAddress: V4.STOX_RECEIPT_BEACON_0_1_32, runtimeCode: V4.STOX_RECEIPT_BEACON_RUNTIME_CODE_0_1_32
        });
        dependencies[6] = DeployDependency({
            deployedAddress: V4.STOX_RECEIPT_0_1_32, runtimeCode: V4.STOX_RECEIPT_RUNTIME_CODE_0_1_32
        });
        dependencies[7] = DeployDependency({
            deployedAddress: V4.STOX_UNDERLYING_SNAPSHOT_ROOT_0_1_33,
            runtimeCode: V4.STOX_UNDERLYING_SNAPSHOT_ROOT_RUNTIME_CODE_0_1_33
        });
        dependencies[8] = DeployDependency({
            deployedAddress: V4.STOX_UNDERLYING_SNAPSHOT_SHARD_0_0_1_33,
            runtimeCode: V4.STOX_UNDERLYING_SNAPSHOT_SHARD_0_RUNTIME_CODE_0_1_33
        });
>>>>>>> origin/main
        return dependencies;
    }

    function wrapperParams(TokenConfig[] memory configs) internal pure returns (RegistryBeaconProxyParams[] memory) {
        RegistryBeaconProxyParams[] memory params = tokenParams(configs);
        RegistryBeaconOnNetwork[] memory beaconPerNetwork = LibStoxBeaconPerNetwork.everywhere(
            wrapperBeacon(),
            V4.STOX_WRAPPED_TOKEN_VAULT_BEACON_CODEHASH_0_1_32,
            V4.STOX_WRAPPED_TOKEN_VAULT_0_1_32,
            LibStoxWrapperProxy.RUNTIME_CODE
        );
        for (uint256 i = 0; i < params.length; i++) {
            address token = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params[i]);
            params[i].beaconName = LibStoxConfig.WRAPPER_BEACON_NAME;
<<<<<<< HEAD
=======
            params[i].beaconPerNetwork = beaconPerNetwork;
>>>>>>> origin/main
            params[i].data = abi.encode(token);
        }
        return params;
    }

<<<<<<< HEAD
    function wrapperDependencies(address token) internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory dependencies = new DeployDependency[](3);
=======
    /// @notice The wrapped-token-vault beacon new wrappers deploy behind.
    function wrapperBeacon() internal pure returns (address) {
        return V4.STOX_WRAPPED_TOKEN_VAULT_BEACON_0_1_32;
    }

    /// @notice The V8 factory, the registry, `token`, the wrapper beacon and the implementation it serves.
    function wrapperDependencies(address token) internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory dependencies = new DeployDependency[](7);
>>>>>>> origin/main
        dependencies[0] =
            DeployDependency({deployedAddress: CLONE_FACTORY_V8_ADDRESS, runtimeCode: CLONE_FACTORY_V8_RUNTIME_CODE});
        dependencies[1] =
            DeployDependency({deployedAddress: CONFIG_REGISTRY_ADDRESS, runtimeCode: CONFIG_REGISTRY_RUNTIME_CODE});
        dependencies[2] = DeployDependency({deployedAddress: token, runtimeCode: LibStoxTokenProxy.RUNTIME_CODE});
<<<<<<< HEAD
=======
        dependencies[3] = DeployDependency({
            deployedAddress: wrapperBeacon(), runtimeCode: V4.STOX_WRAPPED_TOKEN_VAULT_BEACON_RUNTIME_CODE_0_1_32
        });
        dependencies[4] = DeployDependency({
            deployedAddress: V4.STOX_WRAPPED_TOKEN_VAULT_0_1_32,
            runtimeCode: V4.STOX_WRAPPED_TOKEN_VAULT_RUNTIME_CODE_0_1_32
        });
        dependencies[5] = DeployDependency({
            deployedAddress: V4.STOX_UNDERLYING_SNAPSHOT_ROOT_0_1_33,
            runtimeCode: V4.STOX_UNDERLYING_SNAPSHOT_ROOT_RUNTIME_CODE_0_1_33
        });
        dependencies[6] = DeployDependency({
            deployedAddress: V4.STOX_UNDERLYING_SNAPSHOT_SHARD_0_0_1_33,
            runtimeCode: V4.STOX_UNDERLYING_SNAPSHOT_SHARD_0_RUNTIME_CODE_0_1_33
        });
>>>>>>> origin/main
        return dependencies;
    }
}
