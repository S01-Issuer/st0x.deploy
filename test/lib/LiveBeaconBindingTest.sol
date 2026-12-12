// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeploySuite} from "rain-deploy-0.1.57/src/abstract/RainDeploySuitesBase.sol";
import {NetworkDependency} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "rain-deploy-0.1.57/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    RUNTIME_CODE as CLONE_FACTORY_V8_RUNTIME_CODE
} from "rain-factory-deploy-0.2.23/src/generated/0_2_5/CloneFactory.sol";
import {LibRainDeployCloneMechanism} from "rain-factory-0.2.34/src/lib/LibRainDeployCloneMechanism.sol";
import {RegistryBeaconOnNetwork} from "rain-factory-0.2.34/src/lib/LibRainDeployRegistryBeaconProxy.sol";

import {LibBeaconInvariants} from "../../src/lib/LibBeaconInvariants.sol";
import {LibStoxBeaconPerNetwork} from "../../src/lib/LibStoxBeaconPerNetwork.sol";

/// @title LiveBeaconBindingTest
/// @notice Assertions that a registry beacon proxy binds each deployment chain's live prod beacon and depends on the V8
/// factory, the registry and that chain's live implementation on that chain's network, never on a beacon.
abstract contract LiveBeaconBindingTest is Test {
    /// @return How many of `deps` on `network` are at `dependency`.
    function dependencyCount(NetworkDependency[] memory deps, string memory network, address dependency)
        internal
        pure
        returns (uint256)
    {
        uint256 matches = 0;
        for (uint256 i = 0; i < deps.length; i++) {
            if (
                keccak256(bytes(deps[i].network)) == keccak256(bytes(network))
                    && deps[i].dependency.deployedAddress == dependency
            ) {
                matches++;
            }
        }
        return matches;
    }

    /// @return The code hash of the one entry of `deps` on `network` at `dependency`.
    function dependencyCodeHash(
        NetworkDependency[] memory deps,
        string memory network,
        address dependency,
        string memory label
    ) internal pure returns (bytes32) {
        assertEq(dependencyCount(deps, network, dependency), 1, string.concat(label, " on ", network));
        bytes32 codeHash;
        for (uint256 i = 0; i < deps.length; i++) {
            if (
                keccak256(bytes(deps[i].network)) == keccak256(bytes(network))
                    && deps[i].dependency.deployedAddress == dependency
            ) {
                codeHash = keccak256(deps[i].dependency.runtimeCode);
            }
        }
        return codeHash;
    }

    /// @param slot A `LibBeaconInvariants.*_BEACON_INDEX`.
    function assertBindsLiveBeacon(RegistryBeaconOnNetwork[] memory entries, uint256 slot, string memory label)
        internal
        pure
    {
        uint256[] memory ids = LibStoxBeaconPerNetwork.chainIds();
        RegistryBeaconOnNetwork[] memory live = LibStoxBeaconPerNetwork.live(slot);
        assertEq(entries.length, ids.length, label);
        for (uint256 i = 0; i < ids.length; i++) {
            string memory chainLabel = string.concat(label, " on ", vm.toString(ids[i]));
            assertEq(entries[i].chainId, ids[i], chainLabel);
            assertEq(entries[i].beacon, LibBeaconInvariants.prodDerivedBeaconsForChainId(ids[i])[slot], chainLabel);
            assertEq(abi.encode(entries[i]), abi.encode(live[i]), chainLabel);
        }
    }

    /// No beacon at `slot` is a dependency on any network.
    /// @param slot A `LibBeaconInvariants.*_BEACON_INDEX`.
    /// @param implementationRuntimeCode The runtime code of the live implementation at `slot`.
    function assertDependsOnLiveImplementation(
        NetworkDependency[] memory deps,
        uint256 slot,
        bytes memory implementationRuntimeCode,
        string memory label
    ) internal pure {
        uint256[] memory ids = LibStoxBeaconPerNetwork.chainIds();
        string[] memory names = LibStoxBeaconPerNetwork.networks();
        for (uint256 i = 0; i < ids.length; i++) {
            assertEq(
                dependencyCodeHash(deps, names[i], CLONE_FACTORY_V8_ADDRESS, label),
                keccak256(CLONE_FACTORY_V8_RUNTIME_CODE),
                label
            );
            assertEq(
                dependencyCodeHash(deps, names[i], CONFIG_REGISTRY_ADDRESS, label),
                keccak256(CONFIG_REGISTRY_RUNTIME_CODE),
                label
            );
            address implementation = LibBeaconInvariants.prodExpectedImplementationsForChainId(ids[i])[slot];
            assertEq(
                dependencyCodeHash(deps, names[i], implementation, label), keccak256(implementationRuntimeCode), label
            );
            address beacon = LibBeaconInvariants.prodDerivedBeaconsForChainId(ids[i])[slot];
            for (uint256 j = 0; j < ids.length; j++) {
                string memory onNetwork = string.concat(label, " on ", names[j]);
                assertEq(dependencyCount(deps, names[j], beacon), 0, string.concat(onNetwork, ": beacon"));
                if (j == i) continue;
                if (LibBeaconInvariants.prodExpectedImplementationsForChainId(ids[j])[slot] == implementation) {
                    continue;
                }
                assertEq(
                    dependencyCount(deps, names[j], implementation),
                    0,
                    string.concat(onNetwork, ": ", names[i], "'s implementation")
                );
            }
        }
    }

    /// @param slot A `LibBeaconInvariants.*_BEACON_INDEX`.
    /// @param implementationRuntimeCode The runtime code of the live implementation at `slot`.
    function assertBindsLiveBeaconAndDependsOnItsImplementation(
        DeploySuite memory suite,
        uint256 slot,
        bytes memory implementationRuntimeCode
    ) internal pure {
        assertBindsLiveBeacon(
            LibRainDeployCloneMechanism.registryBeaconProxyParams(suite).beaconPerNetwork, slot, suite.suite
        );
        assertDependsOnLiveImplementation(suite.dependencies, slot, implementationRuntimeCode, suite.suite);
    }
}
