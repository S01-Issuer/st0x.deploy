// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
<<<<<<< HEAD
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.56/src/interface/IConfigRegistryV5.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.56/src/lib/LibRainDeployDeclaration.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.33/src/lib/LibRainDeployRegistryBeaconProxy.sol";
=======
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.56/src/interface/IConfigRegistryV5.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.56/src/lib/LibRainDeployDeclaration.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
>>>>>>> origin/main

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {ST0xOrchestrator} from "../../../src/concrete/ST0xOrchestrator.sol";
import {
    DEPLOYED_ADDRESS as ST0X_ORCHESTRATOR_0_1_30,
    RUNTIME_CODE as ST0X_ORCHESTRATOR_0_1_30_RUNTIME_CODE
} from "../../../src/generated/0_1_30/ST0xOrchestrator.sol";
import {LibBeaconInvariants} from "../../../src/lib/LibBeaconInvariants.sol";
import {LibOrchestratorInvariants} from "../../../src/lib/LibOrchestratorInvariants.sol";
import {LibProdOrchestratorParams} from "../../../src/lib/LibProdOrchestratorParams.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxConfig, ZeroOrchestratorInitialAdmin} from "../../../src/lib/LibStoxConfig.sol";
import {LibLocalProdState} from "../../lib/LibLocalProdState.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {BuildSuitesHarness} from "../../script/BuildSuitesHarness.sol";
import {LibTestOrchestratorDeploy} from "../../lib/LibTestOrchestratorDeploy.sol";

