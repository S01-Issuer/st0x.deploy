// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {SupportedNetwork} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibReleasedSuites} from "../../src/generated/LibReleasedSuites.sol";
import {DeploySuite} from "rain-deploy-0.1.57/src/abstract/RainDeploySuitesBase.sol";
import {DeployPreDeployCheckHarness} from "./DeployPreDeployCheckHarness.sol";

/// @title DeployZerogNetworksTest
/// @notice Every release runs on every deployment network, 0G included.
contract DeployZerogNetworksTest is Test {
    DeployPreDeployCheckHarness internal harness;

    function setUp() public {
        harness = new DeployPreDeployCheckHarness();
    }

    function onZerog(SupportedNetwork[] memory networks) internal pure returns (bool) {
        for (uint256 i = 0; i < networks.length; i++) {
            if (networks[i].chainId == LibSafeInvariants.ZEROG_CHAIN_ID) return true;
        }
        return false;
    }

    /// @dev `networks` is exactly `expected`, in order.
    function assertNetworks(SupportedNetwork[] memory networks, string[] memory expected, string memory suite)
        internal
        pure
    {
        assertEq(networks.length, expected.length, suite);
        for (uint256 i = 0; i < networks.length; i++) {
            assertEq(networks[i].name, expected[i], suite);
        }
    }

    function assertEveryNetwork(SupportedNetwork[] memory networks, string memory suite) internal pure {
        assertNetworks(networks, LibStoxDeployNetworks.deploymentNetworks(), suite);
        assertTrue(onZerog(networks), suite);
    }

    function assertRunsOnEveryNetwork(string memory suite) internal view {
        assertEveryNetwork(harness.deployNetworkConfigsFor(suite), suite);
    }

    /// @notice `declaration()` itself narrows a run to the networks of the release
    /// it deploys, and an unknown suite to every network.
    function testDeclarationNarrowsToTheRequestedSuite() external {
        harness.setRequestedSuite("stox-offchain-asset-receipt-vault-payment-mint-authorizer@0_1_1");
        assertEveryNetwork(harness.deployNetworkConfigs(), "payment-mint authoriser release");

        harness.setRequestedSuite("stox-orchestrator-beacon-set-deployer@0_1_30");
        assertEveryNetwork(harness.deployNetworkConfigs(), "orchestrator beacon-set deployer release");

        harness.setRequestedSuite("not-a-suite");
        assertEveryNetwork(harness.deployNetworkConfigs(), "not-a-suite");
    }

    /// @notice With no suite named, a run's networks are every deployment network.
    function testNoSuiteRunsOnEveryDeploymentNetwork() external view {
        assertEq(harness.deployNetworkConfigs().length, LibStoxDeployNetworks.deploymentNetworks().length);
        assertEq(harness.deployNetworkConfigsFor("").length, LibStoxDeployNetworks.deploymentNetworks().length);
    }

    /// @notice Every frozen release runs on every deployment network, 0G
    /// included.
    function testEveryReleaseRunsOnEveryNetwork() external view {
        DeploySuite[] memory released = LibReleasedSuites.releasedSuites(LibStoxDeployNetworks.deploymentNetworks());
        assertEq(released.length, 60, "every release");
        for (uint256 i = 0; i < released.length; i++) {
            assertRunsOnEveryNetwork(released[i].suite);
        }
    }

    /// @notice The releases by name, so a dropped or renamed release fails
    /// here rather than leaving the loop above vacuous.
    function testTheNamedReleasesRunOnEveryNetwork() external view {
        string[60] memory releases = [
            "stox-corporate-actions-facet@0_1_1",
            "stox-receipt@0_1_1",
            "stox-receipt-vault@0_1_1",
            "stox-wrapped-token-vault@0_1_1",
            "stox-wrapped-token-vault-beacon@0_1_1",
            "stox-wrapped-token-vault-beacon-set-deployer@0_1_1",
            "stox-offchain-asset-receipt-vault-beacon-set-deployer@0_1_1",
            "stox-unified-deployer@0_1_1",
            "stox-offchain-asset-receipt-vault-authorizer@0_1_1",
            "stox-offchain-asset-receipt-vault-payment-mint-authorizer@0_1_1",
            "stox-corporate-actions-facet@0_1_30",
            "stox-receipt@0_1_30",
            "stox-receipt-vault@0_1_30",
            "stox-offchain-asset-receipt-vault-beacon-set-deployer@0_1_30",
            "stox-orchestrator@0_1_30",
            "stox-orchestrator-beacon-set-deployer@0_1_30",
            "stox-receipt@0_1_31",
            "stox-receipt-vault@0_1_31",
            "stox-wrapped-token-vault@0_1_31",
            "stox-wrapped-token-vault-beacon@0_1_31",
            "stox-offchain-asset-receipt-vault-authorizer@0_1_31",
            "stox-offchain-asset-receipt-vault-payment-mint-authorizer@0_1_31",
            "stox-corporate-actions-facet@0_1_31",
            "stox-orchestrator@0_1_31",
            "stox-attest-sub-parser@0_1_31",
            "stox-governance-timelock@0_1_31",
            "stox-receipt-beacon@0_1_31",
            "stox-receipt-vault-beacon@0_1_31",
            "stox-orchestrator-beacon@0_1_31",
            "stox-receipt@0_1_32",
            "stox-receipt-vault@0_1_32",
            "stox-wrapped-token-vault@0_1_32",
            "stox-wrapped-token-vault-beacon@0_1_32",
            "stox-offchain-asset-receipt-vault-authorizer@0_1_32",
            "stox-offchain-asset-receipt-vault-payment-mint-authorizer@0_1_32",
            "stox-corporate-actions-facet@0_1_32",
            "stox-orchestrator@0_1_32",
            "stox-attest-sub-parser@0_1_32",
            "stox-governance-timelock@0_1_32",
            "stox-receipt-beacon@0_1_32",
            "stox-receipt-vault-beacon@0_1_32",
            "stox-orchestrator-beacon@0_1_32",
            "stox-attest-sub-parser@0_1_33",
            "stox-authoriser@0_1_33",
            "stox-corporate-actions-facet@0_1_33",
            "stox-eu-assets-authoriser@0_1_33",
            "stox-governance-timelock@0_1_33",
            "stox-offchain-asset-receipt-vault-authorizer@0_1_33",
            "stox-offchain-asset-receipt-vault-payment-mint-authorizer@0_1_33",
            "stox-orchestrator@0_1_33",
            "stox-orchestrator-beacon@0_1_33",
            "stox-receipt@0_1_33",
            "stox-receipt-beacon@0_1_33",
            "stox-receipt-vault@0_1_33",
            "stox-receipt-vault-beacon@0_1_33",
            "stox-underlying-snapshot-root@0_1_33",
            "stox-underlying-snapshot-shard-a@0_1_33",
            "stox-us-assets-authoriser@0_1_33",
            "stox-wrapped-token-vault@0_1_33",
            "stox-wrapped-token-vault-beacon@0_1_33"
        ];
        for (uint256 i = 0; i < releases.length; i++) {
            assertRunsOnEveryNetwork(releases[i]);
        }
    }
}
