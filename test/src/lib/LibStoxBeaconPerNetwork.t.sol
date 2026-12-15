// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDependency, LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {RegistryBeaconOnNetwork} from "rain-factory-0.2.37/src/lib/LibRainDeployRegistryBeaconProxy.sol";

import {LibBeaconInvariants} from "../../../src/lib/LibBeaconInvariants.sol";
import {LibStoxBeaconPerNetwork} from "../../../src/lib/LibStoxBeaconPerNetwork.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibLiveBeaconUpgrade} from "../../../src/lib/LibLiveBeaconUpgrade.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibProdDeployV4 as V4} from "../../../src/generated/LibProdDeployV4.sol";
import {LibTestBeaconPlacement} from "../../lib/LibTestBeaconPlacement.sol";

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

    function testFuzzDependenciesAreTheInvariantThenTheUpgradeImplementationEverywhereThenEachNetworksBeaconPlacement(
        DeployDependency[] memory invariant,
        uint256 slot
    ) external pure {
        slot = bound(slot, 0, 3);
        string[] memory names = LibStoxDeployNetworks.deploymentNetworks();
        NetworkDependency[] memory deps = LibStoxBeaconPerNetwork.dependencies(invariant, slot);
        assertEq(deps.length, invariant.length + 1 + names.length, "dependencies");
        for (uint256 i = 0; i < invariant.length; i++) {
            assertEq(deps[i].networks, names, "invariant networks");
            assertEq(deps[i].dependency.deployedAddress, invariant[i].deployedAddress, "invariant address");
            assertEq(deps[i].dependency.codeHash, invariant[i].codeHash, "invariant code");
        }
        NetworkDependency memory upgrade = deps[invariant.length];
        assertEq(upgrade.networks, names, "upgrade networks");
        assertEq(upgrade.dependency.deployedAddress, LibLiveBeaconUpgrade.implementations()[slot], "upgrade address");
        assertEq(upgrade.dependency.codeHash, LibLiveBeaconUpgrade.codeHashes()[slot], "upgrade code");
        LibTestBeaconPlacement.assertBeaconPlacements(vm, deps, invariant.length + 1, slot);
    }

    function testFuzzOnNetworkRequiresTheDependencyOnThatNetworkOnly(
        string memory network,
        address deployedAddress,
        bytes32 codeHash
    ) external pure {
        NetworkDependency memory dep = LibStoxBeaconPerNetwork.onNetwork(
            network, DeployDependency({deployedAddress: deployedAddress, codeHash: codeHash})
        );
        assertEq(dep.networks.length, 1, "networks");
        assertEq(dep.networks[0], network, "network");
        assertEq(dep.dependency.deployedAddress, deployedAddress, "address");
        assertEq(dep.dependency.codeHash, codeHash, "code");
    }

    function testBeaconPlacementIsTheOrchestratorSetDeployerTheVaultSetDeployerOffBaseElseTheBeacon() external pure {
        uint256[] memory ids = LibStoxBeaconPerNetwork.chainIds();
        for (uint256 i = 0; i < ids.length; i++) {
            address[4] memory beacons = LibBeaconInvariants.prodDerivedBeaconsForChainId(ids[i]);
            bytes32[4] memory beaconCodeHashes = LibBeaconInvariants.prodBeaconCodehashesForChainId(ids[i]);
            bool base = ids[i] == LibSafeInvariants.BASE_CHAIN_ID;
            for (uint256 slot = 0; slot < 4; slot++) {
                DeployDependency memory placement = LibStoxBeaconPerNetwork.beaconPlacement(ids[i], slot);
                address expectedAddress = beacons[slot];
                bytes32 expectedCodeHash = beaconCodeHashes[slot];
                if (slot == LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX) {
                    expectedAddress = V4.ST0X_ORCHESTRATOR_BEACON_SET_DEPLOYER_0_1_30;
                    expectedCodeHash = V4.ST0X_ORCHESTRATOR_BEACON_SET_DEPLOYER_CODEHASH_0_1_30;
                } else if (!base && slot != LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX) {
                    expectedAddress = LibBeaconInvariants.prodBeaconSetDeployerForChainId(ids[i]);
                    expectedCodeHash = V4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_CODEHASH_0_1_1;
                }
                assertEq(placement.deployedAddress, expectedAddress, "address");
                assertEq(placement.codeHash, expectedCodeHash, "codehash");
            }
        }
    }
}
