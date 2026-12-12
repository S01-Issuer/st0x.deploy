// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.57/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.57/src/lib/LibRegistryAuthority.sol";
import {DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS} from "rain-deploy-0.1.57/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS
} from "rain-factory-deploy-0.2.23/src/generated/0_2_5/CloneFactory.sol";
import {ICloneableFactoryV7} from "rain-factory-0.2.34/src/interface/ICloneableFactoryV7.sol";
import {
    LibRainDeployCloneMechanism,
    REGISTRY_BEACON_PROXY_MECHANISM
} from "rain-factory-0.2.34/src/lib/LibRainDeployCloneMechanism.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.34/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {IAuthorizeV1} from "rain-vats-0.2.37/src/interface/IAuthorizeV1.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {StoxReceiptVault} from "../../../src/concrete/StoxReceiptVault.sol";
import {StoxWrappedTokenVault} from "../../../src/concrete/StoxWrappedTokenVault.sol";
import {StoxTokenConfigV1, Region} from "../../../src/interface/IStoxTokenConfigV1.sol";
import {LibProdDeployV4 as V4} from "../../../src/generated/LibProdDeployV4.sol";
import {LibProdTokenConfig, TokenConfig} from "../../../src/lib/LibProdTokenConfig.sol";
import {LibProdTokenParams} from "../../../src/lib/LibProdTokenParams.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {ST0X_NAME_SUFFIX} from "../../../src/lib/LibSecurity.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {LibTestTokenEnvironment} from "../../lib/LibTestTokenEnvironment.sol";
import {LibTestTokenRows} from "../../lib/LibTestTokenRows.sol";
import {BuildSuitesHarness} from "../../script/BuildSuitesHarness.sol";
import {LiveBeaconBindingTest} from "../../lib/LiveBeaconBindingTest.sol";
import {LibBeaconInvariants} from "../../../src/lib/LibBeaconInvariants.sol";
import {LibStoxBeaconPerNetwork} from "../../../src/lib/LibStoxBeaconPerNetwork.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";

/// @title StoxDeploySuitesTokenSuitesTest
/// @notice Every token row, production and test alike, is exactly one token suite and one wrapper suite that `Build`
/// builds, keyed by its symbol, deploying the params its listing facts make, and landing at its stored address with its
/// stored runtime code on every deployment network.
contract StoxDeploySuitesTokenSuitesTest is LiveBeaconBindingTest, StoxDeploySuites {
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

    /// Each chain's entry is that chain's live receipt-vault beacon; the dependencies are the V8 factory and the
    /// registry on every network and each chain's live receipt-vault implementation on its own network, nothing else.
    function testEachTokenSuiteBindsEachChainsLiveReceiptVaultBeaconAndDependsOnItsImplementation() external view {
        DeploySuite[] memory suites = suitesWhere(build.candidateFactorySuites(), isTokenSuite);
        uint256 networkCount = LibStoxBeaconPerNetwork.chainIds().length;
        for (uint256 i = 0; i < suites.length; i++) {
            assertBindsLiveBeaconAndDependsOnItsImplementation(
                suites[i], LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX, V4.STOX_RECEIPT_VAULT_RUNTIME_CODE_0_1_30
            );
            assertEq(suites[i].dependencies.length, 3 * networkCount, suites[i].suite);
        }
    }

    /// As a token suite over the wrapped-token-vault beacon, plus its token on every network with that chain's token
    /// proxy runtime code.
    function testEachWrapperSuiteBindsEachChainsLiveWrappedTokenVaultBeaconAndDependsOnItsImplementationAndToken()
        external
        view
    {
        DeploySuite[] memory all = build.candidateFactorySuites();
        DeploySuite[] memory wrappers = suitesWhere(all, isWrapperSuite);
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        string[] memory names = LibStoxBeaconPerNetwork.networks();
        RegistryBeaconOnNetwork[] memory tokenBeacons =
            LibStoxBeaconPerNetwork.live(LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX);
        for (uint256 i = 0; i < wrappers.length; i++) {
            DeploySuite memory token = suiteNamed(all, tokenKey(configs[configIndexOf(configs, wrappers[i])]));
            assertBindsLiveBeaconAndDependsOnItsImplementation(
                wrappers[i],
                LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX,
                V4.STOX_WRAPPED_TOKEN_VAULT_RUNTIME_CODE_0_1_1
            );
            assertEq(wrappers[i].dependencies.length, 4 * names.length, wrappers[i].suite);
            for (uint256 j = 0; j < names.length; j++) {
                assertEq(
                    dependencyCodeHash(
                        wrappers[i].dependencies, names[j], token.storedDeployedAddress, wrappers[i].suite
                    ),
                    keccak256(tokenBeacons[j].proxyRuntimeCode),
                    string.concat(wrappers[i].suite, " on ", names[j])
                );
            }
        }
    }

    function testTokenAndWrapperSuitesExpectEachChainsOwnProxyCodeHash() external view {
        DeployDeclaration memory declared = declaration();
        DeploySuite[] memory all = build.candidateFactorySuites();
        string memory key = tokenKey(LibTestTokenRows.allRows()[0]);
        DeploySuite memory token = suiteNamed(all, key);
        DeploySuite memory wrapper = suiteNamed(all, string.concat(key, WRAPPER_SUFFIX));
        RegistryBeaconOnNetwork[] memory tokenBeacons =
            LibStoxBeaconPerNetwork.live(LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX);
        RegistryBeaconOnNetwork[] memory wrapperBeacons =
            LibStoxBeaconPerNetwork.live(LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX);
        assertEq(tokenBeacons[0].chainId, LibSafeInvariants.BASE_CHAIN_ID, "base first");
        for (uint256 i = 1; i < tokenBeacons.length; i++) {
            uint256 chainId = tokenBeacons[i].chainId;
            string memory label = vm.toString(chainId);
            bytes32 tokenHash = expectedBytecodeHash(declared, token, chainId);
            assertEq(tokenHash, keccak256(tokenBeacons[i].proxyRuntimeCode), label);
            assertNotEq(tokenHash, keccak256(tokenBeacons[0].proxyRuntimeCode), label);
            bytes32 wrapperHash = expectedBytecodeHash(declared, wrapper, chainId);
            assertEq(wrapperHash, keccak256(wrapperBeacons[i].proxyRuntimeCode), label);
            assertNotEq(wrapperHash, keccak256(wrapperBeacons[0].proxyRuntimeCode), label);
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
        assertEq(deployed, suite.storedDeployedAddress, label);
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

    function testEveryTokenAndWrapperSuiteLandsAtItsStoredAddressOnEveryNetwork() external {
        (IAuthorizeV1 usAuthorizer, IAuthorizeV1 euAuthorizer) = LibTestTokenEnvironment.deploy(vm, US_OWNER, EU_OWNER);
        DeployDeclaration memory declared = declaration();
        DeploySuite[] memory all = build.candidateFactorySuites();
        SupportedNetwork[] memory networks = LibRainDeploy.declaredNetworkConfigs(declared.deployNetworks);
        assertTrue(networks.length > 0, "networks");
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        uint256 productionTokenCount = LibProdTokenConfig.productionTokenConfigs().length;
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 preDeploy = vm.snapshotState();
            vm.chainId(networks[i].chainId);
            LibTestTokenEnvironment.bindLiveBeacons(vm);
            LibTestTokenEnvironment.upgradeLiveBeaconsToCandidates(vm);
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
