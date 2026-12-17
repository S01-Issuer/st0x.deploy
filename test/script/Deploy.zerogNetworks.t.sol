// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {SupportedNetwork} from "rain-deploy-0.1.61/src/lib/LibRainDeploy.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibReleasedSuites} from "../../src/generated/LibReleasedSuites.sol";
import {DeploySuite} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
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
        assertEq(released.length, 183, "every release");
        for (uint256 i = 0; i < released.length; i++) {
            assertRunsOnEveryNetwork(released[i].suite);
        }
    }

    /// @notice The releases by name, so a dropped or renamed release fails
    /// here rather than leaving the loop above vacuous.
    function testTheNamedReleasesRunOnEveryNetwork() external view {
        string[324] memory releases = [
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
            "stox-attest-sub-parser@0_1_34",
            "stox-authoriser@0_1_34",
            "stox-corporate-actions-facet@0_1_34",
            "stox-eu-assets-authoriser@0_1_34",
            "stox-governance-timelock@0_1_34",
            "stox-offchain-asset-receipt-vault-authorizer@0_1_34",
            "stox-offchain-asset-receipt-vault-payment-mint-authorizer@0_1_34",
            "stox-orchestrator@0_1_34",
            "stox-orchestrator-beacon@0_1_34",
            "stox-orchestrator-proxy@0_1_34",
            "stox-receipt@0_1_34",
            "stox-receipt-beacon@0_1_34",
            "stox-receipt-vault@0_1_34",
            "stox-receipt-vault-beacon@0_1_34",
            "stox-token-taapl@0_1_34",
            "stox-token-taapl-wrapper@0_1_34",
            "stox-token-tamat@0_1_34",
            "stox-token-tamat-wrapper@0_1_34",
            "stox-token-tamd@0_1_34",
            "stox-token-tamd-wrapper@0_1_34",
            "stox-token-tamzn@0_1_34",
            "stox-token-tamzn-wrapper@0_1_34",
            "stox-token-tarkk@0_1_34",
            "stox-token-tarkk-wrapper@0_1_34",
            "stox-token-tasml@0_1_34",
            "stox-token-tasml-wrapper@0_1_34",
            "stox-token-tavgo@0_1_34",
            "stox-token-tavgo-wrapper@0_1_34",
            "stox-token-tbaba@0_1_34",
            "stox-token-tbaba-wrapper@0_1_34",
            "stox-token-tbird@0_1_34",
            "stox-token-tbird-wrapper@0_1_34",
            "stox-token-tbmnr@0_1_34",
            "stox-token-tbmnr-wrapper@0_1_34",
            "stox-token-tcbrs@0_1_34",
            "stox-token-tcbrs-wrapper@0_1_34",
            "stox-token-tceg@0_1_34",
            "stox-token-tceg-wrapper@0_1_34",
            "stox-token-tcoin@0_1_34",
            "stox-token-tcoin-wrapper@0_1_34",
            "stox-token-tcrcl@0_1_34",
            "stox-token-tcrcl-wrapper@0_1_34",
            "stox-token-tdis@0_1_34",
            "stox-token-tdis-wrapper@0_1_34",
            "stox-token-tdnut@0_1_34",
            "stox-token-tdnut-wrapper@0_1_34",
            "stox-token-tdram@0_1_34",
            "stox-token-tdram-wrapper@0_1_34",
            "stox-token-teutest@0_1_34",
            "stox-token-teutest-wrapper@0_1_34",
            "stox-token-tfgi@0_1_34",
            "stox-token-tfgi-wrapper@0_1_34",
            "stox-token-tftf@0_1_34",
            "stox-token-tftf-wrapper@0_1_34",
            "stox-token-tgoogl@0_1_34",
            "stox-token-tgoogl-wrapper@0_1_34",
            "stox-token-tgrnd@0_1_34",
            "stox-token-tgrnd-wrapper@0_1_34",
            "stox-token-thood@0_1_34",
            "stox-token-thood-wrapper@0_1_34",
            "stox-token-tiau@0_1_34",
            "stox-token-tiau-wrapper@0_1_34",
            "stox-token-tibhg@0_1_34",
            "stox-token-tibhg-wrapper@0_1_34",
            "stox-token-tifx@0_1_34",
            "stox-token-tifx-wrapper@0_1_34",
            "stox-token-tintc@0_1_34",
            "stox-token-tintc-wrapper@0_1_34",
            "stox-token-tlly@0_1_34",
            "stox-token-tlly-wrapper@0_1_34",
            "stox-token-tlrcx@0_1_34",
            "stox-token-tlrcx-wrapper@0_1_34",
            "stox-token-tmc@0_1_34",
            "stox-token-tmcd@0_1_34",
            "stox-token-tmcd-wrapper@0_1_34",
            "stox-token-tmc-wrapper@0_1_34",
            "stox-token-tmsft@0_1_34",
            "stox-token-tmsft-wrapper@0_1_34",
            "stox-token-tmstr@0_1_34",
            "stox-token-tmstr-wrapper@0_1_34",
            "stox-token-tmu@0_1_34",
            "stox-token-tmu-wrapper@0_1_34",
            "stox-token-tnke@0_1_34",
            "stox-token-tnke-wrapper@0_1_34",
            "stox-token-tnvda@0_1_34",
            "stox-token-tnvda-wrapper@0_1_34",
            "stox-token-torcl@0_1_34",
            "stox-token-torcl-wrapper@0_1_34",
            "stox-token-tplby@0_1_34",
            "stox-token-tplby-wrapper@0_1_34",
            "stox-token-tpplt@0_1_34",
            "stox-token-tpplt-wrapper@0_1_34",
            "stox-token-tpty@0_1_34",
            "stox-token-tpty-wrapper@0_1_34",
            "stox-token-tqqqm@0_1_34",
            "stox-token-tqqqm-wrapper@0_1_34",
            "stox-token-trklb@0_1_34",
            "stox-token-trklb-wrapper@0_1_34",
            "stox-token-tsgov@0_1_34",
            "stox-token-tsgov-wrapper@0_1_34",
            "stox-token-tsivr@0_1_34",
            "stox-token-tsivr-wrapper@0_1_34",
            "stox-token-tskhy@0_1_34",
            "stox-token-tskhy-wrapper@0_1_34",
            "stox-token-tsmci@0_1_34",
            "stox-token-tsmci-wrapper@0_1_34",
            "stox-token-tsnes@0_1_34",
            "stox-token-tsnes-wrapper@0_1_34",
            "stox-token-tsoi@0_1_34",
            "stox-token-tsoi-wrapper@0_1_34",
            "stox-token-tspcx@0_1_34",
            "stox-token-tspcx-wrapper@0_1_34",
            "stox-token-tspy@0_1_34",
            "stox-token-tspym@0_1_34",
            "stox-token-tspym-wrapper@0_1_34",
            "stox-token-tspy-wrapper@0_1_34",
            "stox-token-ttpro@0_1_34",
            "stox-token-ttpro-wrapper@0_1_34",
            "stox-token-ttqqq@0_1_34",
            "stox-token-ttqqq-wrapper@0_1_34",
            "stox-token-ttr@0_1_34",
            "stox-token-ttr-wrapper@0_1_34",
            "stox-token-ttsla@0_1_34",
            "stox-token-ttsla-wrapper@0_1_34",
            "stox-token-ttsm@0_1_34",
            "stox-token-ttsm-wrapper@0_1_34",
            "stox-token-tttwo@0_1_34",
            "stox-token-tttwo-wrapper@0_1_34",
            "stox-token-tustest@0_1_34",
            "stox-token-tustest-wrapper@0_1_34",
            "stox-token-tvwo@0_1_34",
            "stox-token-tvwo-wrapper@0_1_34",
            "stox-token-twen@0_1_34",
            "stox-token-twen-wrapper@0_1_34",
            "stox-token-twmt@0_1_34",
            "stox-token-twmt-wrapper@0_1_34",
            "stox-underlying-snapshot-root@0_1_34",
            "stox-underlying-snapshot-shard-a@0_1_34",
            "stox-us-assets-authoriser@0_1_34",
            "stox-wrapped-token-vault@0_1_34",
            "stox-wrapped-token-vault-beacon@0_1_34",
            "stox-attest-sub-parser@0_1_35",
            "stox-authoriser@0_1_35",
            "stox-corporate-actions-facet@0_1_35",
            "stox-eu-assets-authoriser@0_1_35",
            "stox-governance-timelock@0_1_35",
            "stox-offchain-asset-receipt-vault-authorizer@0_1_35",
            "stox-offchain-asset-receipt-vault-payment-mint-authorizer@0_1_35",
            "stox-orchestrator@0_1_35",
            "stox-orchestrator-beacon@0_1_35",
            "stox-orchestrator-proxy@0_1_35",
            "stox-receipt@0_1_35",
            "stox-receipt-beacon@0_1_35",
            "stox-receipt-vault@0_1_35",
            "stox-receipt-vault-beacon@0_1_35",
            "stox-token-taapl@0_1_35",
            "stox-token-taapl-wrapper@0_1_35",
            "stox-token-tamat@0_1_35",
            "stox-token-tamat-wrapper@0_1_35",
            "stox-token-tamd@0_1_35",
            "stox-token-tamd-wrapper@0_1_35",
            "stox-token-tamzn@0_1_35",
            "stox-token-tamzn-wrapper@0_1_35",
            "stox-token-tarkk@0_1_35",
            "stox-token-tarkk-wrapper@0_1_35",
            "stox-token-tasml@0_1_35",
            "stox-token-tasml-wrapper@0_1_35",
            "stox-token-tavgo@0_1_35",
            "stox-token-tavgo-wrapper@0_1_35",
            "stox-token-tbaba@0_1_35",
            "stox-token-tbaba-wrapper@0_1_35",
            "stox-token-tbird@0_1_35",
            "stox-token-tbird-wrapper@0_1_35",
            "stox-token-tbmnr@0_1_35",
            "stox-token-tbmnr-wrapper@0_1_35",
            "stox-token-tcbrs@0_1_35",
            "stox-token-tcbrs-wrapper@0_1_35",
            "stox-token-tceg@0_1_35",
            "stox-token-tceg-wrapper@0_1_35",
            "stox-token-tcoin@0_1_35",
            "stox-token-tcoin-wrapper@0_1_35",
            "stox-token-tcrcl@0_1_35",
            "stox-token-tcrcl-wrapper@0_1_35",
            "stox-token-tdis@0_1_35",
            "stox-token-tdis-wrapper@0_1_35",
            "stox-token-tdnut@0_1_35",
            "stox-token-tdnut-wrapper@0_1_35",
            "stox-token-tdram@0_1_35",
            "stox-token-tdram-wrapper@0_1_35",
            "stox-token-teutest@0_1_35",
            "stox-token-teutest-wrapper@0_1_35",
            "stox-token-tfgi@0_1_35",
            "stox-token-tfgi-wrapper@0_1_35",
            "stox-token-tftf@0_1_35",
            "stox-token-tftf-wrapper@0_1_35",
            "stox-token-tgoogl@0_1_35",
            "stox-token-tgoogl-wrapper@0_1_35",
            "stox-token-tgrnd@0_1_35",
            "stox-token-tgrnd-wrapper@0_1_35",
            "stox-token-thood@0_1_35",
            "stox-token-thood-wrapper@0_1_35",
            "stox-token-tiau@0_1_35",
            "stox-token-tiau-wrapper@0_1_35",
            "stox-token-tibhg@0_1_35",
            "stox-token-tibhg-wrapper@0_1_35",
            "stox-token-tifx@0_1_35",
            "stox-token-tifx-wrapper@0_1_35",
            "stox-token-tintc@0_1_35",
            "stox-token-tintc-wrapper@0_1_35",
            "stox-token-tlly@0_1_35",
            "stox-token-tlly-wrapper@0_1_35",
            "stox-token-tlrcx@0_1_35",
            "stox-token-tlrcx-wrapper@0_1_35",
            "stox-token-tmc@0_1_35",
            "stox-token-tmcd@0_1_35",
            "stox-token-tmcd-wrapper@0_1_35",
            "stox-token-tmc-wrapper@0_1_35",
            "stox-token-tmsft@0_1_35",
            "stox-token-tmsft-wrapper@0_1_35",
            "stox-token-tmstr@0_1_35",
            "stox-token-tmstr-wrapper@0_1_35",
            "stox-token-tmu@0_1_35",
            "stox-token-tmu-wrapper@0_1_35",
            "stox-token-tnke@0_1_35",
            "stox-token-tnke-wrapper@0_1_35",
            "stox-token-tnvda@0_1_35",
            "stox-token-tnvda-wrapper@0_1_35",
            "stox-token-torcl@0_1_35",
            "stox-token-torcl-wrapper@0_1_35",
            "stox-token-tplby@0_1_35",
            "stox-token-tplby-wrapper@0_1_35",
            "stox-token-tpplt@0_1_35",
            "stox-token-tpplt-wrapper@0_1_35",
            "stox-token-tpty@0_1_35",
            "stox-token-tpty-wrapper@0_1_35",
            "stox-token-tqqqm@0_1_35",
            "stox-token-tqqqm-wrapper@0_1_35",
            "stox-token-trklb@0_1_35",
            "stox-token-trklb-wrapper@0_1_35",
            "stox-token-tsgov@0_1_35",
            "stox-token-tsgov-wrapper@0_1_35",
            "stox-token-tsivr@0_1_35",
            "stox-token-tsivr-wrapper@0_1_35",
            "stox-token-tskhy@0_1_35",
            "stox-token-tskhy-wrapper@0_1_35",
            "stox-token-tsmci@0_1_35",
            "stox-token-tsmci-wrapper@0_1_35",
            "stox-token-tsnes@0_1_35",
            "stox-token-tsnes-wrapper@0_1_35",
            "stox-token-tsoi@0_1_35",
            "stox-token-tsoi-wrapper@0_1_35",
            "stox-token-tspcx@0_1_35",
            "stox-token-tspcx-wrapper@0_1_35",
            "stox-token-tspy@0_1_35",
            "stox-token-tspym@0_1_35",
            "stox-token-tspym-wrapper@0_1_35",
            "stox-token-tspy-wrapper@0_1_35",
            "stox-token-ttpro@0_1_35",
            "stox-token-ttpro-wrapper@0_1_35",
            "stox-token-ttqqq@0_1_35",
            "stox-token-ttqqq-wrapper@0_1_35",
            "stox-token-ttr@0_1_35",
            "stox-token-ttr-wrapper@0_1_35",
            "stox-token-ttsla@0_1_35",
            "stox-token-ttsla-wrapper@0_1_35",
            "stox-token-ttsm@0_1_35",
            "stox-token-ttsm-wrapper@0_1_35",
            "stox-token-tttwo@0_1_35",
            "stox-token-tttwo-wrapper@0_1_35",
            "stox-token-tustest@0_1_35",
            "stox-token-tustest-wrapper@0_1_35",
            "stox-token-tvwo@0_1_35",
            "stox-token-tvwo-wrapper@0_1_35",
            "stox-token-twen@0_1_35",
            "stox-token-twen-wrapper@0_1_35",
            "stox-token-twmt@0_1_35",
            "stox-token-twmt-wrapper@0_1_35",
            "stox-underlying-snapshot-root@0_1_35",
            "stox-underlying-snapshot-shard-a@0_1_35",
            "stox-us-assets-authoriser@0_1_35",
            "stox-wrapped-token-vault@0_1_35",
            "stox-wrapped-token-vault-beacon@0_1_35"
        ];
        for (uint256 i = 0; i < releases.length; i++) {
            assertRunsOnEveryNetwork(releases[i]);
        }
    }
}
