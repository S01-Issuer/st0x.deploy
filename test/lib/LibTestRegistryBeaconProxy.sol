// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {IBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/IBeacon.sol";
import {
    REGISTRY_BEACON_PROXY_PREFIX,
    REGISTRY_BEACON_PROXY_SUFFIX
<<<<<<< HEAD
} from "rain-extrospection-0.1.33/src/lib/LibExtrospectRegistryBeaconProxy.sol";
import {RegistryBeaconOnNetwork} from "rain-factory-0.2.33/src/lib/LibRainDeployRegistryBeaconProxy.sol";

import {LibBeaconInvariants} from "../../src/lib/LibBeaconInvariants.sol";
=======
} from "rain-extrospection-0.1.33/src/lib/LibExtrospectRegistryBeaconProxy.sol";
>>>>>>> origin/main

library LibTestRegistryBeaconProxy {
    /// Places `RegistryBeaconProxy` runtime bytecode over `beacon` at `at`.
    function etch(Vm vm, address at, address beacon) internal {
        vm.etch(
            at,
            abi.encodePacked(
                REGISTRY_BEACON_PROXY_PREFIX, bytes32(uint256(uint160(beacon))), REGISTRY_BEACON_PROXY_SUFFIX
            )
        );
    }

    /// The one `beaconPerNetwork` entry of a registry beacon proxy over
    /// `beacon` on the active chain, from `beacon`'s code and the
    /// implementation it serves.
    function onActiveChain(address beacon) internal view returns (RegistryBeaconOnNetwork[] memory) {
        address implementation = IBeacon(beacon).implementation();
        bytes memory proxyRuntimeCode = LibBeaconInvariants.registryBeaconProxyRuntimeCode(beacon);
        RegistryBeaconOnNetwork[] memory entries = new RegistryBeaconOnNetwork[](1);
        entries[0] = RegistryBeaconOnNetwork({
            chainId: block.chainid,
            beacon: beacon,
            codeHash: beacon.codehash,
            proxyCodeHash: keccak256(proxyRuntimeCode),
            proxyRuntimeCode: proxyRuntimeCode,
            implementation: implementation,
            implementationRuntimeCode: implementation.code
        });
        return entries;
    }
}
