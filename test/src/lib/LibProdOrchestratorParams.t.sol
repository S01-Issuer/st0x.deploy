// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDependency, LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "rain-deploy-0.1.60/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    RUNTIME_CODE as CLONE_FACTORY_V8_RUNTIME_CODE
} from "rain-factory-deploy-0.2.26/src/generated/0_2_5/CloneFactory.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.37/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.60/src/lib/LibRegistryAuthority.sol";

import {LibProdDeployV4} from "../../../src/generated/LibProdDeployV4.sol";
import {LibBeaconInvariants} from "../../../src/lib/LibBeaconInvariants.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibProdOrchestratorParams} from "../../../src/lib/LibProdOrchestratorParams.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxBeaconPerNetwork} from "../../../src/lib/LibStoxBeaconPerNetwork.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {LibLocalProdState} from "../../lib/LibLocalProdState.sol";

contract LibProdOrchestratorParamsTest is Test {
    function deploymentChainIds() internal pure returns (uint256[] memory) {
        return
            LibRainDeploy.networkChainIds(
                LibRainDeploy.declaredNetworkConfigs(LibStoxDeployNetworks.deploymentNetworks())
            );
    }

    function testBeaconPerNetworkIsEachChainsLiveOrchestratorBeaconAndTheProxyOverIt() external pure {
        uint256[] memory ids = deploymentChainIds();
        RegistryBeaconOnNetwork[] memory entries = LibProdOrchestratorParams.orchestratorParams().beaconPerNetwork;
        assertEq(entries.length, ids.length, "entries");
        uint256 slot = LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX;
        for (uint256 i = 0; i < ids.length; i++) {
            address beacon = LibBeaconInvariants.prodDerivedBeaconsForChainId(ids[i])[slot];
            bytes memory proxy = LibBeaconInvariants.registryBeaconProxyRuntimeCode(beacon);
            assertEq(entries[i].chainId, ids[i], "chain id");
            assertEq(entries[i].beacon, beacon, "beacon");
            assertEq(entries[i].codeHash, LibBeaconInvariants.prodBeaconCodehashesForChainId(ids[i])[slot], "codehash");
            assertEq(entries[i].proxyRuntimeCode, proxy, "proxy runtime code");
            assertEq(entries[i].proxyCodeHash, keccak256(proxy), "proxy codehash");
            assertEq(entries[i].implementation, LibProdDeployV4.ST0X_ORCHESTRATOR_0_1_34, "implementation");
        }
    }

    function testBeaconPerNetworkProxyRuntimeCodeIsTheDeployedInstances() external {
        address timelock = makeAddr("timelock");
        LibTestDeploy.bindBeaconInitialOwner(vm, timelock);
        LibTestDeploy.bindOrchestratorInitialAdmin(vm, timelock);
        vm.chainId(LibSafeInvariants.BASE_CHAIN_ID);
        LibLocalProdState.upgradedBeacons(vm, LibSafeInvariants.BASE_CHAIN_ID);
        address beacon = LibBeaconInvariants.prodDerivedBeaconsForChainId(
            LibSafeInvariants.BASE_CHAIN_ID
        )[LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX];
        RegistryBeaconProxyParams memory params = LibProdOrchestratorParams.orchestratorParams();
        vm.etch(params.factory, CLONE_FACTORY_V8_RUNTIME_CODE);
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.ORCHESTRATOR_BEACON_NAME,
            "address",
            abi.encode(beacon)
        );
        address instance = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStep(
            vm, "base", makeAddr("deployer"), abi.encode(params)
        );
        bytes memory expected = LibBeaconInvariants.registryBeaconProxyRuntimeCode(beacon);
        assertEq(instance.code, expected, "runtime code");
        assertEq(instance.codehash, keccak256(expected), "codehash");
        assertEq(params.beaconPerNetwork[0].proxyRuntimeCode, instance.code, "params proxy runtime code");
    }

    function testOrchestratorDependenciesAreTheV8FactoryAndRegistryAndTheUpgradeOrchestratorEverywhere() external pure {
        NetworkDependency[] memory deps = LibProdOrchestratorParams.orchestratorDependencies();
        string[] memory networks = LibStoxDeployNetworks.deploymentNetworks();
        assertEq(deps.length, 3 + networks.length, "dependencies");
        assertEq(deps[0].networks, networks, "factory networks");
        assertEq(deps[0].dependency.deployedAddress, CLONE_FACTORY_V8_ADDRESS, "factory address");
        assertEq(deps[0].dependency.codeHash, keccak256(CLONE_FACTORY_V8_RUNTIME_CODE), "factory code");
        assertEq(deps[1].networks, networks, "registry networks");
        assertEq(deps[1].dependency.deployedAddress, CONFIG_REGISTRY_ADDRESS, "registry address");
        assertEq(deps[1].dependency.codeHash, keccak256(CONFIG_REGISTRY_RUNTIME_CODE), "registry code");
        assertEq(deps[2].networks, networks, "orchestrator networks");
        assertEq(deps[2].dependency.deployedAddress, LibProdDeployV4.ST0X_ORCHESTRATOR_0_1_34, "orchestrator address");
        assertEq(
            deps[2].dependency.codeHash,
            keccak256(LibProdDeployV4.ST0X_ORCHESTRATOR_RUNTIME_CODE_0_1_34),
            "orchestrator code"
        );
        assertBeaconPlacements(deps, 3, LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX);
    }

    function assertBeaconPlacements(NetworkDependency[] memory deps, uint256 offset, uint256 slot) internal pure {
        string[] memory networks = LibStoxDeployNetworks.deploymentNetworks();
        uint256[] memory ids = LibStoxBeaconPerNetwork.chainIds();
        for (uint256 i = 0; i < networks.length; i++) {
            NetworkDependency memory placement = deps[offset + i];
            DeployDependency memory expected = LibStoxBeaconPerNetwork.beaconPlacement(ids[i], slot);
            assertEq(placement.networks.length, 1, networks[i]);
            assertEq(placement.networks[0], networks[i], networks[i]);
            assertEq(placement.dependency.deployedAddress, expected.deployedAddress, networks[i]);
            assertEq(placement.dependency.codeHash, expected.codeHash, networks[i]);
        }
    }
}
