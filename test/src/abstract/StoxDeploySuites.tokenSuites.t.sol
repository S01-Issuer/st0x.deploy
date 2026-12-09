// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
import {DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS} from "rain-deploy-0.1.56/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS
} from "rain-factory-deploy-0.2.22/src/generated/0_2_5/CloneFactory.sol";
import {ICloneableFactoryV7} from "rain-factory-0.2.33/src/interface/ICloneableFactoryV7.sol";
import {
    LibRainDeployCloneMechanism,
    REGISTRY_BEACON_PROXY_MECHANISM
} from "rain-factory-0.2.33/src/lib/LibRainDeployCloneMechanism.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.33/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {IAuthorizeV1} from "rain-vats-0.2.36/src/interface/IAuthorizeV1.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {StoxReceiptVault} from "../../../src/concrete/StoxReceiptVault.sol";
import {StoxWrappedTokenVault} from "../../../src/concrete/StoxWrappedTokenVault.sol";
<<<<<<< HEAD
import {StoxTokenConfigV1} from "../../../src/interface/IStoxTokenConfigV1.sol";
import {
    DEPLOYED_ADDRESS as STOX_RECEIPT_VAULT_0_1_30,
    RUNTIME_CODE as STOX_RECEIPT_VAULT_0_1_30_RUNTIME_CODE
} from "../../../src/generated/0_1_30/StoxReceiptVault.sol";
import {
    DEPLOYED_ADDRESS as STOX_WRAPPED_TOKEN_VAULT_0_1_1,
    RUNTIME_CODE as STOX_WRAPPED_TOKEN_VAULT_0_1_1_RUNTIME_CODE
} from "../../../src/generated/0_1_1/StoxWrappedTokenVault.sol";
import {LibBeaconInvariants} from "../../../src/lib/LibBeaconInvariants.sol";
import {Region, TokenConfig} from "../../../src/lib/LibProdTokenConfig.sol";
=======
import {StoxTokenConfigV1, Region} from "../../../src/interface/IStoxTokenConfigV1.sol";
import {LibProdDeployV4 as V4} from "../../../src/generated/LibProdDeployV4.sol";
import {LibProdTokenConfig, TokenConfig} from "../../../src/lib/LibProdTokenConfig.sol";
>>>>>>> origin/main
import {LibProdTokenParams} from "../../../src/lib/LibProdTokenParams.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {ST0X_NAME_SUFFIX} from "../../../src/lib/LibSecurity.sol";
import {LibTestTokenEnvironment} from "../../lib/LibTestTokenEnvironment.sol";
import {LibTestTokenRows} from "../../lib/LibTestTokenRows.sol";
import {BuildSuitesHarness} from "../../script/BuildSuitesHarness.sol";

