// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDependency, LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.58/src/lib/LibRainDeploy.sol";
import {RegistryBeaconOnNetwork} from "rain-factory-0.2.35/src/lib/LibRainDeployRegistryBeaconProxy.sol";

import {LibBeaconInvariants} from "../../../src/lib/LibBeaconInvariants.sol";
import {LibStoxBeaconPerNetwork} from "../../../src/lib/LibStoxBeaconPerNetwork.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibLiveBeaconUpgrade} from "../../../src/lib/LibLiveBeaconUpgrade.sol";

contract LibStoxBeaconPerNetworkTest is Test {
    function testChainIdsAreTheDeploymentNetworksChainIdsInOrder() external pure {
        uint256[] memory expected = LibRainDeploy.networkChainIds(
            LibRainDeploy.declaredNetworkConfigs(LibStoxDeployNetworks.deploymentNetworks())
        );
        assertEq(LibStoxBeaconPerNetwork.chainIds(), expected);
    }

    function testLiveIsEachChainsDerivedBeaconItsCodehashImplementationAndProxyOverIt() external pure {
        uint256[] memory ids = LibRainDeploy.networkChainIds(
            LibRainDeploy.declaredNetworkConfigs(LibStoxDeployNetworks.deploymentNetworks())
        );
        for (uint256 slot = 0; slot < 4; slot++) {
            RegistryBeaconOnNetwork[] memory entries = LibStoxBeaconPerNetwork.live(slot);
            assertEq(entries.length, ids.length, "entries");
            for (uint256 i = 0; i < ids.length; i++) {
                address beacon = LibBeaconInvariants.prodDerivedBeaconsForChainId(ids[i])[slot];
                bytes memory proxy = LibBeaconInvariants.registryBeaconProxyRuntimeCode(beacon);
                assertEq(entries[i].chainId, ids[i], "chain id");
                assertEq(entries[i].beacon, beacon, "beacon");
                assertEq(
                    entries[i].codeHash, LibBeaconInvariants.prodBeaconCodehashesForChainId(ids[i])[slot], "codehash"
                );
                assertEq(entries[i].proxyRuntimeCode, proxy, "proxy runtime code");
                assertEq(entries[i].proxyCodeHash, keccak256(proxy), "proxy codehash");
                assertEq(entries[i].implementation, LibLiveBeaconUpgrade.implementations()[slot], "implementation");
            }
        }
    }

    function testFuzzDependenciesAreTheInvariantThenTheUpgradeImplementationEverywhere(
        DeployDependency[] memory invariant,
        uint256 slot
    ) external pure {
        slot = bound(slot, 0, 3);
        string[] memory names = LibStoxDeployNetworks.deploymentNetworks();
        NetworkDependency[] memory deps = LibStoxBeaconPerNetwork.dependencies(invariant, slot);
        assertEq(deps.length, invariant.length + 1, "dependencies");
        for (uint256 i = 0; i < invariant.length; i++) {
            assertEq(deps[i].networks, names, "invariant networks");
            assertEq(deps[i].dependency.deployedAddress, invariant[i].deployedAddress, "invariant address");
            assertEq(deps[i].dependency.runtimeCode, invariant[i].runtimeCode, "invariant code");
        }
        NetworkDependency memory upgrade = deps[invariant.length];
        assertEq(upgrade.networks, names, "upgrade networks");
        assertEq(upgrade.dependency.deployedAddress, LibLiveBeaconUpgrade.implementations()[slot], "upgrade address");
        assertEq(upgrade.dependency.runtimeCode, LibLiveBeaconUpgrade.runtimeCodes()[slot], "upgrade code");
    }

    function testFuzzOnNetworkRequiresTheDependencyOnThatNetworkOnly(
        string memory network,
        address deployedAddress,
        bytes memory runtimeCode
    ) external pure {
        NetworkDependency memory dep = LibStoxBeaconPerNetwork.onNetwork(
            network, DeployDependency({deployedAddress: deployedAddress, runtimeCode: runtimeCode})
        );
        assertEq(dep.networks.length, 1, "networks");
        assertEq(dep.networks[0], network, "network");
        assertEq(dep.dependency.deployedAddress, deployedAddress, "address");
        assertEq(dep.dependency.runtimeCode, runtimeCode, "code");
    }
}
