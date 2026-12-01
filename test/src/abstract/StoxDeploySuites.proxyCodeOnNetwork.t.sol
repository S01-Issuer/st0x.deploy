// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeploySuite} from "rain-deploy-0.1.45/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.45/src/lib/LibRainDeploy.sol";
import {REGISTRY_BEACON_PROXY_MECHANISM} from "rain-factory-0.2.23/src/lib/LibRainDeployCloneMechanism.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.23/src/lib/LibRainDeployRegistryBeaconProxy.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";

/// @title StoxDeploySuitesProxyCodeOnNetworkTest
/// @notice On every network a registry beacon proxy suite lists, its entry's proxy runtime code is the code a proxy
/// over that network's beacon gets, as rain-factory simulates it.
contract StoxDeploySuitesProxyCodeOnNetworkTest is Test, StoxDeploySuites {
    function checkSuitesOver(bytes32 beaconName) internal {
        DeploySuite[] memory suites = allSuites(declaration());
        uint256 checked = 0;
        for (uint256 i = 0; i < suites.length; i++) {
            if (mechanismIdOf(suites[i]) != REGISTRY_BEACON_PROXY_MECHANISM) continue;
            (, bytes memory data) = abi.decode(suites[i].mechanismData, (bytes32, bytes));
            RegistryBeaconProxyParams memory params = abi.decode(data, (RegistryBeaconProxyParams));
            if (params.beaconName != beaconName) continue;
            SupportedNetwork[] memory networks = LibRainDeploy.declaredNetworkConfigs(suites[i].networks);
            assertGt(networks.length, 0, suites[i].suite);
            for (uint256 j = 0; j < networks.length; j++) {
                RegistryBeaconOnNetwork memory entry =
                    LibRainDeployRegistryBeaconProxy.beaconOnNetwork(params, networks[j].chainId);
                assertEq(
                    entry.proxyRuntimeCode,
                    LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCodeOnNetwork(
                        vm, params, networks[j].chainId
                    ),
                    string.concat(suites[i].suite, " ", networks[j].name)
                );
            }
            checked++;
        }
        assertGt(checked, 0, "suites");
    }

    function testTokenProxyCodeIsTheSimulatedProxyOnEachNetwork() external {
        checkSuitesOver(LibStoxConfig.VAULT_BEACON_NAME);
    }

    function testWrapperProxyCodeIsTheSimulatedProxyOnEachNetwork() external {
        checkSuitesOver(LibStoxConfig.WRAPPER_BEACON_NAME);
    }

    function testOrchestratorProxyCodeIsTheSimulatedProxyOnEachNetwork() external {
        checkSuitesOver(LibStoxConfig.ORCHESTRATOR_BEACON_NAME);
    }
}
