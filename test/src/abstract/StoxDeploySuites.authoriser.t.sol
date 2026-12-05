// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {
    DeployCandidate,
    DeployDeclaration,
    DeploySuite
} from "rain-deploy-0.1.47/src/abstract/RainDeploySuitesBase.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.47/src/interface/IConfigRegistryV5.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.47/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.47/src/lib/LibRainDeployDeclaration.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.47/src/lib/LibRegistryAuthority.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {
    StoxOffchainAssetReceiptVaultAuthorizerV1
} from "../../../src/concrete/authorize/StoxOffchainAssetReceiptVaultAuthorizerV1.sol";
import {LibAuthoriserClone} from "../../../src/lib/LibAuthoriserClone.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibTimelockInvariants} from "../../../src/lib/LibTimelockInvariants.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {StoxAuthorizerInitTest} from "../../lib/StoxAuthorizerInitTest.sol";

contract StoxDeploySuitesAuthoriserTest is StoxAuthorizerInitTest, StoxDeploySuites {
    function authoriserSuite(DeployDeclaration memory declared) internal pure returns (DeploySuite memory) {
        (DeploySuite memory suite, bool found) = candidateOf(declared, AUTHORISER);
        assertTrue(found, AUTHORISER);
        return suite;
    }

    function candidateNetworks() internal pure returns (string[] memory) {
        DeployDeclaration memory probe;
        probe.candidates = new DeployCandidate[](1);
        probe.candidates[0].snapshot.suite = AUTHORISER;
        setCandidateNetworks(probe);
        return probe.candidates[0].snapshot.networks;
    }

    function networks() internal pure returns (SupportedNetwork[] memory) {
        SupportedNetwork[] memory nets = LibRainDeploy.declaredNetworkConfigs(candidateNetworks());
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

    function deployOnChain() external {
        DeployDeclaration memory declared = declaration();
        deployLocallyOnChain(declared, LibRainDeployDeclaration.emptyIndex(), vm, authoriserSuite(declared));
    }

    function assertAdminSeated(address admin) internal view {
        StoxOffchainAssetReceiptVaultAuthorizerV1 authoriser =
            StoxOffchainAssetReceiptVaultAuthorizerV1(LibAuthoriserClone.cloneDeployedAddress());
        bytes32[7] memory admins = adminRoles();
        for (uint256 i = 0; i < admins.length; i++) {
            assertTrue(authoriser.hasRole(admins[i], admin), "admin role");
        }
    }

    function testAuthoriserSuiteDeclaresTheCloneOnEveryCandidateNetwork() external view {
        DeployDeclaration memory declared = declaration();
        DeploySuite memory suite = authoriserSuite(declared);
        assertEq(suite.networks, candidateNetworks(), "networks");
        assertEq(suite.storedDeployedAddress, LibAuthoriserClone.cloneDeployedAddress(), "stored address");
        SupportedNetwork[] memory nets = networks();
        for (uint256 i = 0; i < nets.length; i++) {
            assertEq(
                deployedAddress(declared, suite, nets[i].chainId),
                LibAuthoriserClone.cloneDeployedAddress(),
                nets[i].name
            );
        }
    }

    function testAuthoriserSuiteDeploysTheCloneOnEveryCandidateNetwork() external {
        DeployDeclaration memory declared = declaration();
        DeploySuite memory suite = authoriserSuite(declared);
        bindAuthoriserInitialAdmin(LibTimelockInvariants.STOX_GOVERNANCE_TIMELOCK);
        address[] memory deployed = deployLocally(declared, LibRainDeployDeclaration.emptyIndex(), vm, suite);
        SupportedNetwork[] memory nets = networks();
        assertEq(deployed.length, nets.length, "deployed");
        for (uint256 i = 0; i < deployed.length; i++) {
            assertEq(deployed[i], LibAuthoriserClone.cloneDeployedAddress(), nets[i].name);
        }
        assertEq(LibAuthoriserClone.cloneDeployedAddress().code, suite.storedRuntimeCode, "runtime code");
        assertEq(LibAuthoriserClone.cloneDeployedAddress().codehash, suite.storedBytecodeHash, "code hash");
        assertAdminSeated(LibTimelockInvariants.STOX_GOVERNANCE_TIMELOCK);
    }

    /// Base's timelock differs from the other chains', and the clone still lands at one address.
    function testAuthoriserSuiteSeatsEachChainsTimelockAtOneAddress() external {
        bytes memory runtimeCode = authoriserSuite(declaration()).storedRuntimeCode;
        SupportedNetwork[] memory nets = networks();
        for (uint256 i = 0; i < nets.length; i++) {
            uint256 preDeploy = vm.snapshotState();
            vm.chainId(nets[i].chainId);
            address timelock = LibTimelockInvariants.timelockForChainId(nets[i].chainId);
            bindAuthoriserInitialAdmin(timelock);
            this.deployOnChain();
            assertEq(LibAuthoriserClone.cloneDeployedAddress().code, runtimeCode, nets[i].name);
            assertAdminSeated(timelock);
            vm.revertToState(preDeploy);
        }
    }

    /// A binding of the name under any other authority leaves it unbound under the root, so it names no admin.
    function testFuzzAuthoriserSuiteRefusesWhileTheInitialAdminIsUnboundUnderTheRoot(
        uint64 chainId,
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
        this.deployOnChain();
    }

    function testFuzzAuthoriserSuiteAddressIsTheSameWhateverTheChainAndAdmin(uint64 chainId, address admin) external {
        vm.assume(admin != address(0));
        vm.chainId(chainId);
        bindAuthoriserInitialAdmin(admin);
        DeployDeclaration memory declared = declaration();
        DeploySuite memory suite = authoriserSuite(declared);
        assertEq(
            deployedAddress(declared, suite, chainId), LibAuthoriserClone.cloneDeployedAddress(), "declared address"
        );
        this.deployOnChain();
        assertEq(LibAuthoriserClone.cloneDeployedAddress().code, suite.storedRuntimeCode, "runtime code");
        assertAdminSeated(admin);
    }
}
