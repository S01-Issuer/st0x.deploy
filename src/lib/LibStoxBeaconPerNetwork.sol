// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {RegistryBeaconOnNetwork} from "rain-factory-0.2.35/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {DeployDependency, LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.58/src/lib/LibRainDeploy.sol";
import {LibSafeInvariants} from "./LibSafeInvariants.sol";
import {LibBeaconInvariants} from "./LibBeaconInvariants.sol";
import {LibStoxDeployNetworks} from "./LibStoxDeployNetworks.sol";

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
    /// implementation it serves and the registry beacon proxy over it.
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
                implementation: LibBeaconInvariants.prodExpectedImplementationsForChainId(ids[i])[slot]
            });
        }
        return entries;
    }

    /// @notice `invariant` on every deployment network, then each chain's live implementation at `slot` with
    /// `runtimeCode` on that chain's network only.
    /// @param invariant Dependencies identical on every network.
    /// @param slot A `LibBeaconInvariants.*_BEACON_INDEX`.
    /// @param runtimeCode The runtime code of the live implementation at `slot`.
    /// @return The dependencies.
    function dependencies(DeployDependency[] memory invariant, uint256 slot, bytes memory runtimeCode)
        internal
        pure
        returns (NetworkDependency[] memory)
    {
        uint256[] memory ids = chainIds();
        string[] memory names = LibStoxDeployNetworks.deploymentNetworks();
        NetworkDependency[] memory shared = LibRainDeploy.onNetworks(invariant, names);
        NetworkDependency[] memory out = new NetworkDependency[](shared.length + ids.length);
        for (uint256 i = 0; i < shared.length; i++) {
            out[i] = shared[i];
        }
        for (uint256 i = 0; i < ids.length; i++) {
            out[shared.length + i] = onNetwork(
                names[i],
                DeployDependency({
                    deployedAddress: LibBeaconInvariants.prodExpectedImplementationsForChainId(ids[i])[slot],
                    runtimeCode: runtimeCode
                })
            );
        }
        return out;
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
