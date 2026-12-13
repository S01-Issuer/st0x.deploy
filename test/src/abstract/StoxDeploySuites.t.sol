// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.59/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.59/src/lib/LibRainDeploy.sol";
import {
    DEPLOYED_ADDRESS as TOFU_DECIMALS_ADDRESS,
    BYTECODE_HASH as TOFU_DECIMALS_CODEHASH
} from "rain-tofu-erc20-decimals-deploy-0.1.10/src/generated/0_1_0/TOFUTokenDecimals.sol";

import {LibTOFUTokenDecimals} from "rain-tofu-erc20-decimals-0.1.5/src/lib/LibTOFUTokenDecimals.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {LibAuthoriserInvariants} from "../../../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {BuildSuitesHarness} from "../../script/BuildSuitesHarness.sol";

contract StoxDeploySuitesTest is Test, StoxDeploySuites {
    BuildSuitesHarness internal build;

    function setUp() external {
        build = new BuildSuitesHarness();
    }

    function testTofuPinIsTheDeploymentSourceReaches() external pure {
        assertEq(TOFU_DECIMALS_ADDRESS, address(LibTOFUTokenDecimals.TOFU_DECIMALS_DEPLOYMENT));
        assertEq(TOFU_DECIMALS_CODEHASH, LibTOFUTokenDecimals.TOFU_DECIMALS_EXPECTED_CODE_HASH);
    }

    function testDeclarationNetworksAreTheDeploymentNetworks() external view {
        DeployDeclaration memory declared = declaration();
        assertEq(declared.networks, LibStoxDeployNetworks.deploymentNetworks(), "networks");
        assertEq(declared.deployNetworks, LibStoxDeployNetworks.deploymentNetworks(), "deploy networks");
    }

    /// @notice The US authoriser clone deploys to 0G's pinned US authoriser:
    /// the open-salt clone `LibUsAuthoriserClone` derives over the 0G Safe.
    function testUsAuthoriserCloneDeploysToTheZerogPin() external {
        DeployDeclaration memory declared = declaration();
        DeploySuite memory clone = build.candidateSuite(US_AUTHORISER);
        assertEq(
            deployedAddress(declared, clone, LibSafeInvariants.ZEROG_CHAIN_ID),
            LibAuthoriserInvariants.authoriserForChainId(LibSafeInvariants.ZEROG_CHAIN_ID)
        );
    }

    function testEuAuthoriserCloneDeploysToThePinnedCloneOnEveryNetwork() external {
        DeployDeclaration memory declared = declaration();
        DeploySuite memory clone = build.candidateSuite(EU_AUTHORISER);
        SupportedNetwork[] memory networks =
            LibRainDeploy.declaredNetworkConfigs(LibStoxDeployNetworks.deploymentNetworks());
        for (uint256 i = 0; i < networks.length; i++) {
            assertEq(
                deployedAddress(declared, clone, networks[i].chainId),
                LibAuthoriserInvariants.euAuthoriserForChainId(networks[i].chainId),
                networks[i].name
            );
        }
    }
}
