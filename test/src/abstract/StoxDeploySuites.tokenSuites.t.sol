// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.59/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.59/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.59/src/lib/LibRegistryAuthority.sol";
import {DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS} from "rain-deploy-0.1.59/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS
} from "rain-factory-deploy-0.2.25/src/generated/0_2_5/CloneFactory.sol";
import {ICloneableFactoryV7} from "rain-factory-0.2.36/src/interface/ICloneableFactoryV7.sol";
import {
    LibRainDeployCloneMechanism,
    REGISTRY_BEACON_PROXY_MECHANISM
} from "rain-factory-0.2.36/src/lib/LibRainDeployCloneMechanism.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.36/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {IAuthorizeV1} from "rain-vats-0.2.38/src/interface/IAuthorizeV1.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {StoxReceiptVault} from "../../../src/concrete/StoxReceiptVault.sol";
import {StoxWrappedTokenVault} from "../../../src/concrete/StoxWrappedTokenVault.sol";
import {StoxTokenConfigV1, Region} from "../../../src/interface/IStoxTokenConfigV1.sol";
import {LibProdTokenConfig, TokenConfig} from "../../../src/lib/LibProdTokenConfig.sol";
import {LibProdTokenParams} from "../../../src/lib/LibProdTokenParams.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxBeaconPerNetwork} from "../../../src/lib/LibStoxBeaconPerNetwork.sol";
import {LibBeaconInvariants} from "../../../src/lib/LibBeaconInvariants.sol";
import {LibLiveBeaconUpgrade} from "../../../src/lib/LibLiveBeaconUpgrade.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {ST0X_NAME_SUFFIX} from "../../../src/lib/LibSecurity.sol";
import {LibTestTokenEnvironment} from "../../lib/LibTestTokenEnvironment.sol";
import {LibTestTokenRows} from "../../lib/LibTestTokenRows.sol";
import {LibRainDeployMemory} from "rain-deploy-0.1.59/src/lib/LibRainDeployMemory.sol";
import {BuildSuitesHarness} from "../../script/BuildSuitesHarness.sol";

