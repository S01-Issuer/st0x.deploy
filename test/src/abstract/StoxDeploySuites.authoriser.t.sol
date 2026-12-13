// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.59/src/abstract/RainDeploySuitesBase.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.59/src/interface/IConfigRegistryV5.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.59/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration, LocalDeployContext} from "rain-deploy-0.1.59/src/lib/LibRainDeployDeclaration.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.59/src/lib/LibRegistryAuthority.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {
    StoxOffchainAssetReceiptVaultAuthorizerV1
} from "../../../src/concrete/authorize/StoxOffchainAssetReceiptVaultAuthorizerV1.sol";
import {LibAuthoriserClone} from "../../../src/lib/LibAuthoriserClone.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibTimelockInvariants} from "../../../src/lib/LibTimelockInvariants.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {StoxAuthorizerInitTest} from "../../lib/StoxAuthorizerInitTest.sol";
import {BuildSuitesHarness} from "../../script/BuildSuitesHarness.sol";

contract StoxDeploySuitesAuthoriserTest is StoxAuthorizerInitTest, StoxDeploySuites {
    BuildSuitesHarness internal build;

    function setUp() external {
        build = new BuildSuitesHarness();
    }

    function authoriserSuite() internal view returns (DeploySuite memory) {
        return build.candidateSuite(AUTHORISER);
    }

    function networks() internal view returns (SupportedNetwork[] memory) {
        SupportedNetwork[] memory nets = LibRainDeploy.declaredNetworkConfigs(declaration().networks);
        assertTrue(nets.length > 0, "networks");
        return nets;
    }

    function bindAuthoriserInitialAdmin(address admin) internal {
        LibTestDeploy.etchConfigRegistry(vm);
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME,
            "address",
            abi.encode(admin)
        );
    }

    function context(string memory network) internal view returns (LocalDeployContext memory) {
        return
            LocalDeployContext({
                d: declaration(), index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: network
            });
    }

    function deployOnChain(string memory network) external {
        deployLocallyOnChain(context(network), authoriserSuite());
    }

    function fuzzedNetwork(uint256 networkIndex) internal view returns (string memory) {
        string[] memory declared = declaration().networks;
        return declared[bound(networkIndex, 0, declared.length - 1)];
    }

    function assertAdminSeated(address admin) internal view {
        StoxOffchainAssetReceiptVaultAuthorizerV1 authoriser =
            StoxOffchainAssetReceiptVaultAuthorizerV1(LibAuthoriserClone.cloneDeployedAddress());
        bytes32[7] memory admins = adminRoles();
        for (uint256 i = 0; i < admins.length; i++) {
            assertTrue(authoriser.hasRole(admins[i], admin), "admin role");
        }
    }

    function testAuthoriserSuiteDeclaresTheCloneOnEveryNetwork() external view {
        DeployDeclaration memory declared = declaration();
        DeploySuite memory suite = authoriserSuite();
        assertEq(suite.networks, declared.networks, "networks");
        assertEq(suite.storedDeployedAddress, LibAuthoriserClone.cloneDeployedAddress(), "stored address");
        SupportedNetwork[] memory nets = LibRainDeploy.declaredNetworkConfigs(declared.networks);
        assertTrue(nets.length > 0, "networks");
        for (uint256 i = 0; i < nets.length; i++) {
            assertEq(
                deployedAddress(declared, suite, nets[i].chainId),
                LibAuthoriserClone.cloneDeployedAddress(),
                nets[i].name
            );
        }
    }

    function testAuthoriserSuiteDeploysTheCloneOnEveryNetwork() external {
        DeploySuite memory suite = authoriserSuite();
        bindAuthoriserInitialAdmin(LibTimelockInvariants.STOX_GOVERNANCE_TIMELOCK);
        LocalDeployContext memory ctx = context("");
        SupportedNetwork[] memory nets = LibRainDeploy.declaredNetworkConfigs(ctx.d.networks);
        assertTrue(nets.length > 0, "networks");
        for (uint256 i = 0; i < nets.length; i++) {
            uint256 preDeploy = vm.snapshotState();
            ctx.network = nets[i].name;
            address deployed = deployLocally(ctx, suite);
            assertEq(deployed, LibAuthoriserClone.cloneDeployedAddress(), nets[i].name);
            assertEq(deployed.code, suite.storedRuntimeCode, nets[i].name);
            assertEq(deployed.codehash, suite.storedBytecodeHash, nets[i].name);
            assertAdminSeated(LibTimelockInvariants.STOX_GOVERNANCE_TIMELOCK);
            vm.revertToState(preDeploy);
        }
    }

    /// Base's timelock differs from the other chains', and the clone still lands at one address.
    function testAuthoriserSuiteSeatsEachChainsTimelockAtOneAddress() external {
        DeploySuite memory suite = authoriserSuite();
        LocalDeployContext memory ctx = context("");
        SupportedNetwork[] memory nets = LibRainDeploy.declaredNetworkConfigs(ctx.d.networks);
        assertTrue(nets.length > 0, "networks");
        for (uint256 i = 0; i < nets.length; i++) {
            uint256 preDeploy = vm.snapshotState();
            vm.chainId(nets[i].chainId);
            address timelock = LibTimelockInvariants.timelockForChainId(nets[i].chainId);
            bindAuthoriserInitialAdmin(timelock);
            ctx.network = nets[i].name;
            deployLocallyOnChain(ctx, suite);
            assertEq(LibAuthoriserClone.cloneDeployedAddress().code, suite.storedRuntimeCode, nets[i].name);
            assertAdminSeated(timelock);
            vm.revertToState(preDeploy);
        }
    }

    /// A binding of the name under any other authority leaves it unbound under the root, so it names no admin.
    function testFuzzAuthoriserSuiteRefusesWhileTheInitialAdminIsUnboundUnderTheRoot(
        uint64 chainId,
        uint256 networkIndex,
        address authority,
        address admin
    ) external {
        vm.assume(authority != LibRegistryAuthority.ROOT_AUTHORITY);
        vm.chainId(chainId);
        LibTestDeploy.etchConfigRegistry(vm);
        LibTestDeploy.bind(vm, authority, LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME, "address", abi.encode(admin));
        vm.expectRevert(
            abi.encodeWithSelector(
                IConfigRegistryV5.NameNotRegistered.selector,
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME
            )
        );
        this.deployOnChain(fuzzedNetwork(networkIndex));
    }

    function testFuzzAuthoriserSuiteAddressIsTheSameWhateverTheChainAndAdmin(
        uint64 chainId,
        uint256 networkIndex,
        address admin
    ) external {
        vm.assume(admin != address(0));
        vm.chainId(chainId);
        bindAuthoriserInitialAdmin(admin);
        DeploySuite memory suite = authoriserSuite();
        LocalDeployContext memory ctx = context("");
        assertEq(deployedAddress(ctx.d, suite, chainId), LibAuthoriserClone.cloneDeployedAddress(), "declared address");
        ctx.network = ctx.d.networks[bound(networkIndex, 0, ctx.d.networks.length - 1)];
        deployLocallyOnChain(ctx, suite);
        assertEq(LibAuthoriserClone.cloneDeployedAddress().code, suite.storedRuntimeCode, "runtime code");
        assertAdminSeated(admin);
    }
}
