// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {RegistryBeaconOnNetwork} from "rain-factory-0.2.36/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {DeployDependency, LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.59/src/lib/LibRainDeploy.sol";
import {LibSafeInvariants} from "./LibSafeInvariants.sol";
import {LibBeaconInvariants} from "./LibBeaconInvariants.sol";
import {LibStoxDeployNetworks} from "./LibStoxDeployNetworks.sol";
import {LibLiveBeaconUpgrade} from "./LibLiveBeaconUpgrade.sol";
import {LibProdDeployV4 as V4} from "../generated/LibProdDeployV4.sol";

/// @title LibStoxBeaconPerNetwork
/// @notice Builds a registry beacon proxy suite's `beaconPerNetwork` and dependencies from each chain's live beacon.
library LibStoxBeaconPerNetwork {
    /// @notice The chain ids of `LibStoxDeployNetworks.deploymentNetworks()`, in the same order.
    /// @return The chain ids.
    function chainIds() internal pure returns (uint256[] memory) {
        uint256[] memory ids = new uint256[](6);
        ids[0] = LibSafeInvariants.BASE_CHAIN_ID;
        ids[1] = LibSafeInvariants.ETHEREUM_CHAIN_ID;
        ids[2] = LibSafeInvariants.HYPEREVM_CHAIN_ID;
        ids[3] = LibSafeInvariants.ROBINHOOD_CHAIN_ID;
        ids[4] = LibSafeInvariants.BSC_CHAIN_ID;
        ids[5] = LibSafeInvariants.ZEROG_CHAIN_ID;
        return ids;
    }

    /// @notice One entry per chain in `chainIds()`: that chain's live beacon at `slot`, its code hash, the
    /// implementation the upgrade points it at and the registry beacon proxy over it.
    /// @param slot A `LibBeaconInvariants.*_BEACON_INDEX`.
    /// @return The entries.
    function live(uint256 slot) internal pure returns (RegistryBeaconOnNetwork[] memory) {
        uint256[] memory ids = chainIds();
        RegistryBeaconOnNetwork[] memory entries = new RegistryBeaconOnNetwork[](ids.length);
        for (uint256 i = 0; i < ids.length; i++) {
            address beacon = LibBeaconInvariants.prodDerivedBeaconsForChainId(ids[i])[slot];
            bytes memory proxyRuntimeCode = LibBeaconInvariants.registryBeaconProxyRuntimeCode(beacon);
            entries[i] = RegistryBeaconOnNetwork({
                chainId: ids[i],
                beacon: beacon,
                codeHash: LibBeaconInvariants.prodBeaconCodehashesForChainId(ids[i])[slot],
                proxyCodeHash: keccak256(proxyRuntimeCode),
                proxyRuntimeCode: proxyRuntimeCode,
                implementation: LibLiveBeaconUpgrade.implementations()[slot]
            });
        }
        return entries;
    }

    /// @notice `invariant`, then the upgrade implementation at `slot`, on every deployment network, then on each
    /// network what places its live beacon at `slot`.
    /// @param invariant Dependencies identical on every network.
    /// @param slot A `LibBeaconInvariants.*_BEACON_INDEX`.
    /// @return The dependencies.
    function dependencies(DeployDependency[] memory invariant, uint256 slot)
        internal
        pure
        returns (NetworkDependency[] memory)
    {
        DeployDependency[] memory all = new DeployDependency[](invariant.length + 1);
        for (uint256 i = 0; i < invariant.length; i++) {
            all[i] = invariant[i];
        }
        all[invariant.length] = DeployDependency({
            deployedAddress: LibLiveBeaconUpgrade.implementations()[slot],
            runtimeCode: LibLiveBeaconUpgrade.runtimeCodes()[slot]
        });
        string[] memory names = LibStoxDeployNetworks.deploymentNetworks();
        NetworkDependency[] memory shared = LibRainDeploy.onNetworks(all, names);
        uint256[] memory ids = chainIds();
        NetworkDependency[] memory out = new NetworkDependency[](shared.length + names.length);
        for (uint256 i = 0; i < shared.length; i++) {
            out[i] = shared[i];
        }
        for (uint256 i = 0; i < names.length; i++) {
            out[shared.length + i] = onNetwork(names[i], beaconPlacement(ids[i], slot));
        }
        return out;
    }

    /// @notice What places `chainId`'s live beacon at `slot`: the beacon-set deployer whose constructor created it,
    /// else the beacon itself.
    /// @param chainId The chain id.
    /// @param slot A `LibBeaconInvariants.*_BEACON_INDEX`.
    /// @return The dependency.
    function beaconPlacement(uint256 chainId, uint256 slot) internal pure returns (DeployDependency memory) {
        if (slot == LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX) {
            return DeployDependency({
                deployedAddress: V4.ST0X_ORCHESTRATOR_BEACON_SET_DEPLOYER_0_1_30,
                runtimeCode: V4.ST0X_ORCHESTRATOR_BEACON_SET_DEPLOYER_RUNTIME_CODE_0_1_30
            });
        }
        address deployer = LibBeaconInvariants.prodBeaconSetDeployerForChainId(chainId);
        if (deployer != address(0) && slot != LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX) {
            return DeployDependency({
                deployedAddress: deployer,
                runtimeCode: V4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_RUNTIME_CODE_0_1_1
            });
        }
        return DeployDependency({
            deployedAddress: LibBeaconInvariants.prodDerivedBeaconsForChainId(chainId)[slot],
            runtimeCode: V4.STOX_WRAPPED_TOKEN_VAULT_BEACON_RUNTIME_CODE_0_1_1
        });
    }

    /// @notice `dependency` required on `network` only.
    /// @param network The network.
    /// @param dependency The dependency.
    /// @return The dependency on that network.
    function onNetwork(string memory network, DeployDependency memory dependency)
        internal
        pure
        returns (NetworkDependency memory)
    {
        string[] memory networks = new string[](1);
        networks[0] = network;
        return NetworkDependency({networks: networks, dependency: dependency});
    }
}
