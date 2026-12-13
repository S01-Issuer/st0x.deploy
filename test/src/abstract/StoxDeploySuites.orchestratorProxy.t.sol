// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.59/src/abstract/RainDeploySuitesBase.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.59/src/interface/IConfigRegistryV5.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.59/src/lib/LibRainDeploy.sol";
import {
    DeploySuiteIndex,
    LibRainDeployDeclaration,
    LocalDeployContext
} from "rain-deploy-0.1.59/src/lib/LibRainDeployDeclaration.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.59/src/lib/LibRegistryAuthority.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {ST0xOrchestrator} from "../../../src/concrete/ST0xOrchestrator.sol";
import {LibOrchestratorInvariants} from "../../../src/lib/LibOrchestratorInvariants.sol";
import {LibProdOrchestratorParams} from "../../../src/lib/LibProdOrchestratorParams.sol";
import {LibStoxConfig, ZeroOrchestratorInitialAdmin} from "../../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {BuildSuitesHarness} from "../../script/BuildSuitesHarness.sol";
import {LibTestOrchestratorDeploy} from "../../lib/LibTestOrchestratorDeploy.sol";

contract StoxDeploySuitesOrchestratorProxyTest is Test, StoxDeploySuites {
    BuildSuitesHarness internal build;

    function setUp() public virtual {
        build = new BuildSuitesHarness();
    }

    address internal constant BEACON_OWNER = address(uint160(uint256(keccak256("BEACON_OWNER"))));

    function proxySuite() internal view returns (DeploySuite memory) {
        return build.candidateSuite(ORCHESTRATOR_PROXY);
    }

    function networks(DeploySuite memory suite) internal pure returns (SupportedNetwork[] memory) {
        SupportedNetwork[] memory nets = LibRainDeploy.declaredNetworkConfigs(suite.networks);
        assertTrue(nets.length > 0, "networks");
        return nets;
    }

    function deployInstance() external returns (address) {
        LibRainDeploy.etchZoltuFactory(vm);
        LibTestOrchestratorDeploy.deployBeacon(vm);
        return LibTestOrchestratorDeploy.deployInstance(vm, makeAddr("deployer"));
    }

    function testProxySuiteDeploysTheProductionParams() external view {
        (, bytes memory params) = abi.decode(proxySuite().mechanismData, (bytes32, bytes));
        assertEq(params, abi.encode(LibProdOrchestratorParams.orchestratorParams()));
    }

    function testProxySuiteLandsAtTheInstanceOnEveryNetwork() external {
        DeployDeclaration memory declared = declaration();
        DeploySuite memory suite = proxySuite();
        SupportedNetwork[] memory nets = networks(suite);
        address instance = LibOrchestratorInvariants.mintCapsInstance();
        for (uint256 i = 0; i < nets.length; i++) {
            assertEq(deployedAddress(declared, suite, nets[i].chainId), instance, nets[i].name);
        }
        LibTestDeploy.bindBeaconInitialOwner(vm, BEACON_OWNER);
        LibTestDeploy.bindOrchestratorInitialAdmin(vm, BEACON_OWNER);
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();
        for (uint256 i = 0; i < nets.length; i++) {
            uint256 preDeploy = vm.snapshotState();
            address deployed =
                deployLocally(LocalDeployContext({d: declared, index: index, vm: vm, network: nets[i].name}), suite);
            assertEq(deployed, instance, nets[i].name);
            assertTrue(vm.revertToState(preDeploy), nets[i].name);
        }
    }

    function testFuzzProxySuiteSeatsTheBoundInitialAdminOnEveryNetwork(address admin) external {
        vm.assume(admin != address(0));
        DeploySuite memory suite = proxySuite();
        SupportedNetwork[] memory nets = networks(suite);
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
