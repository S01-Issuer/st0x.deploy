// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeploySuite} from "rain-deploy-0.1.57/src/abstract/RainDeploySuitesBase.sol";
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
/// @notice Assertions that a registry beacon proxy suite binds each deployment chain's live prod beacon and depends on
/// the V8 factory, the registry and that chain's live implementation on that chain's network, never on the beacon.
abstract contract LiveBeaconBindingTest is Test {
    /// @return How many of `suite`'s dependencies on `network` are at `dependency`.
    function dependencyCount(DeploySuite memory suite, string memory network, address dependency)
        internal
        pure
        returns (uint256)
    {
        uint256 matches = 0;
        for (uint256 i = 0; i < suite.dependencies.length; i++) {
            if (
                keccak256(bytes(suite.dependencies[i].network)) == keccak256(bytes(network))
                    && suite.dependencies[i].dependency.deployedAddress == dependency
            ) {
                matches++;
            }
        }
        return matches;
    }

    /// @return The code hash of `suite`'s one dependency on `network` at `dependency`.
    function dependencyCodeHash(DeploySuite memory suite, string memory network, address dependency)
        internal
        pure
        returns (bytes32)
    {
        assertEq(dependencyCount(suite, network, dependency), 1, string.concat(suite.suite, " on ", network));
        bytes32 codeHash;
        for (uint256 i = 0; i < suite.dependencies.length; i++) {
            if (
                keccak256(bytes(suite.dependencies[i].network)) == keccak256(bytes(network))
                    && suite.dependencies[i].dependency.deployedAddress == dependency
            ) {
                codeHash = keccak256(suite.dependencies[i].dependency.runtimeCode);
            }
        }
        return codeHash;
    }

    /// @param slot A `LibBeaconInvariants.*_BEACON_INDEX`.
    /// @param implementationRuntimeCode The runtime code of the live implementation at `slot`.
    function assertBindsLiveBeaconAndDependsOnItsImplementation(
        DeploySuite memory suite,
        uint256 slot,
        bytes memory implementationRuntimeCode
    ) internal pure {
        uint256[] memory ids = LibStoxBeaconPerNetwork.chainIds();
        string[] memory names = LibStoxBeaconPerNetwork.networks();
        RegistryBeaconOnNetwork[] memory live = LibStoxBeaconPerNetwork.live(slot);
        RegistryBeaconOnNetwork[] memory entries =
            LibRainDeployCloneMechanism.registryBeaconProxyParams(suite).beaconPerNetwork;
        assertEq(entries.length, ids.length, suite.suite);
        for (uint256 i = 0; i < ids.length; i++) {
            string memory label = string.concat(suite.suite, " on ", names[i]);
            assertEq(entries[i].chainId, ids[i], label);
            assertEq(entries[i].beacon, LibBeaconInvariants.prodDerivedBeaconsForChainId(ids[i])[slot], label);
            assertEq(abi.encode(entries[i]), abi.encode(live[i]), label);
            assertEq(
                dependencyCodeHash(suite, names[i], CLONE_FACTORY_V8_ADDRESS),
                keccak256(CLONE_FACTORY_V8_RUNTIME_CODE),
                label
            );
            assertEq(
                dependencyCodeHash(suite, names[i], CONFIG_REGISTRY_ADDRESS),
                keccak256(CONFIG_REGISTRY_RUNTIME_CODE),
                label
            );
            address implementation = LibBeaconInvariants.prodExpectedImplementationsForChainId(ids[i])[slot];
            assertEq(dependencyCodeHash(suite, names[i], implementation), keccak256(implementationRuntimeCode), label);
            for (uint256 j = 0; j < ids.length; j++) {
                assertEq(dependencyCount(suite, names[j], entries[i].beacon), 0, string.concat(label, ": beacon"));
                if (j == i) continue;
                if (LibBeaconInvariants.prodExpectedImplementationsForChainId(ids[j])[slot] == implementation) continue;
                assertEq(
                    dependencyCount(suite, names[j], implementation),
                    0,
                    string.concat(label, ": implementation on ", names[j])
                );
            }
        }
    }
}
