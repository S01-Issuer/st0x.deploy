// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.59/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployCloneMechanism} from "rain-factory-0.2.36/src/lib/LibRainDeployCloneMechanism.sol";
import {RegistryBeaconProxyDeploy} from "rain-factory-0.2.36/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {Build} from "../../script/Build.sol";
import {TokenConfig} from "../../src/lib/LibProdTokenConfig.sol";

/// @title BuildSuitesHarness
/// @notice The suites `Build` builds from current source, on the declared networks, by key.
contract BuildSuitesHarness is Build {
    function candidateZoltuSuites() public view returns (DeploySuite[] memory) {
        DeploySuite[] memory suites = zoltuSuites();
        string[] memory networks = declaration().networks;
        for (uint256 i = 0; i < suites.length; i++) {
            suites[i].networks = networks;
        }
        return suites;
    }

    function candidateFactorySuites() public view returns (DeploySuite[] memory) {
        return factorySuites(declaration());
    }

    function candidateSuite(string memory key) external view returns (DeploySuite memory) {
        DeployDeclaration memory d = declaration();
        DeploySuite[] memory zoltus = zoltuSuites();
        uint256 index = suiteIndex(zoltus, key);
        if (index < zoltus.length) {
            zoltus[index].networks = d.networks;
            return zoltus[index];
        }
        DeploySuite[] memory clones = factoryCloneSuites(d);
        index = suiteIndex(clones, key);
        if (index < clones.length) return clones[index];
        if (keccak256(bytes(key)) == keccak256(bytes(ORCHESTRATOR_PROXY))) {
            DeploySuite memory proxy =
                LibRainDeployCloneMechanism.registryBeaconProxySuite(orchestratorProxySuites()[0]);
            proxy.networks = d.networks;
            return proxy;
        }
        DeploySuite[] memory factory = factorySuites(d);
        index = suiteIndex(factory, key);
        require(index < factory.length, string.concat("no candidate suite: ", key));
        return factory[index];
    }

    function authoriserSuite() external view returns (DeploySuite memory) {
        return this.candidateSuite(AUTHORISER);
    }

    function candidateTokenSuites(TokenConfig[] memory configs) external view returns (DeploySuite[] memory) {
        return registryBeaconProxySuites(tokenSuites(configs));
    }

    function candidateWrapperSuites(TokenConfig[] memory configs) external view returns (DeploySuite[] memory) {
        return registryBeaconProxySuites(wrapperSuites(configs));
    }

    function candidateUnderlyingSnapshotRootSuite() external pure returns (DeploySuite memory) {
        return underlyingSnapshotRootSuite();
    }

    function candidateUnderlyingSnapshotShardSuites() external pure returns (DeploySuite[] memory) {
        return underlyingSnapshotShardSuites();
    }

    function underlyingSnapshotShardSuiteKey(uint256 index) external pure returns (string memory) {
        return underlyingSnapshotShardSuite(index);
    }

    function registryBeaconProxySuites(RegistryBeaconProxyDeploy[] memory proxies)
        internal
        view
        returns (DeploySuite[] memory)
    {
        string[] memory networks = declaration().networks;
        DeploySuite[] memory suites = new DeploySuite[](proxies.length);
        for (uint256 i = 0; i < proxies.length; i++) {
            suites[i] = LibRainDeployCloneMechanism.registryBeaconProxySuite(proxies[i]);
            suites[i].networks = networks;
        }
        return suites;
    }
}