/// @title StoxDeploySuitesTokenSuitesTest
/// @notice Every token row, production and test alike, is exactly one token suite and one wrapper suite that `Build`
/// builds, keyed by its symbol, deploying the params its listing facts make, and landing at its stored address with its
/// stored runtime code on every deployment network.
contract StoxDeploySuitesTokenSuitesTest is Test, BuildSuitesHarness {
    address internal constant US_OWNER = address(uint160(uint256(keccak256("st0x.test.token-suites.us-owner"))));
    address internal constant EU_OWNER = address(uint160(uint256(keccak256("st0x.test.token-suites.eu-owner"))));
    address internal constant DEPLOYER = address(uint160(uint256(keccak256("st0x.test.token-suites.deployer"))));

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
    /// Each row's token address, `abi.encode`d as its wrapper suite's data, hashed.
    function wrappedDataOf(TokenConfig[] memory configs) internal pure returns (bytes32[] memory) {
        RegistryBeaconProxyParams[] memory tokens = LibProdTokenParams.tokenParams(configs);
        bytes32[] memory wrapped = new bytes32[](tokens.length);
        for (uint256 j = 0; j < tokens.length; j++) {
            wrapped[j] =
                keccak256(abi.encode(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(tokens[j])));
        }
        return wrapped;
    }

    function listsRow(StoxTokenConfigV1 memory listed, TokenConfig memory config) internal pure returns (bool) {
        return keccak256(abi.encode(listed.assetId)) == keccak256(abi.encode(config.assetId))
            && keccak256(bytes(listed.listingTicker)) == keccak256(bytes(config.listingTicker))
            && keccak256(bytes(listed.listingName)) == keccak256(bytes(config.listingName))
            && listed.region == config.region;
    }

    /// @param wrapped `wrappedDataOf(configs)`.
    function configIndexOf(TokenConfig[] memory configs, bytes32[] memory wrapped, DeploySuite memory suite)
        internal
        pure
        returns (uint256)
    {
        RegistryBeaconProxyParams memory params = LibRainDeployCloneMechanism.registryBeaconProxyParams(suite);
        bool wrapper = isWrapperSuite(suite);
        StoxTokenConfigV1 memory listed;
        if (!wrapper) {
            (, listed) = abi.decode(params.data, (bytes32, StoxTokenConfigV1));
        }
        uint256 matches = 0;
        uint256 index = 0;
        for (uint256 j = 0; j < configs.length; j++) {
            if (wrapper ? keccak256(params.data) == wrapped[j] : listsRow(listed, configs[j])) {
                matches++;
                index = j;
            }
        }
        assertEq(matches, 1, suite.suite);
        return index;
    }

    /// The code hash of the one dependency of `suite` at `dependency` required on `network`.
    function dependencyCodeHashOn(DeploySuite memory suite, address dependency, string memory network)
        internal
        pure
        returns (bytes32)
    {
        uint256 matches = 0;
        bytes32 codeHash = bytes32(0);
        for (uint256 i = 0; i < suite.dependencies.length; i++) {
            if (
                LibRainDeploy.requiredOn(suite.dependencies[i], network)
                    && suite.dependencies[i].dependency.deployedAddress == dependency
            ) {
                matches++;
                codeHash = keccak256(suite.dependencies[i].dependency.runtimeCode);
            }
        }
        assertEq(matches, 1, string.concat(suite.suite, " on ", network));
        return codeHash;
    }

    function dependencyCodeHash(DeploySuite memory suite, address dependency) internal pure returns (bytes32) {
        string[] memory networks = LibStoxDeployNetworks.deploymentNetworks();
        bytes32 codeHash = dependencyCodeHashOn(suite, dependency, networks[0]);
        for (uint256 n = 1; n < networks.length; n++) {
            assertEq(
                dependencyCodeHashOn(suite, dependency, networks[n]),
                codeHash,
                string.concat(suite.suite, " on ", networks[n])
            );
        }
        return codeHash;
    }

    function assertOneSuitePerRow(DeploySuite[] memory suites) internal pure {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        bytes32[] memory wrapped = wrappedDataOf(configs);
        assertEq(suites.length, configs.length, "one suite per row");
        uint256[] memory hits = new uint256[](configs.length);
        for (uint256 i = 0; i < suites.length; i++) {
            hits[configIndexOf(configs, wrapped, suites[i])]++;
        }
        for (uint256 j = 0; j < configs.length; j++) {
            assertEq(hits[j], 1, configs[j].underlying);
        }
    }

    function testEveryTokenRowIsExactlyOneTokenSuite() external view {
        assertOneSuitePerRow(suitesWhere(candidateFactorySuites(), isTokenSuite));
    }

    function testEveryTokenRowIsExactlyOneWrapperSuite() external view {
        assertOneSuitePerRow(suitesWhere(candidateFactorySuites(), isWrapperSuite));
    }

    /// The key is held to the symbol case-insensitively; its alphabet is the framework's key check.
    function testEachTokenSuiteIsKeyedByAndDeploysItsUnderlyingsToken() external view {
        DeploySuite[] memory suites = suitesWhere(candidateFactorySuites(), isTokenSuite);
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        bytes32[] memory wrapped = wrappedDataOf(configs);
        RegistryBeaconProxyParams[] memory params = LibProdTokenParams.tokenParams(configs);
        for (uint256 i = 0; i < suites.length; i++) {
            uint256 j = configIndexOf(configs, wrapped, suites[i]);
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
        DeploySuite[] memory all = candidateFactorySuites();
        DeploySuite[] memory wrappers = suitesWhere(all, isWrapperSuite);
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        bytes32[] memory wrapped = wrappedDataOf(configs);
        for (uint256 i = 0; i < wrappers.length; i++) {
            TokenConfig memory config = configs[configIndexOf(configs, wrapped, wrappers[i])];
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

    /// The token suite each of `wrappers` wraps, from `all`.
    function wrappedTokens(DeploySuite[] memory all, DeploySuite[] memory wrappers)
        internal
        pure
        returns (DeploySuite[] memory)
    {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        bytes32[] memory wrapped = wrappedDataOf(configs);
        DeploySuite[] memory tokens = new DeploySuite[](wrappers.length);
        for (uint256 i = 0; i < wrappers.length; i++) {
            tokens[i] = suiteNamed(all, tokenKey(configs[configIndexOf(configs, wrapped, wrappers[i])]));
        }
        return tokens;
    }

    /// `chainId`'s live beacon at `slot`.
    function liveBeacon(uint256 chainId, uint256 slot) internal pure returns (address) {
        return LibBeaconInvariants.prodDerivedBeaconsForChainId(chainId)[slot];
    }

    /// The implementation the live beacons at `slot` are upgraded to, and the hash of its runtime code.
    function upgrade(uint256 slot) internal pure returns (address, bytes32) {
        return (LibLiveBeaconUpgrade.implementations()[slot], keccak256(LibLiveBeaconUpgrade.runtimeCodes()[slot]));
    }

    function testEachTokenSuiteProxiesEachChainsLiveVaultBeaconAndDependsOnItsUpgradeImplementation() external view {
        uint256 slot = LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX;
        (address implementation, bytes32 implementationCodeHash) = upgrade(slot);
        DeploySuite[] memory suites = suitesWhere(candidateFactorySuites(), isTokenSuite);
        uint256[] memory chainIds = LibStoxBeaconPerNetwork.chainIds();
        for (uint256 i = 0; i < suites.length; i++) {
            RegistryBeaconOnNetwork[] memory entries =
            LibRainDeployCloneMechanism.registryBeaconProxyParams(suites[i]).beaconPerNetwork;
            assertEq(entries.length, chainIds.length, suites[i].suite);
            for (uint256 j = 0; j < entries.length; j++) {
                assertEq(entries[j].chainId, chainIds[j], suites[i].suite);
                assertEq(entries[j].beacon, liveBeacon(chainIds[j], slot), suites[i].suite);
                assertEq(entries[j].implementation, implementation, suites[i].suite);
            }
            assertEq(dependencyCodeHash(suites[i], implementation), implementationCodeHash, suites[i].suite);
        }
    }

    function testEachWrapperSuiteProxiesEachChainsLiveWrapperBeaconAndDependsOnItsUpgradeImplementationAndItsToken()
        external
        view
    {
        uint256 slot = LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX;
        (address implementation, bytes32 implementationCodeHash) = upgrade(slot);
        DeploySuite[] memory all = candidateFactorySuites();
        DeploySuite[] memory wrappers = suitesWhere(all, isWrapperSuite);
        DeploySuite[] memory tokens = wrappedTokens(all, wrappers);
        string[] memory networks = LibStoxDeployNetworks.deploymentNetworks();
        uint256[] memory chainIds = LibStoxBeaconPerNetwork.chainIds();
        for (uint256 i = 0; i < wrappers.length; i++) {
            DeploySuite memory token = tokens[i];
            RegistryBeaconOnNetwork[] memory entries =
            LibRainDeployCloneMechanism.registryBeaconProxyParams(wrappers[i]).beaconPerNetwork;
            assertEq(entries.length, chainIds.length, wrappers[i].suite);
            for (uint256 j = 0; j < entries.length; j++) {
                assertEq(entries[j].chainId, chainIds[j], wrappers[i].suite);
                assertEq(entries[j].beacon, liveBeacon(chainIds[j], slot), wrappers[i].suite);
                assertEq(entries[j].implementation, implementation, wrappers[i].suite);
                assertEq(
                    dependencyCodeHashOn(wrappers[i], token.storedDeployedAddress, networks[j]),
                    keccak256(
                        LibBeaconInvariants.registryBeaconProxyRuntimeCode(
                            liveBeacon(chainIds[j], LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX)
                        )
                    ),
                    string.concat(wrappers[i].suite, " on ", networks[j])
                );
            }
            assertEq(dependencyCodeHash(wrappers[i], implementation), implementationCodeHash, wrappers[i].suite);
        }
    }

    /// The beacon `suite` proxies on `chainId`.
    function beaconOn(DeploySuite memory suite, uint256 chainId) internal pure returns (address) {
        RegistryBeaconOnNetwork[] memory entries =
        LibRainDeployCloneMechanism.registryBeaconProxyParams(suite).beaconPerNetwork;
        for (uint256 i = 0; i < entries.length; i++) {
            if (entries[i].chainId == chainId) return entries[i].beacon;
        }
        revert("no beacon on chain");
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
        bytes memory expected = LibBeaconInvariants.registryBeaconProxyRuntimeCode(beaconOn(suite, network.chainId));
        assertEq(deployed.code, expected, label);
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
        vm.chainId(LibSafeInvariants.BASE_CHAIN_ID);
        (IAuthorizeV1 usAuthorizer, IAuthorizeV1 euAuthorizer) = LibTestTokenEnvironment.deploy(vm, US_OWNER, EU_OWNER);
        DeployDeclaration memory declared = declaration();
        DeploySuite[] memory all = candidateFactorySuites();
        SupportedNetwork[] memory networks = LibRainDeploy.declaredNetworkConfigs(declared.deployNetworks);
        assertTrue(networks.length > 0, "networks");
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        uint256 productionTokenCount = LibProdTokenConfig.productionTokenConfigs().length;
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 preDeploy = vm.snapshotState();
            vm.chainId(networks[i].chainId);
            LibTestTokenEnvironment.liveBeacons(vm);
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
        uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
        string memory key = tokenKey(config);
        string memory label = string.concat(key, " on ", network.name);
        address token = deploySuite(declared, all, key, network);
        assertToken(StoxReceiptVault(payable(token)), config, inSnapshot, authorizer, label);
        address wrapper = deploySuite(declared, all, string.concat(key, WRAPPER_SUFFIX), network);
        assertEq(StoxWrappedTokenVault(wrapper).asset(), token, label);
        LibRainDeployMemory.reclaim(pointer);
    }
}
