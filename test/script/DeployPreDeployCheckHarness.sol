// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

<<<<<<< HEAD
import {
    DeployDeclaration,
    DeploySuite,
    UnknownDeploymentSuite
} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.56/src/lib/LibRainDeployDeclaration.sol";
import {REGISTRY_BEACON_PROXY_MECHANISM} from "rain-factory-0.2.33/src/lib/LibRainDeployCloneMechanism.sol";
=======
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.56/src/lib/LibRainDeployDeclaration.sol";
>>>>>>> origin/main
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

<<<<<<< HEAD
    function governanceTimelockSuite() external view returns (DeploySuite memory) {
        return suiteByName(declaration(), GOVERNANCE_TIMELOCK);
    }

    function orchestratorProxySuite() external view returns (DeploySuite memory) {
        return suiteByName(declaration(), ORCHESTRATOR_PROXY);
    }

    function authoriserSuite() external view returns (DeploySuite memory) {
        return suiteByName(declaration(), AUTHORISER);
    }

    function deployAuthoriserCloneOnChain() external {
        DeployDeclaration memory declared = declaration();
        deployLocallyOnChain(declared, LibRainDeployDeclaration.emptyIndex(), vm, suiteByName(declared, AUTHORISER));
    }

    /// @dev Every registry beacon proxy suite's key and its deploy step data on `chainId`.
    function registryBeaconProxyStepData(uint256 chainId) external view returns (string[] memory, bytes[] memory) {
        DeployDeclaration memory declared = declaration();
        DeploySuite[] memory all = allSuites(declared);
        uint256 count = 0;
        for (uint256 i = 0; i < all.length; i++) {
            if (mechanismIdOf(all[i]) == REGISTRY_BEACON_PROXY_MECHANISM) count++;
        }
        string[] memory names = new string[](count);
        bytes[] memory data = new bytes[](count);
        count = 0;
        for (uint256 i = 0; i < all.length; i++) {
            if (mechanismIdOf(all[i]) != REGISTRY_BEACON_PROXY_MECHANISM) continue;
            names[count] = all[i].suite;
            data[count] = deployStepData(declared, all[i], chainId);
            count++;
        }
        return (names, data);
    }

    function declaredTokenSuites(TokenConfig[] memory configs) external view returns (DeploySuite[] memory) {
        return declaredSuites(configs, "");
    }

    function declaredWrapperSuites(TokenConfig[] memory configs) external view returns (DeploySuite[] memory) {
        return declaredSuites(configs, WRAPPER_SUFFIX);
    }

    function declaredSuites(TokenConfig[] memory configs, string memory suffix)
        internal
        view
        returns (DeploySuite[] memory)
    {
        DeployDeclaration memory declared = declaration();
        DeploySuite[] memory all = allSuites(declared);
        DeploySuite[] memory suites = new DeploySuite[](configs.length);
        for (uint256 i = 0; i < configs.length; i++) {
            string memory name = string.concat(tokenSuiteName(configs[i]), suffix);
            uint256 index = suiteIndex(all, name);
            if (index == all.length) {
                revert UnknownDeploymentSuite(name, suiteNames(declared));
=======
    /// Every released suite whose key names `name`, whatever its tag.
    function taggedSuites(string memory name) public view returns (DeploySuite[] memory) {
        DeploySuite[] memory released = declaration().released;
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
        DeploySuite[][] memory perName = new DeploySuite[][](names.length);
        uint256 length = 0;
        for (uint256 i = 0; i < names.length; i++) {
            perName[i] = taggedSuites(names[i]);
            length += perName[i].length;
        }
        DeploySuite[] memory suites = new DeploySuite[](length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < names.length; i++) {
            for (uint256 j = 0; j < perName[i].length; j++) {
                suites[cursor++] = perName[i][j];
>>>>>>> origin/main
            }
        }
        return suites;
    }

    function deployAuthoriserCloneOnChain(DeploySuite memory suite) external {
        deployLocallyOnChain(declaration(), LibRainDeployDeclaration.emptyIndex(), vm, suite);
    }

    function checkedSuiteNames(TokenConfig[] memory configs) external pure returns (string[] memory) {
        uint256 head = 3;
        string[] memory names = new string[](head + 2 * configs.length);
        names[0] = GOVERNANCE_TIMELOCK;
        names[1] = ORCHESTRATOR_PROXY;
        names[2] = AUTHORISER;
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
        DeployDeclaration memory declared = declaration();
        narrowToSuite(declared, suite);
        return LibRainDeploy.declaredNetworkConfigs(declared.deployNetworks);
    }

    function exposedPreDeployCheck(DeploySuite memory suite, SupportedNetwork memory network) external view {
        DeployDeclaration memory unread;
        preDeployCheck(unread, suite, network);
    }
}
