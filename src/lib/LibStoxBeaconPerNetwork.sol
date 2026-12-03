// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {RegistryBeaconOnNetwork} from "rain-factory-0.2.24/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {LibSafeInvariants} from "./LibSafeInvariants.sol";

/// @title LibStoxBeaconPerNetwork
/// @notice Builds a registry beacon proxy suite's `beaconPerNetwork` for a suite whose beacon, proxy code and
/// implementation are the same on every chain ST0x deploys to.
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

    /// @notice One entry per chain in `chainIds()`, each declaring the same beacon, proxy code and implementation.
    /// @param beacon The beacon the binding resolves to.
    /// @param codeHash The beacon's code hash.
    /// @param proxyRuntimeCode The proxy's runtime code.
    /// @param implementation The implementation the beacon serves.
    /// @param implementationRuntimeCode The implementation's runtime code.
    /// @return entries The entries.
    function sameOnEveryNetwork(
        address beacon,
        bytes32 codeHash,
        bytes memory proxyRuntimeCode,
        address implementation,
        bytes memory implementationRuntimeCode
    ) internal pure returns (RegistryBeaconOnNetwork[] memory entries) {
        uint256[] memory ids = chainIds();
        entries = new RegistryBeaconOnNetwork[](ids.length);
        bytes32 proxyCodeHash = keccak256(proxyRuntimeCode);
        for (uint256 i = 0; i < ids.length; i++) {
            entries[i] = RegistryBeaconOnNetwork({
                chainId: ids[i],
                beacon: beacon,
                codeHash: codeHash,
                proxyCodeHash: proxyCodeHash,
                proxyRuntimeCode: proxyRuntimeCode,
                implementation: implementation,
                implementationRuntimeCode: implementationRuntimeCode
            });
        }
    }
}
