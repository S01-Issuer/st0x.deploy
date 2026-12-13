// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.59/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.59/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration, LocalDeployContext} from "rain-deploy-0.1.59/src/lib/LibRainDeployDeclaration.sol";
import {Deploy} from "../../script/Deploy.sol";
import {TokenConfig} from "../../src/lib/LibProdTokenConfig.sol";

contract DeployPreDeployCheckHarness is Deploy {
    /// @dev The run's suite. `vm.setEnv` is process-wide, so the harness does
    /// not read `DEPLOYMENT_SUITE` unless a test asks it to: a test running in
    /// parallel that sets it cannot reach another test's declaration.
    string internal sRequestedSuite;
    bool internal sRequestedSuiteFromEnv;

    function setRequestedSuite(string memory suite) external {
        sRequestedSuite = suite;
    }

    /// @dev From now on the run's suite is `Deploy`'s own `DEPLOYMENT_SUITE` read.
    function readRequestedSuiteFromEnv() external {
        sRequestedSuiteFromEnv = true;
    }

    function requestedSuite() internal view override returns (string memory) {
        return sRequestedSuiteFromEnv ? super.requestedSuite() : sRequestedSuite;
    }

    /// Every released suite whose key names `name`, whatever its tag.
    function taggedSuites(string memory name) public view returns (DeploySuite[] memory) {
        return taggedSuitesOf(declaration().released, name);
    }

    function taggedSuitesOf(DeploySuite[] memory released, string memory name)
        internal
        pure
        returns (DeploySuite[] memory)
    {
        bytes32 hashed = keccak256(bytes(name));
        DeploySuite[] memory tagged = new DeploySuite[](released.length);
        uint256 count = 0;
        for (uint256 i = 0; i < released.length; i++) {
            if (keccak256(bytes(LibRainDeployDeclaration.suiteKeyName(released[i].suite))) == hashed) {
                tagged[count++] = released[i];
            }
        }
        assembly ("memory-safe") {
            mstore(tagged, count)
        }
        return tagged;
    }

    function governanceTimelockSuites() external view returns (DeploySuite[] memory) {
        return taggedSuites(GOVERNANCE_TIMELOCK);
    }

    /// Every release of every beacon suite.
    function beaconSuites() external view returns (DeploySuite[] memory) {
        string[] memory names = beaconOwnerSuites();
        DeploySuite[] memory released = declaration().released;
        DeploySuite[][] memory perName = new DeploySuite[][](names.length);
        uint256 length = 0;
        for (uint256 i = 0; i < names.length; i++) {
            perName[i] = taggedSuitesOf(released, names[i]);
            length += perName[i].length;
        }
        DeploySuite[] memory suites = new DeploySuite[](length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < names.length; i++) {
            for (uint256 j = 0; j < perName[i].length; j++) {
                suites[cursor++] = perName[i][j];
            }
        }
        return suites;
    }

    function deployAuthoriserCloneOnChain(string memory network, DeploySuite memory suite) external {
        deployLocallyOnChain(
            LocalDeployContext({
                d: declaration(), index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: network
            }),
            suite
        );
    }

    function checkedSuiteNames(TokenConfig[] memory configs) external pure returns (string[] memory) {
        string[] memory beacons = beaconOwnerSuites();
        uint256 head = 2 + beacons.length;
        string[] memory names = new string[](head + 2 * configs.length);
        names[0] = GOVERNANCE_TIMELOCK;
        for (uint256 i = 0; i < beacons.length; i++) {
            names[1 + i] = beacons[i];
        }
        names[1 + beacons.length] = AUTHORISER;
        for (uint256 i = 0; i < configs.length; i++) {
            names[head + 2 * i] = tokenSuiteName(configs[i]);
            names[head + 1 + 2 * i] = string.concat(tokenSuiteName(configs[i]), WRAPPER_SUFFIX);
        }
        return names;
    }

    function tokenSuiteName(TokenConfig memory config) internal pure returns (string memory) {
        return string.concat(TOKEN_PREFIX, lowercase(config.symbol));
    }

    function deployNetworkConfigs() external view returns (SupportedNetwork[] memory) {
        return LibRainDeploy.declaredNetworkConfigs(declaration().deployNetworks);
    }

    /// @dev The networks a run that names `suite` deploys to.
    function deployNetworkConfigsFor(string memory suite) external view returns (SupportedNetwork[] memory) {
        string[] memory suites = new string[](1);
        suites[0] = suite;
        return deployNetworkConfigsForEach(suites)[0];
    }

    /// @dev The networks a run that names each of `suites` deploys to, from one declaration.
    function deployNetworkConfigsForEach(string[] memory suites) public view returns (SupportedNetwork[][] memory) {
        DeployDeclaration memory declared = declaration();
        string[] memory unnarrowed = declared.deployNetworks;
        SupportedNetwork[][] memory configs = new SupportedNetwork[][](suites.length);
        for (uint256 i = 0; i < suites.length; i++) {
            declared.deployNetworks = unnarrowed;
            narrowToSuite(declared, suites[i]);
            configs[i] = LibRainDeploy.declaredNetworkConfigs(declared.deployNetworks);
        }
        return configs;
    }

    function exposedPreDeployCheck(DeploySuite memory suite, SupportedNetwork memory network) external view {
        DeployDeclaration memory unread;
        preDeployCheck(unread, suite, network);
    }
}
