// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {DeployDependency} from "rain-deploy-0.1.47/src/lib/LibRainDeploy.sol";
import {RegistryBeaconOnNetwork} from "rain-factory-0.2.25/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {LibSafeInvariants} from "./LibSafeInvariants.sol";
import {LibBeaconInvariants} from "./LibBeaconInvariants.sol";
import {LibProdBeaconsBase} from "./LibProdBeaconsBase.sol";
import {LibProdBeacons0_1_1} from "./LibProdBeacons0_1_1.sol";

/// @title LibStoxBeaconPerNetwork
/// @notice Builds a registry beacon proxy suite's `beaconPerNetwork` from each chain's live production beacons: Base's
/// V1 set on Base, the 0.1.1 set elsewhere.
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

    /// @notice The live production beacon at `beaconIndex` (a `LibBeaconInvariants.*_BEACON_INDEX`) on `chainId`.
    /// Off Base the receipt and receipt-vault beacons are the 0.1.1 beacon set deployer's first and second CREATEs,
    /// the addresses `LibProdBeacons0_1_1.beacons()` reads from its getters.
    /// @param chainId The chain id.
    /// @param beaconIndex The beacon's index.
    /// @return The beacon.
    function liveBeacon(uint256 chainId, uint256 beaconIndex) internal pure returns (address) {
        if (LibBeaconInvariants.runsBaseBeaconSet(chainId)) return LibProdBeaconsBase.beacons()[beaconIndex];
        address pinned = LibProdBeacons0_1_1.pinnedBeacons()[beaconIndex];
        if (pinned != address(0)) return pinned;
        address deployer = LibProdBeacons0_1_1.beaconSetDeployer();
        if (beaconIndex == LibBeaconInvariants.RECEIPT_BEACON_INDEX) {
            return LibBeaconInvariants.createAddress(deployer, 1);
        }
        return LibBeaconInvariants.createAddress(deployer, 2);
    }

    /// @notice One entry per chain in `chainIds()`: the chain's live beacon at `beaconIndex`, its pinned code hash and
    /// the implementation it serves.
    /// @param beaconIndex The beacon's index (a `LibBeaconInvariants.*_BEACON_INDEX`).
    /// @param proxyRuntimeCodeBase The proxy's runtime code on Base.
    /// @param proxyRuntimeCodeV011 The proxy's runtime code on a 0.1.1-set chain.
    /// @return entries The entries.
    function live(uint256 beaconIndex, bytes memory proxyRuntimeCodeBase, bytes memory proxyRuntimeCodeV011)
        internal
        pure
        returns (RegistryBeaconOnNetwork[] memory entries)
    {
        uint256[] memory ids = chainIds();
        entries = new RegistryBeaconOnNetwork[](ids.length);
        for (uint256 i = 0; i < ids.length; i++) {
            bytes memory proxyRuntimeCode =
                LibBeaconInvariants.runsBaseBeaconSet(ids[i]) ? proxyRuntimeCodeBase : proxyRuntimeCodeV011;
            entries[i] = RegistryBeaconOnNetwork({
                chainId: ids[i],
                beacon: liveBeacon(ids[i], beaconIndex),
                codeHash: LibBeaconInvariants.prodBeaconCodehashesForChainId(ids[i])[beaconIndex],
                proxyCodeHash: keccak256(proxyRuntimeCode),
                proxyRuntimeCode: proxyRuntimeCode,
                implementation: LibBeaconInvariants.prodExpectedImplementationsForChainId(ids[i])[beaconIndex]
            });
        }
    }

    /// @notice One entry per chain in `chainIds()`, each the same beacon, implementation and proxy code.
    /// @param beacon The beacon.
    /// @param codeHash The beacon's code hash.
    /// @param implementation The implementation the beacon serves.
    /// @param proxyRuntimeCode The proxy's runtime code.
    /// @return entries The entries.
    function everywhere(address beacon, bytes32 codeHash, address implementation, bytes memory proxyRuntimeCode)
        internal
        pure
        returns (RegistryBeaconOnNetwork[] memory entries)
    {
        uint256[] memory ids = chainIds();
        entries = new RegistryBeaconOnNetwork[](ids.length);
        for (uint256 i = 0; i < ids.length; i++) {
            entries[i] = RegistryBeaconOnNetwork({
                chainId: ids[i],
                beacon: beacon,
                codeHash: codeHash,
                proxyCodeHash: keccak256(proxyRuntimeCode),
                proxyRuntimeCode: proxyRuntimeCode,
                implementation: implementation
            });
        }
    }

    /// @notice `dependencies` followed by each distinct implementation `entries` embed, with `implementationRuntimeCode`.
    /// @param dependencies The suite's other dependencies.
    /// @param entries The suite's `beaconPerNetwork`.
    /// @param implementationRuntimeCode The runtime code of the implementation every entry's beacon serves.
    /// @return The dependencies.
    function withImplementations(
        DeployDependency[] memory dependencies,
        RegistryBeaconOnNetwork[] memory entries,
        bytes memory implementationRuntimeCode
    ) internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory all = new DeployDependency[](dependencies.length + entries.length);
        uint256 count = 0;
        for (uint256 i = 0; i < dependencies.length; i++) {
            all[count] = dependencies[i];
            count++;
        }
        for (uint256 i = 0; i < entries.length; i++) {
            bool seen = false;
            for (uint256 j = 0; j < count; j++) {
                if (all[j].deployedAddress == entries[i].implementation) {
                    seen = true;
                    break;
                }
            }
            if (!seen) {
                all[count] = DeployDependency({
                    deployedAddress: entries[i].implementation, runtimeCode: implementationRuntimeCode
                });
                count++;
            }
        }
        assembly ("memory-safe") {
            mstore(all, count)
        }
        return all;
    }
}
