// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {RegistryBeaconOnNetwork} from "rain-factory-0.2.34/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {LibSafeInvariants} from "./LibSafeInvariants.sol";
import {LibBeaconInvariants} from "./LibBeaconInvariants.sol";

/// @title LibStoxBeaconPerNetwork
/// @notice Builds a registry beacon proxy suite's `beaconPerNetwork`: each deployment network's live beacon.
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
    /// @return entries The entries.
    function live(uint256 slot) internal pure returns (RegistryBeaconOnNetwork[] memory entries) {
        uint256[] memory ids = chainIds();
        entries = new RegistryBeaconOnNetwork[](ids.length);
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
    }
}
