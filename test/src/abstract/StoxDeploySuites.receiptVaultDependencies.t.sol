// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeploySuite} from "rain-deploy-0.1.59/src/abstract/RainDeploySuitesBase.sol";
import {NetworkDependency} from "rain-deploy-0.1.59/src/lib/LibRainDeploy.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "rain-deploy-0.1.59/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    RUNTIME_CODE as CLONE_FACTORY_V8_RUNTIME_CODE
} from "rain-factory-deploy-0.2.25/src/generated/0_2_5/CloneFactory.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {LibProdDeployV4 as V4} from "../../../src/generated/LibProdDeployV4.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {BuildSuitesHarness} from "../../script/BuildSuitesHarness.sol";

/// @title StoxDeploySuitesReceiptVaultDependenciesTest
/// @notice The receipt vault candidate depends on the facet, registry and V8 clone factory on every deployment network.
contract StoxDeploySuitesReceiptVaultDependenciesTest is Test, StoxDeploySuites {
    BuildSuitesHarness internal build;

    function setUp() external {
        build = new BuildSuitesHarness();
    }

    function testReceiptVaultCandidateDependsOnTheFacetRegistryAndV8Factory() external {
        DeploySuite memory suite = build.candidateSuite(RECEIPT_VAULT);
        NetworkDependency[] memory deps = suite.dependencies;
        string[] memory networks = LibStoxDeployNetworks.deploymentNetworks();
        assertTrue(networks.length > 0, "networks");
        assertEq(deps.length, 3, "dependencies");
        for (uint256 j = 0; j < 3; j++) {
            assertEq(deps[j].networks, networks, "networks");
        }
        assertEq(deps[0].dependency.deployedAddress, V4.STOX_CORPORATE_ACTIONS_FACET_CANDIDATE);
        assertEq(deps[0].dependency.runtimeCode, V4.STOX_CORPORATE_ACTIONS_FACET_RUNTIME_CODE_CANDIDATE);
        assertEq(deps[1].dependency.deployedAddress, CONFIG_REGISTRY_ADDRESS);
        assertEq(deps[1].dependency.runtimeCode, CONFIG_REGISTRY_RUNTIME_CODE);
        assertEq(deps[2].dependency.deployedAddress, CLONE_FACTORY_V8_ADDRESS);
        assertEq(deps[2].dependency.runtimeCode, CLONE_FACTORY_V8_RUNTIME_CODE);
    }
}
