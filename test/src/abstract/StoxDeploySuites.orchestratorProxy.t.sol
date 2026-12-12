// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.57/src/abstract/RainDeploySuitesBase.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.57/src/interface/IConfigRegistryV5.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";
import {
    DeploySuiteIndex,
    LibRainDeployDeclaration,
    LocalDeployContext
} from "rain-deploy-0.1.57/src/lib/LibRainDeployDeclaration.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.57/src/lib/LibRegistryAuthority.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {ST0xOrchestrator} from "../../../src/concrete/ST0xOrchestrator.sol";
import {LibOrchestratorInvariants} from "../../../src/lib/LibOrchestratorInvariants.sol";
import {LibProdOrchestratorParams} from "../../../src/lib/LibProdOrchestratorParams.sol";
import {LibStoxConfig, ZeroOrchestratorInitialAdmin} from "../../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {BuildSuitesHarness} from "../../script/BuildSuitesHarness.sol";
import {LibTestOrchestratorDeploy} from "../../lib/LibTestOrchestratorDeploy.sol";
import {LiveBeaconBindingTest} from "../../lib/LiveBeaconBindingTest.sol";
import {LibLocalProdState} from "../../lib/LibLocalProdState.sol";
import {RegistryBeaconOnNetwork} from "rain-factory-0.2.34/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {LibProdDeployV4 as V4} from "../../../src/generated/LibProdDeployV4.sol";
import {LibST0xOrchestratorProxy} from "../../../src/generated/LibST0xOrchestratorProxy.sol";
import {LibBeaconInvariants} from "../../../src/lib/LibBeaconInvariants.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxBeaconPerNetwork} from "../../../src/lib/LibStoxBeaconPerNetwork.sol";

contract StoxDeploySuitesOrchestratorProxyTest is LiveBeaconBindingTest, StoxDeploySuites {
    BuildSuitesHarness internal build;

    function setUp() public virtual {
        build = new BuildSuitesHarness();
    }

    address internal constant BEACON_OWNER = address(uint160(uint256(keccak256("BEACON_OWNER"))));

    function proxySuite() internal view returns (DeploySuite memory) {
        return build.candidateSuite(ORCHESTRATOR_PROXY);
    }

    function networks() internal view returns (SupportedNetwork[] memory) {
        SupportedNetwork[] memory nets = LibRainDeploy.declaredNetworkConfigs(proxySuite().networks);
        assertTrue(nets.length > 0, "networks");
        return nets;
    }

    function deployInstance() external returns (address) {
        LibRainDeploy.etchZoltuFactory(vm);
        return LibTestOrchestratorDeploy.deployAll(vm, makeAddr("deployer"));
    }

    function testProxySuiteDeploysTheProductionParams() external view {
        (, bytes memory params) = abi.decode(proxySuite().mechanismData, (bytes32, bytes));
        assertEq(params, abi.encode(LibProdOrchestratorParams.orchestratorParams()));
    }

    /// Each chain's entry is that chain's live orchestrator beacon; the dependencies are the V8 factory and the
    /// registry on every network and each chain's live orchestrator implementation on its own network, nothing else.
    function testProxySuiteBindsEachChainsLiveOrchestratorBeaconAndDependsOnItsImplementation() external view {
        DeploySuite memory suite = proxySuite();
        assertBindsLiveBeaconAndDependsOnItsImplementation(
            suite, LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX, V4.ST0X_ORCHESTRATOR_RUNTIME_CODE_0_1_30
        );
        assertEq(suite.dependencies.length, 3 * LibStoxBeaconPerNetwork.chainIds().length, "dependencies");
        assertEq(
            abi.encode(suite.dependencies),
            abi.encode(LibProdOrchestratorParams.orchestratorDependencies()),
            "production dependencies"
        );
    }

    function testProxySuiteStoresTheProxyOverBasesLiveOrchestratorBeacon() external view {
        RegistryBeaconOnNetwork[] memory live =
            LibStoxBeaconPerNetwork.live(LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX);
        uint256 matches = 0;
        for (uint256 i = 0; i < live.length; i++) {
            if (live[i].chainId != LibSafeInvariants.BASE_CHAIN_ID) continue;
            matches++;
            assertEq(proxySuite().storedRuntimeCode, live[i].proxyRuntimeCode, "stored runtime code");
            assertEq(LibST0xOrchestratorProxy.RUNTIME_CODE, live[i].proxyRuntimeCode, "generated runtime code");
        }
        assertEq(matches, 1, "Base");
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
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();
        for (uint256 i = 0; i < nets.length; i++) {
            uint256 preDeploy = vm.snapshotState();
            vm.chainId(nets[i].chainId);
            LibLocalProdState.beacons(vm, nets[i].chainId);
            address deployed = deployLocally(
                LocalDeployContext({d: declared, index: index, vm: vm, network: nets[i].name}), suite
            );
            assertEq(deployed, instance, nets[i].name);
            assertTrue(vm.revertToState(preDeploy), nets[i].name);
        }
    }

    function testFuzzProxySuiteSeatsTheBoundInitialAdminOnEveryNetwork(address admin) external {
        vm.assume(admin != address(0));
        DeploySuite memory suite = proxySuite();
        SupportedNetwork[] memory nets = networks();
        for (uint256 i = 0; i < nets.length; i++) {
            uint256 preDeploy = vm.snapshotState();
            vm.chainId(nets[i].chainId);
            LibTestDeploy.bindBeaconInitialOwner(vm, BEACON_OWNER);
            LibTestDeploy.bindOrchestratorInitialAdmin(vm, admin);
            ST0xOrchestrator instance = ST0xOrchestrator(payable(this.deployInstance()));
            assertEq(address(instance), suite.storedDeployedAddress, nets[i].name);
            assertEq(address(instance).code, suite.storedRuntimeCode, nets[i].name);
            assertEq(address(instance).codehash, suite.storedBytecodeHash, nets[i].name);
            assertTrue(instance.hasRole(instance.DEFAULT_ADMIN_ROLE(), admin), "DEFAULT_ADMIN_ROLE");
            assertTrue(instance.hasRole(instance.MINT_ADMIN_ROLE(), admin), "MINT_ADMIN_ROLE");
            assertTrue(instance.hasRole(instance.BURN_ADMIN_ROLE(), admin), "BURN_ADMIN_ROLE");
            assertTrue(instance.hasRole(instance.EMERGENCY_ADMIN_ROLE(), admin), "EMERGENCY_ADMIN_ROLE");
            vm.revertToState(preDeploy);
        }
    }

    function testProxySuiteRefusesWhereTheInitialAdminIsUnbound() external {
        LibTestDeploy.bindBeaconInitialOwner(vm, BEACON_OWNER);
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
        LibTestDeploy.bindBeaconInitialOwner(vm, BEACON_OWNER);
        LibTestDeploy.bindOrchestratorInitialAdmin(vm, address(0));
        vm.expectRevert(abi.encodeWithSelector(ZeroOrchestratorInitialAdmin.selector));
        this.deployInstance();
    }
}