/// @title StoxDeploySuitesTokenSuitesTest
/// @notice Every token row, production and test alike, is exactly one token suite and one wrapper suite that `Build`
/// builds, keyed by its symbol, deploying the params its listing facts make, and landing at its stored address with its
/// stored runtime code on every deployment network.
contract StoxDeploySuitesTokenSuitesTest is Test, StoxDeploySuites {
    address internal constant US_OWNER = address(uint160(uint256(keccak256("st0x.test.token-suites.us-owner"))));
    address internal constant EU_OWNER = address(uint160(uint256(keccak256("st0x.test.token-suites.eu-owner"))));
    address internal constant DEPLOYER = address(uint160(uint256(keccak256("st0x.test.token-suites.deployer"))));

    BuildSuitesHarness internal build;

    function setUp() external {
        build = new BuildSuitesHarness();
    }

    function suitesWhere(DeploySuite[] memory suites, function(DeploySuite memory) internal pure returns (bool) keep)
        internal
        pure
        returns (DeploySuite[] memory)
    {
        DeploySuite[] memory found = new DeploySuite[](suites.length);
        uint256 count = 0;
        for (uint256 i = 0; i < suites.length; i++) {
            if (keep(suites[i])) {
                found[count++] = suites[i];
            }
        }
        assembly ("memory-safe") {
            mstore(found, count)
        }
        return found;
    }

    function isWrapperSuite(DeploySuite memory suite) internal pure returns (bool) {
        return mechanismIdOf(suite) == REGISTRY_BEACON_PROXY_MECHANISM
            && LibRainDeployCloneMechanism.registryBeaconProxyParams(suite).beaconName
                == LibStoxConfig.WRAPPER_BEACON_NAME;
    }

    /// Every registry beacon proxy suite but the orchestrator instance and the wrappers.
    function isTokenSuite(DeploySuite memory suite) internal pure returns (bool) {
        return mechanismIdOf(suite) == REGISTRY_BEACON_PROXY_MECHANISM
            && keccak256(bytes(suite.suite)) != keccak256(bytes(ORCHESTRATOR_PROXY)) && !isWrapperSuite(suite);
    }

    function suiteNamed(DeploySuite[] memory all, string memory key) internal pure returns (DeploySuite memory) {
        uint256 index = suiteIndex(all, key);
        assertLt(index, all.length, key);
        return all[index];
    }

    function tokenKey(TokenConfig memory config) internal pure returns (string memory) {
        return string.concat(TOKEN_PREFIX, lowercase(config.symbol));
    }

    /// @return The index of the one config whose listing facts `suite`'s token params carry; a wrapper suite's
    /// config is its token's.
    function configIndexOf(TokenConfig[] memory configs, DeploySuite memory suite) internal pure returns (uint256) {
        RegistryBeaconProxyParams memory params = LibRainDeployCloneMechanism.registryBeaconProxyParams(suite);
        bool wrapper = isWrapperSuite(suite);
        RegistryBeaconProxyParams[] memory tokens;
        StoxTokenConfigV1 memory listed;
        if (wrapper) {
            tokens = LibProdTokenParams.tokenParams(configs);
        } else {
            (, listed) = abi.decode(params.data, (bytes32, StoxTokenConfigV1));
        }
        uint256 matches = 0;
        uint256 index = 0;
        for (uint256 j = 0; j < configs.length; j++) {
            bool isRow = wrapper
                ? keccak256(params.data)
                    == keccak256(
                        abi.encode(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(tokens[j]))
                    )
                : keccak256(abi.encode(listed.assetId)) == keccak256(abi.encode(configs[j].assetId))
                    && keccak256(bytes(listed.listingTicker)) == keccak256(bytes(configs[j].listingTicker))
                    && keccak256(bytes(listed.listingName)) == keccak256(bytes(configs[j].listingName))
                    && listed.region == configs[j].region;
            if (isRow) {
                matches++;
                index = j;
            }
        }
        assertEq(matches, 1, suite.suite);
        return index;
    }

    function dependencyCodeHash(DeploySuite memory suite, address dependency) internal pure returns (bytes32) {
        uint256 matches = 0;
        bytes32 codeHash;
        for (uint256 i = 0; i < suite.dependencies.length; i++) {
            if (suite.dependencies[i].deployedAddress == dependency) {
                matches++;
                codeHash = keccak256(suite.dependencies[i].runtimeCode);
            }
        }
        assertEq(matches, 1, suite.suite);
        return codeHash;
    }

    function assertOneSuitePerRow(DeploySuite[] memory suites) internal pure {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        assertEq(suites.length, configs.length, "one suite per row");
        uint256[] memory hits = new uint256[](configs.length);
        for (uint256 i = 0; i < suites.length; i++) {
            hits[configIndexOf(configs, suites[i])]++;
        }
        for (uint256 j = 0; j < configs.length; j++) {
            assertEq(hits[j], 1, configs[j].underlying);
        }
    }

    function testEveryTokenRowIsExactlyOneTokenSuite() external view {
        assertOneSuitePerRow(suitesWhere(build.candidateFactorySuites(), isTokenSuite));
    }

    function testEveryTokenRowIsExactlyOneWrapperSuite() external view {
        assertOneSuitePerRow(suitesWhere(build.candidateFactorySuites(), isWrapperSuite));
    }

    /// The key is held to the symbol case-insensitively; its alphabet is the framework's key check.
    function testEachTokenSuiteIsKeyedByAndDeploysItsUnderlyingsToken() external view {
        DeploySuite[] memory suites = suitesWhere(build.candidateFactorySuites(), isTokenSuite);
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        RegistryBeaconProxyParams[] memory params = LibProdTokenParams.tokenParams(configs);
        for (uint256 i = 0; i < suites.length; i++) {
            uint256 j = configIndexOf(configs, suites[i]);
            RegistryBeaconProxyParams memory suiteParams =
                LibRainDeployCloneMechanism.registryBeaconProxyParams(suites[i]);
            assertEq(
                vm.toLowercase(suites[i].suite),
                vm.toLowercase(string.concat(TOKEN_PREFIX, configs[j].symbol)),
                configs[j].underlying
            );
            params[j].beaconPerNetwork = suiteParams.beaconPerNetwork;
            assertEq(abi.encode(suiteParams), abi.encode(params[j]), configs[j].underlying);
            (, StoxTokenConfigV1 memory config) = abi.decode(suiteParams.data, (bytes32, StoxTokenConfigV1));
            assertEq(abi.encode(config.assetId), abi.encode(configs[j].assetId), configs[j].underlying);
            assertEq(config.listingTicker, configs[j].listingTicker, configs[j].underlying);
            assertEq(config.listingName, configs[j].listingName, configs[j].underlying);
        }
    }

    function testEachWrapperSuiteIsKeyedByAndWrapsItsUnderlyingsToken() external view {
        DeploySuite[] memory all = build.candidateFactorySuites();
        DeploySuite[] memory wrappers = suitesWhere(all, isWrapperSuite);
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        for (uint256 i = 0; i < wrappers.length; i++) {
            TokenConfig memory config = configs[configIndexOf(configs, wrappers[i])];
            DeploySuite memory token = suiteNamed(all, tokenKey(config));
            assertEq(
                vm.toLowercase(wrappers[i].suite),
                vm.toLowercase(string.concat(TOKEN_PREFIX, config.symbol, WRAPPER_SUFFIX)),
                config.underlying
            );
            RegistryBeaconProxyParams memory params = LibRainDeployCloneMechanism.registryBeaconProxyParams(wrappers[i]);
            assertEq(params.factory, CLONE_FACTORY_V8_ADDRESS, config.underlying);
            assertEq(params.registry, CONFIG_REGISTRY_ADDRESS, config.underlying);
            assertEq(params.authority, LibRegistryAuthority.ROOT_AUTHORITY, config.underlying);
            assertEq(params.data, abi.encode(token.storedDeployedAddress), config.underlying);
            assertTrue(wrappers[i].storedDeployedAddress != token.storedDeployedAddress, config.underlying);
        }
    }

<<<<<<< HEAD
    /// Each network `suite` deploys to declares that network's live beacon at `index`, serving `implementation`, and
    /// the registry beacon proxy over it.
    function assertLiveBeaconOnEachNetwork(
        DeploySuite memory suite,
        uint256 index,
        address implementation,
        bytes memory implementationRuntimeCode
    ) internal view {
        RegistryBeaconProxyParams memory params = LibRainDeployCloneMechanism.registryBeaconProxyParams(suite);
        SupportedNetwork[] memory networks = LibRainDeploy.declaredNetworkConfigs(suite.networks);
        assertTrue(networks.length > 0, suite.suite);
        assertEq(params.beaconPerNetwork.length, networks.length, suite.suite);
        for (uint256 n = 0; n < networks.length; n++) {
            uint256 chainId = networks[n].chainId;
            string memory label = string.concat(suite.suite, " on ", networks[n].name);
            RegistryBeaconOnNetwork memory entry = LibRainDeployRegistryBeaconProxy.beaconOnNetwork(params, chainId);
            address beacon = LibBeaconInvariants.prodBeaconsForChainId(chainId)[index];
            assertEq(entry.beacon, beacon, label);
            assertEq(entry.codeHash, LibBeaconInvariants.prodBeaconCodehashesForChainId(chainId)[index], label);
            assertEq(entry.proxyRuntimeCode, LibBeaconInvariants.registryBeaconProxyRuntimeCode(beacon), label);
            assertEq(entry.implementation, implementation, label);
            assertEq(entry.implementationRuntimeCode, implementationRuntimeCode, label);
        }
    }

    function testEachTokenSuiteDeclaresEachNetworksLiveReceiptVaultBeaconAndNoBeaconDependency() external view {
        DeploySuite[] memory suites = declaredSuitesWhere(declaration(), isTokenSuite);
        for (uint256 i = 0; i < suites.length; i++) {
            assertLiveBeaconOnEachNetwork(
                suites[i],
                LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX,
                STOX_RECEIPT_VAULT_0_1_30,
                STOX_RECEIPT_VAULT_0_1_30_RUNTIME_CODE
            );
            assertEq(suites[i].dependencies.length, 2, suites[i].suite);
            assertEq(suites[i].dependencies[0].deployedAddress, CLONE_FACTORY_V8_ADDRESS, suites[i].suite);
            assertEq(suites[i].dependencies[1].deployedAddress, CONFIG_REGISTRY_ADDRESS, suites[i].suite);
        }
    }

    function testEachWrapperSuiteDeclaresEachNetworksLiveWrappedTokenVaultBeaconAndDependsOnItsToken() external view {
        DeployDeclaration memory declared = declaration();
        DeploySuite[] memory all = allSuites(declared);
        DeploySuite[] memory wrappers = declaredSuitesWhere(declared, isWrapperSuite);
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        for (uint256 i = 0; i < wrappers.length; i++) {
            DeploySuite memory token = suiteNamed(all, tokenKey(configs[configIndexOf(configs, wrappers[i])]));
            assertLiveBeaconOnEachNetwork(
                wrappers[i],
                LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX,
                STOX_WRAPPED_TOKEN_VAULT_0_1_1,
                STOX_WRAPPED_TOKEN_VAULT_0_1_1_RUNTIME_CODE
=======
    function testEachTokenSuiteProxiesAndDependsOnTheReceiptVaultBeaconSuite() external view {
        DeploySuite memory beacon = build.candidateSuite(RECEIPT_VAULT_BEACON);
        DeploySuite[] memory suites = suitesWhere(build.candidateFactorySuites(), isTokenSuite);
        for (uint256 i = 0; i < suites.length; i++) {
            RegistryBeaconOnNetwork[] memory entries =
            LibRainDeployCloneMechanism.registryBeaconProxyParams(suites[i]).beaconPerNetwork;
            for (uint256 j = 0; j < entries.length; j++) {
                assertEq(entries[j].beacon, beacon.storedDeployedAddress, suites[i].suite);
            }
            assertEq(
                dependencyCodeHash(suites[i], beacon.storedDeployedAddress), beacon.storedBytecodeHash, suites[i].suite
            );
        }
    }

    function testEachWrapperSuiteProxiesAndDependsOnTheWrappedTokenVaultBeaconSuiteAndItsToken() external view {
        DeploySuite memory beacon = build.candidateSuite(WRAPPED_TOKEN_VAULT_BEACON);
        DeploySuite[] memory all = build.candidateFactorySuites();
        DeploySuite[] memory wrappers = suitesWhere(all, isWrapperSuite);
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        for (uint256 i = 0; i < wrappers.length; i++) {
            DeploySuite memory token = suiteNamed(all, tokenKey(configs[configIndexOf(configs, wrappers[i])]));
            RegistryBeaconOnNetwork[] memory entries =
            LibRainDeployCloneMechanism.registryBeaconProxyParams(wrappers[i]).beaconPerNetwork;
            for (uint256 j = 0; j < entries.length; j++) {
                assertEq(entries[j].beacon, beacon.storedDeployedAddress, wrappers[i].suite);
            }
            assertEq(
                dependencyCodeHash(wrappers[i], beacon.storedDeployedAddress),
                beacon.storedBytecodeHash,
                wrappers[i].suite
>>>>>>> origin/main
            );
            assertEq(wrappers[i].dependencies.length, 3, wrappers[i].suite);
            assertEq(wrappers[i].dependencies[0].deployedAddress, CLONE_FACTORY_V8_ADDRESS, wrappers[i].suite);
            assertEq(wrappers[i].dependencies[1].deployedAddress, CONFIG_REGISTRY_ADDRESS, wrappers[i].suite);
            assertEq(
                dependencyCodeHash(wrappers[i], token.storedDeployedAddress),
                token.storedBytecodeHash,
                wrappers[i].suite
            );
        }
    }

    function deploySuite(
        DeployDeclaration memory declared,
        DeploySuite[] memory all,
        string memory key,
        SupportedNetwork memory network
    ) internal returns (address) {
        DeploySuite memory suite = suiteNamed(all, key);
        address deployed =
            deployStep(declared, suite)(vm, network.name, DEPLOYER, deployStepData(declared, suite, network.chainId));
        string memory label = string.concat(key, " on ", network.name);
        RegistryBeaconOnNetwork memory entry = LibRainDeployRegistryBeaconProxy.beaconOnNetwork(
            LibRainDeployCloneMechanism.registryBeaconProxyParams(suite), network.chainId
        );
        assertEq(deployed, suite.storedDeployedAddress, label);
        assertEq(deployed.code, entry.proxyRuntimeCode, label);
        assertEq(deployed.codehash, expectedBytecodeHash(declared, suite, network.chainId), label);
        return deployed;
    }

    function assertToken(
        StoxReceiptVault token,
        TokenConfig memory config,
        bool inSnapshot,
        IAuthorizeV1 authorizer,
        string memory label
    ) internal view {
        bool us = config.region == Region.US;
        assertEq(
            token.name(),
            string.concat(inSnapshot ? config.underlyingName : config.listingName, ST0X_NAME_SUFFIX),
            label
        );
        assertEq(token.symbol(), string.concat("t", inSnapshot ? config.ticker : config.listingTicker), label);
        assertEq(token.owner(), us ? US_OWNER : EU_OWNER, label);
        assertEq(address(token.authorizer()), address(authorizer), label);
        assertEq(
            address(token.receipt()),
            ICloneableFactoryV7(CLONE_FACTORY_V8_ADDRESS)
                .predictRegistryBeaconProxyAddress(
                    CONFIG_REGISTRY_ADDRESS,
                    LibRegistryAuthority.ROOT_AUTHORITY,
                    LibStoxConfig.RECEIPT_BEACON_NAME,
                    abi.encode(address(token)),
                    bytes32(0)
                ),
            label
        );
        assertEq(token.receipt().manager(), address(token), label);
    }

    /// Each network deploys over its own live beacons, upgraded locally to the candidate implementations.
    function testEveryTokenAndWrapperSuiteLandsAtItsStoredAddressOnEveryNetwork() external {
<<<<<<< HEAD
        DeployDeclaration memory declared = declaration();
        DeploySuite[] memory all = allSuites(declared);
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        SupportedNetwork[] memory networks =
            LibRainDeploy.declaredNetworkConfigs(suiteNamed(all, tokenKey(configs[0])).networks);
        assertTrue(networks.length > 0, "networks");
=======
        (IAuthorizeV1 usAuthorizer, IAuthorizeV1 euAuthorizer) =
            LibTestTokenEnvironment.deploy(vm, TIMELOCK, US_OWNER, EU_OWNER);
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.WRAPPER_BEACON_NAME,
            "address",
            abi.encode(LibRainDeploy.deployZoltu(V4.STOX_WRAPPED_TOKEN_VAULT_BEACON_CREATION_CODE_CANDIDATE))
        );
        DeployDeclaration memory declared = declaration();
        DeploySuite[] memory all = build.candidateFactorySuites();
        SupportedNetwork[] memory networks = LibRainDeploy.declaredNetworkConfigs(declared.deployNetworks);
        assertTrue(networks.length > 0, "networks");
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        uint256 productionTokenCount = LibProdTokenConfig.productionTokenConfigs().length;
>>>>>>> origin/main
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 preDeploy = vm.snapshotState();
            vm.chainId(networks[i].chainId);
            (IAuthorizeV1 usAuthorizer, IAuthorizeV1 euAuthorizer) =
                LibTestTokenEnvironment.deploy(vm, US_OWNER, EU_OWNER);
            for (uint256 j = 0; j < configs.length; j++) {
                IAuthorizeV1 authorizer = configs[j].region == Region.US ? usAuthorizer : euAuthorizer;
                deployTokenAndWrapper(declared, all, networks[i], configs[j], j < productionTokenCount, authorizer);
            }
            assertTrue(vm.revertToState(preDeploy), networks[i].name);
        }
    }

    function deployTokenAndWrapper(
        DeployDeclaration memory declared,
        DeploySuite[] memory all,
        SupportedNetwork memory network,
        TokenConfig memory config,
        bool inSnapshot,
        IAuthorizeV1 authorizer
    ) internal {
        string memory key = tokenKey(config);
        string memory label = string.concat(key, " on ", network.name);
        address token = deploySuite(declared, all, key, network);
        assertToken(StoxReceiptVault(payable(token)), config, inSnapshot, authorizer, label);
        address wrapper = deploySuite(declared, all, string.concat(key, WRAPPER_SUFFIX), network);
        assertEq(StoxWrappedTokenVault(wrapper).asset(), token, label);
    }
}
