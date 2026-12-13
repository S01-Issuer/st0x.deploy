// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {IBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/IBeacon.sol";
import {DeploySuite} from "rain-deploy-0.1.59/src/abstract/RainDeploySuitesBase.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.59/src/interface/IConfigRegistryV5.sol";
import {LibRainDeploy} from "rain-deploy-0.1.59/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration, LocalDeployContext} from "rain-deploy-0.1.59/src/lib/LibRainDeployDeclaration.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.59/src/lib/LibRegistryAuthority.sol";
import {LibRainDeployMemory} from "rain-deploy-0.1.59/src/lib/LibRainDeployMemory.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {LibProdDeployCurrent} from "../../../src/generated/LibProdDeployCurrent.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {BuildSuitesHarness} from "../../script/BuildSuitesHarness.sol";

/// A registry-owned beacon suite lands at its pin, owned by the bound
/// beacon initial owner and serving the current implementation, and refuses
/// where the initial owner is unbound or bound to zero.
abstract contract RegistryOwnedBeaconSuiteTest is Test, StoxDeploySuites {
    BuildSuitesHarness internal build;

    function setUp() public virtual {
        build = new BuildSuitesHarness();
    }

    function suiteKey() internal pure virtual returns (string memory);

    function pin() internal pure virtual returns (address);

    function implementation() internal pure virtual returns (address);

    function construct() internal virtual;

    function beaconSuite() internal view returns (DeploySuite memory) {
        return build.candidateSuite(suiteKey());
    }

    function deploySuite() external returns (address[] memory) {
        return deployOnEachNetwork(beaconContext(), beaconSuite());
    }

    function beaconContext() internal view returns (LocalDeployContext memory) {
        LocalDeployContext memory ctx =
            LocalDeployContext({d: declaration(), index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: ""});
        LibRainDeployDeclaration.buildIndex(ctx.d, ctx.index);
        return ctx;
    }

    function deployOnEachNetwork(LocalDeployContext memory ctx, DeploySuite memory suite)
        internal
        returns (address[] memory)
    {
        address[] memory deployed = new address[](suite.networks.length);
        for (uint256 i = 0; i < deployed.length; i++) {
            ctx.network = suite.networks[i];
            deployed[i] = deployLocally(ctx, suite);
        }
        return deployed;
    }

    function etchBeaconDependencyClosure() internal {
        address[] memory own = new address[](1);
        own[0] = pin();
        DeploySuite memory suite = beaconSuite();
        LocalDeployContext memory ctx =
            LocalDeployContext({d: declaration(), index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: ""});
        for (uint256 i = 0; i < suite.networks.length; i++) {
            ctx.network = suite.networks[i];
            LibRainDeployDeclaration.etchDependencyClosure(ctx, suite, own);
        }
    }

    function bindBeaconInitialOwner(address owner) internal {
        LibTestDeploy.etchConfigRegistry(vm);
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.BEACON_INITIAL_OWNER_NAME,
            "address",
            abi.encode(owner)
        );
    }

    function assertDeployedAtThePin(address[] memory deployed, address owner) internal view {
        assertTrue(deployed.length > 0, "deployed");
        for (uint256 i = 0; i < deployed.length; i++) {
            assertEq(deployed[i], pin(), "deployed address");
        }
        assertEq(Ownable(pin()).owner(), owner, "owner");
        assertEq(IBeacon(pin()).implementation(), implementation(), "implementation");
    }

    function testBeaconSuiteDeploysOwnedByEachNetworksBoundTimelock() external {
        DeploySuite memory suite = beaconSuite();
        LocalDeployContext memory ctx = beaconContext();
        uint256[] memory chainIds = suiteChainIds(suite);
        assertTrue(chainIds.length > 0, "networks");
        // Deploy.preDeployCheck accepts only this bound owner.
        address timelock = LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK;
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 preDeploy = vm.snapshotState();
            vm.chainId(chainIds[i]);
            bindBeaconInitialOwner(timelock);
            uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
            assertDeployedAtThePin(deployOnEachNetwork(ctx, suite), timelock);
            LibRainDeployMemory.reclaim(pointer);
            vm.revertToState(preDeploy);
        }
    }

    function testFuzzBeaconSuiteAddressIsTheSameWhateverTheChainId(uint64 chainId, address owner) external {
        vm.assume(owner != address(0));
        vm.chainId(chainId);
        bindBeaconInitialOwner(owner);
        assertEq(deployedAddress(declaration(), beaconSuite(), chainId), pin(), "declared address");
        assertDeployedAtThePin(this.deploySuite(), owner);
    }

    function testBeaconSuiteRefusesWhereTheOwnerIsUnbound() external {
        etchBeaconDependencyClosure();
        vm.expectRevert(
            abi.encodeWithSelector(
                IConfigRegistryV5.NameNotRegistered.selector,
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.BEACON_INITIAL_OWNER_NAME
            )
        );
        construct();

        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DeployFailed.selector, false, address(0)));
        this.deploySuite();
    }

    function testBeaconSuiteRefusesWhereTheOwnerIsBoundToZero() external {
        etchBeaconDependencyClosure();
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.BEACON_INITIAL_OWNER_NAME,
            "address",
            abi.encode(address(0))
        );
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableInvalidOwner.selector, address(0)));
        construct();

        vm.expectRevert(abi.encodeWithSelector(LibRainDeploy.DeployFailed.selector, false, address(0)));
        this.deploySuite();
    }
}
