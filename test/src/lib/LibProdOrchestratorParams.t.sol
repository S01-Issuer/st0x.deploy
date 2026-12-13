// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeploy, NetworkDependency} from "rain-deploy-0.1.58/src/lib/LibRainDeploy.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "rain-deploy-0.1.58/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    RUNTIME_CODE as CLONE_FACTORY_V8_RUNTIME_CODE
} from "rain-factory-deploy-0.2.25/src/generated/0_2_5/CloneFactory.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.35/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.58/src/lib/LibRegistryAuthority.sol";

import {LibProdDeployV4} from "../../../src/generated/LibProdDeployV4.sol";
import {LibBeaconInvariants} from "../../../src/lib/LibBeaconInvariants.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibProdOrchestratorParams} from "../../../src/lib/LibProdOrchestratorParams.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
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
            assertEq(
                entries[i].implementation,
                LibBeaconInvariants.prodExpectedImplementationsForChainId(ids[i])[slot],
                "implementation"
            );
        }
    }

    function testBeaconPerNetworkProxyRuntimeCodeIsTheDeployedInstances() external {
        address timelock = makeAddr("timelock");
        LibTestDeploy.bindBeaconInitialOwner(vm, timelock);
        LibTestDeploy.bindOrchestratorInitialAdmin(vm, timelock);
        vm.chainId(LibSafeInvariants.BASE_CHAIN_ID);
        LibLocalProdState.beacons(vm, LibSafeInvariants.BASE_CHAIN_ID);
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

    function testOrchestratorDependenciesAreTheV8FactoryAndRegistryEverywhereAndEachChainsLiveOrchestrator()
        external
        pure
    {
        NetworkDependency[] memory deps = LibProdOrchestratorParams.orchestratorDependencies();
        string[] memory networks = LibStoxDeployNetworks.deploymentNetworks();
        uint256[] memory ids = deploymentChainIds();
        assertEq(deps.length, 2 + networks.length, "dependencies");
        assertEq(deps[0].networks, networks, "factory networks");
        assertEq(deps[0].dependency.deployedAddress, CLONE_FACTORY_V8_ADDRESS, "factory address");
        assertEq(deps[0].dependency.runtimeCode, CLONE_FACTORY_V8_RUNTIME_CODE, "factory code");
        assertEq(deps[1].networks, networks, "registry networks");
        assertEq(deps[1].dependency.deployedAddress, CONFIG_REGISTRY_ADDRESS, "registry address");
        assertEq(deps[1].dependency.runtimeCode, CONFIG_REGISTRY_RUNTIME_CODE, "registry code");
        for (uint256 i = 0; i < networks.length; i++) {
            NetworkDependency memory dep = deps[2 + i];
            assertEq(dep.networks.length, 1, networks[i]);
            assertEq(dep.networks[0], networks[i], networks[i]);
            assertEq(
                dep.dependency.deployedAddress,
                LibBeaconInvariants.prodExpectedImplementationsForChainId(
                    ids[i]
                )[LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX],
                networks[i]
            );
            assertEq(dep.dependency.runtimeCode, LibProdDeployV4.ST0X_ORCHESTRATOR_RUNTIME_CODE_0_1_30, networks[i]);
        }
    }
}
