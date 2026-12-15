// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {DeploySuite} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration, LocalDeployContext} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployCloneMechanism} from "rain-factory-0.2.39/src/lib/LibRainDeployCloneMechanism.sol";
import {RegistryBeaconProxyDeploy} from "rain-factory-0.2.39/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {Build} from "../../script/Build.sol";
import {TokenConfig} from "../../src/lib/LibProdTokenConfig.sol";

/// @title BuildSuitesHarness
/// @notice The suites `Build` builds from current source, on the declared networks, by key.
abstract contract BuildSuitesHarness is Build {
    function candidateZoltuSuites() internal view returns (DeploySuite[] memory) {
        DeploySuite[] memory suites = zoltuSuites();
        string[] memory networks = declaration().networks;
        for (uint256 i = 0; i < suites.length; i++) {
            suites[i].networks = networks;
        }
        return suites;
    }

    function candidateFactorySuites() internal view returns (DeploySuite[] memory) {
        return factorySuites(declaration());
    }

    function candidateSuite(string memory key) internal view returns (DeploySuite memory) {
        DeploySuite[] memory zoltus = candidateZoltuSuites();
        uint256 index = suiteIndex(zoltus, key);
        if (index < zoltus.length) return zoltus[index];
        DeploySuite[] memory factory = candidateFactorySuites();
        index = suiteIndex(factory, key);
        require(index < factory.length, string.concat("no candidate suite: ", key));
        return factory[index];
    }

    function authoriserSuite() internal view returns (DeploySuite memory) {
        return candidateSuite(AUTHORISER);
    }

    function candidateTokenSuites(TokenConfig[] memory configs) internal view returns (DeploySuite[] memory) {
        return registryBeaconProxySuites(tokenSuites(configs));
    }

    function candidateWrapperSuites(TokenConfig[] memory configs) internal view returns (DeploySuite[] memory) {
        return registryBeaconProxySuites(wrapperSuites(configs));
    }

    function candidateUnderlyingSnapshotRootSuite() internal pure returns (DeploySuite memory) {
        return underlyingSnapshotRootSuite();
    }

    function candidateUnderlyingSnapshotShardSuites() internal pure returns (DeploySuite[] memory) {
        return underlyingSnapshotShardSuites();
    }

    function underlyingSnapshotShardSuiteKey(uint256 index) internal pure returns (string memory) {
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

    /// `suite` deployed on the current chain as `network`'s local deploy does.
    function deployCandidateOnChain(string memory network, DeploySuite memory suite) internal {
        deployLocallyOnChain(
            LocalDeployContext({
                d: declaration(), index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: network
            }),
            suite
        );
    }
}