contract StoxDeploySuitesOrchestratorProxyTest is Test, StoxDeploySuites {
<<<<<<< HEAD
    function setUp() external {
        LibLocalProdState.beacons(vm, LibSafeInvariants.BASE_CHAIN_ID);
        vm.chainId(LibSafeInvariants.BASE_CHAIN_ID);
    }
=======
    BuildSuitesHarness internal build;

    function setUp() public virtual {
        build = new BuildSuitesHarness();
    }

    address internal constant BEACON_OWNER = address(uint160(uint256(keccak256("BEACON_OWNER"))));
>>>>>>> origin/main

    function proxySuite() internal view returns (DeploySuite memory) {
        return build.candidateSuite(ORCHESTRATOR_PROXY);
    }

    function networks() internal view returns (SupportedNetwork[] memory) {
        SupportedNetwork[] memory nets = LibRainDeploy.declaredNetworkConfigs(proxySuite().networks);
        assertTrue(nets.length > 0, "networks");
        return nets;
    }

    function suiteParams() internal view returns (RegistryBeaconProxyParams memory) {
        (, bytes memory params) = abi.decode(proxySuite().mechanismData, (bytes32, bytes));
        return abi.decode(params, (RegistryBeaconProxyParams));
    }

    function deployInstance() external returns (address) {
        LibRainDeploy.etchZoltuFactory(vm);
        address beacon = LibTestOrchestratorDeploy.deployBeacon(vm);
        return LibTestOrchestratorDeploy.deployInstance(vm, beacon, makeAddr("deployer"));
    }

    function testProxySuiteDeploysTheProductionParams() external view {
        RegistryBeaconProxyParams memory params = suiteParams();
        RegistryBeaconProxyParams memory prod = LibProdOrchestratorParams.orchestratorParams();
        assertEq(params.factory, prod.factory, "factory");
        assertEq(params.registry, prod.registry, "registry");
        assertEq(params.authority, prod.authority, "authority");
        assertEq(params.beaconName, prod.beaconName, "beaconName");
        assertEq(params.data, prod.data, "data");
        assertEq(params.salt, prod.salt, "salt");
    }

    function testProxySuiteDeclaresEachNetworksLiveOrchestratorBeacon() external view {
        RegistryBeaconProxyParams memory params = suiteParams();
        SupportedNetwork[] memory nets = networks();
        assertEq(params.beaconPerNetwork.length, nets.length, "entries");
        uint256 index = LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX;
        for (uint256 i = 0; i < nets.length; i++) {
            uint256 chainId = nets[i].chainId;
            RegistryBeaconOnNetwork memory entry = LibRainDeployRegistryBeaconProxy.beaconOnNetwork(params, chainId);
            address beacon = LibBeaconInvariants.prodBeaconsForChainId(chainId)[index];
            assertEq(entry.beacon, beacon, nets[i].name);
            assertEq(entry.codeHash, LibBeaconInvariants.prodBeaconCodehashesForChainId(chainId)[index], nets[i].name);
            assertEq(entry.proxyRuntimeCode, LibBeaconInvariants.registryBeaconProxyRuntimeCode(beacon), nets[i].name);
            assertEq(entry.implementation, ST0X_ORCHESTRATOR_0_1_30, nets[i].name);
            assertEq(entry.implementationRuntimeCode, ST0X_ORCHESTRATOR_0_1_30_RUNTIME_CODE, nets[i].name);
        }
    }

    function testProxySuiteLandsAtTheInstanceOnEveryNetwork() external {
        DeployDeclaration memory declared = declaration();
        DeploySuite memory suite = proxySuite();
        SupportedNetwork[] memory nets = networks();
        address instance = LibOrchestratorInvariants.mintCapsInstance();
        for (uint256 i = 0; i < nets.length; i++) {
            assertEq(deployedAddress(declared, suite, nets[i].chainId), instance, nets[i].name);
        }
        LibTestDeploy.bindBeaconInitialOwner(vm, BEACON_OWNER);
        LibTestDeploy.bindOrchestratorInitialAdmin(vm, BEACON_OWNER);
        address[] memory deployed = deployLocally(declared, LibRainDeployDeclaration.emptyIndex(), vm, suite);
        assertEq(deployed.length, nets.length, "deployed");
        for (uint256 i = 0; i < deployed.length; i++) {
            assertEq(deployed[i], instance, nets[i].name);
        }
    }

    function testFuzzProxySuiteSeatsTheBoundInitialAdminOnEveryNetwork(address admin) external {
        vm.assume(admin != address(0));
        DeployDeclaration memory declared = declaration();
        DeploySuite memory suite = proxySuite();
        RegistryBeaconProxyParams memory params = suiteParams();
        SupportedNetwork[] memory nets = networks();
        for (uint256 i = 0; i < nets.length; i++) {
            uint256 preDeploy = vm.snapshotState();
            vm.chainId(nets[i].chainId);
            LibTestDeploy.bindOrchestratorInitialAdmin(vm, admin);
            ST0xOrchestrator instance = ST0xOrchestrator(payable(this.deployInstance()));
            RegistryBeaconOnNetwork memory entry =
                LibRainDeployRegistryBeaconProxy.beaconOnNetwork(params, nets[i].chainId);
            assertEq(address(instance), suite.storedDeployedAddress, nets[i].name);
            assertEq(address(instance).code, entry.proxyRuntimeCode, nets[i].name);
            assertEq(address(instance).codehash, expectedBytecodeHash(declared, suite, nets[i].chainId), nets[i].name);
            assertTrue(instance.hasRole(instance.DEFAULT_ADMIN_ROLE(), admin), "DEFAULT_ADMIN_ROLE");
            assertTrue(instance.hasRole(instance.MINT_ADMIN_ROLE(), admin), "MINT_ADMIN_ROLE");
            assertTrue(instance.hasRole(instance.BURN_ADMIN_ROLE(), admin), "BURN_ADMIN_ROLE");
            assertTrue(instance.hasRole(instance.EMERGENCY_ADMIN_ROLE(), admin), "EMERGENCY_ADMIN_ROLE");
            vm.revertToState(preDeploy);
        }
    }

    function testProxySuiteRefusesWhereTheInitialAdminIsUnbound() external {
        vm.expectRevert(
            abi.encodeWithSelector(
                IConfigRegistryV5.NameNotRegistered.selector,
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME
            )
        );
        this.deployInstance();
    }

    function testProxySuiteRefusesWhereTheInitialAdminIsBoundToZero() external {
        LibTestDeploy.bindOrchestratorInitialAdmin(vm, address(0));
        vm.expectRevert(abi.encodeWithSelector(ZeroOrchestratorInitialAdmin.selector));
        this.deployInstance();
    }
}
