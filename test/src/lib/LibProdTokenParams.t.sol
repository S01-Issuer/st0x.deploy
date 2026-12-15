// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibTimelockInvariants} from "../../../src/lib/LibTimelockInvariants.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {IBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/IBeacon.sol";
import {
    DeployDependency,
    LibRainDeploy,
    NetworkDependency,
    SupportedNetwork
} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.60/src/lib/LibRegistryAuthority.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "rain-deploy-0.1.60/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    RUNTIME_CODE as CLONE_FACTORY_V8_RUNTIME_CODE
} from "rain-factory-deploy-0.2.26/src/generated/0_2_5/CloneFactory.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.37/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {IAuthorizeV1} from "rain-vats-0.2.39/src/interface/IAuthorizeV1.sol";

import {StoxReceiptVault} from "../../../src/concrete/StoxReceiptVault.sol";
import {StoxCorporateActionsFacet} from "../../../src/concrete/StoxCorporateActionsFacet.sol";
import {LibProdDeployCurrent} from "../../../src/generated/LibProdDeployCurrent.sol";
import {LibUnderlyingSnapshotCode} from "../../../src/generated/LibUnderlyingSnapshotCode.sol";
import {LibProdTokenConfig, TokenConfig} from "../../../src/lib/LibProdTokenConfig.sol";
import {LibProdTokenParams} from "../../../src/lib/LibProdTokenParams.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {
    StoxTokenConfigV1,
    STOX_TOKEN_CONFIG_V1_TAG,
    AssetIdKind,
    Region
} from "../../../src/interface/IStoxTokenConfigV1.sol";
import {ST0X_NAME_SUFFIX} from "../../../src/lib/LibSecurity.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxBeaconPerNetwork} from "../../../src/lib/LibStoxBeaconPerNetwork.sol";
import {LibBeaconInvariants} from "../../../src/lib/LibBeaconInvariants.sol";
import {LibProdDeployV4} from "../../../src/generated/LibProdDeployV4.sol";
import {LibTestTokenEnvironment} from "../../lib/LibTestTokenEnvironment.sol";
import {LibTestTokenRows} from "../../lib/LibTestTokenRows.sol";

/// @title LibProdTokenParamsTest
/// @notice One V8 registry beacon proxy per token row, production and test alike; each row's deploy step lands its
/// token.
contract LibProdTokenParamsTest is Test {
    address internal constant US_OWNER = address(uint160(uint256(keccak256("st0x.test.token-params.us-owner"))));
    address internal constant EU_OWNER = address(uint160(uint256(keccak256("st0x.test.token-params.eu-owner"))));
    address internal constant DEPLOYER = address(uint160(uint256(keccak256("st0x.test.token-params.deployer"))));

    function testVaultBeaconIsTheLiveBeaconServingTheCurrentReceiptVaultOwnedByTheChainTimelock() external {
        uint256[] memory ids = LibStoxBeaconPerNetwork.chainIds();
        for (uint256 i = 0; i < ids.length; i++) {
            uint256 snapshot = vm.snapshotState();
            vm.chainId(ids[i]);
            (, address vaultBeacon) = LibTestTokenEnvironment.deployBeacons(vm);
            assertEq(
                vaultBeacon,
                LibBeaconInvariants.prodDerivedBeaconsForChainId(
                    ids[i]
                )[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX],
                "live beacon"
            );
            assertEq(LibProdTokenParams.vaultBeacon(), vaultBeacon, "vault beacon");
            assertEq(IBeacon(vaultBeacon).implementation(), LibProdDeployCurrent.STOX_RECEIPT_VAULT, "implementation");
            assertEq(Ownable(vaultBeacon).owner(), LibTimelockInvariants.timelockForChainId(ids[i]), "owner");
            assertTrue(vm.revertToState(snapshot), "revert");
        }
    }

    function testEachParamsIsARegistryBeaconProxyOfItsRowOverEachChainsLiveVaultBeacon() external pure {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        RegistryBeaconProxyParams[] memory params = LibProdTokenParams.tokenParams(configs);
        assertEq(params.length, configs.length, "one params per row");
        for (uint256 i = 0; i < params.length; i++) {
            assertEq(params[i].factory, CLONE_FACTORY_V8_ADDRESS, configs[i].underlying);
            assertEq(params[i].registry, CONFIG_REGISTRY_ADDRESS, configs[i].underlying);
            assertEq(params[i].authority, LibRegistryAuthority.ROOT_AUTHORITY, configs[i].underlying);
            assertEq(params[i].beaconName, LibStoxConfig.VAULT_BEACON_NAME, configs[i].underlying);
            uint256[] memory ids = LibStoxBeaconPerNetwork.chainIds();
            assertEq(params[i].beaconPerNetwork.length, ids.length, configs[i].underlying);
            for (uint256 j = 0; j < ids.length; j++) {
                assertEq(params[i].beaconPerNetwork[j].chainId, ids[j], configs[i].underlying);
                assertEq(
                    params[i].beaconPerNetwork[j].beacon,
                    LibBeaconInvariants.prodDerivedBeaconsForChainId(
                        ids[j]
                    )[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX],
                    configs[i].underlying
                );
            }
            assertEq(params[i].salt, bytes32(0), configs[i].underlying);
        }
    }

    function testEachParamsDataIsTheCanonicalStoxTokenConfigV1OfItsRow() external pure {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        RegistryBeaconProxyParams[] memory params = LibProdTokenParams.tokenParams(configs);
        for (uint256 i = 0; i < params.length; i++) {
            (bytes32 tag, StoxTokenConfigV1 memory config) = abi.decode(params[i].data, (bytes32, StoxTokenConfigV1));
            assertEq(abi.encode(tag, config), params[i].data, "canonical");
            assertEq(tag, STOX_TOKEN_CONFIG_V1_TAG, "tag");
            assertEq(config.assetId.id, configs[i].assetId.id, "asset id");
            assertEq(uint8(config.assetId.kind), uint8(AssetIdKind.ISIN), "asset id kind");
            assertEq(config.listingTicker, configs[i].listingTicker, "listing ticker");
            assertEq(config.listingName, configs[i].listingName, "listing name");
            assertEq(uint8(config.region), uint8(configs[i].region), "region");
            assertEq(config.authority, LibRegistryAuthority.ROOT_AUTHORITY, "authority");
            assertEq(
                config.rbacName,
                configs[i].region == Region.US ? LibStoxConfig.RBAC_US_NAME : LibStoxConfig.RBAC_EU_NAME,
                "rbac name"
            );
            assertEq(config.receiptBeaconName, LibStoxConfig.RECEIPT_BEACON_NAME, "receipt beacon name");
            assertEq(config.metadata, "", "metadata");
        }
    }

    function testEveryRowLandsAtItsOwnAddress() external pure {
        RegistryBeaconProxyParams[] memory params = LibProdTokenParams.tokenParams(LibTestTokenRows.allRows());
        for (uint256 i = 0; i < params.length; i++) {
            address proxy = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params[i]);
            for (uint256 j = 0; j < i; j++) {
                assertNotEq(LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params[j]), proxy);
            }
        }
    }

    function testParamsAreTheSameOnEveryDeploymentNetwork() external {
        bytes memory baseline = abi.encode(LibProdTokenParams.tokenParams(LibTestTokenRows.allRows()));
        SupportedNetwork[] memory networks =
            LibRainDeploy.declaredNetworkConfigs(LibStoxDeployNetworks.deploymentNetworks());
        for (uint256 n = 0; n < networks.length; n++) {
            vm.chainId(networks[n].chainId);
            assertEq(abi.encode(LibProdTokenParams.tokenParams(LibTestTokenRows.allRows())), baseline, networks[n].name);
        }
    }

    function testDependenciesAreTheV8FactoryAndRegistryAndTheUpgradeVaultImplementationEverywhere() external pure {
        NetworkDependency[] memory deps = LibProdTokenParams.tokenDependencies();
        string[] memory networks = LibStoxDeployNetworks.deploymentNetworks();
        assertEq(deps.length, 3 + networks.length, "dependencies");
        assertEq(deps[0].networks, networks, "factory networks");
        assertEq(deps[0].dependency.deployedAddress, CLONE_FACTORY_V8_ADDRESS, "factory address");
        assertEq(deps[1].networks, networks, "registry networks");
        assertEq(deps[1].dependency.deployedAddress, CONFIG_REGISTRY_ADDRESS, "registry address");
        assertEq(deps[2].networks, networks, "vault networks");
        assertEq(deps[2].dependency.deployedAddress, LibProdDeployV4.STOX_RECEIPT_VAULT_0_1_34, "vault address");
        assertEq(
            deps[2].dependency.codeHash, keccak256(LibProdDeployV4.STOX_RECEIPT_VAULT_RUNTIME_CODE_0_1_34), "vault code"
        );
        assertBeaconPlacements(deps, 3, LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX);
    }

    function testFactoryAndRegistryAreTheV8FactoryThenTheRegistryWithTheirRuntimeCode() external pure {
        DeployDependency[] memory deps = LibProdTokenParams.factoryAndRegistry();
        assertEq(deps.length, 2, "dependencies");
        assertEq(deps[0].deployedAddress, CLONE_FACTORY_V8_ADDRESS, "factory address");
        assertEq(deps[0].codeHash, keccak256(CLONE_FACTORY_V8_RUNTIME_CODE), "factory code");
        assertEq(deps[1].deployedAddress, CONFIG_REGISTRY_ADDRESS, "registry address");
        assertEq(deps[1].codeHash, keccak256(CONFIG_REGISTRY_RUNTIME_CODE), "registry code");
    }

    function testFuzzWrapperDependenciesAreTheV8FactoryAndRegistryTheUpgradeWrapperImplementationAndItsToken(address token)
        external
        pure
    {
        NetworkDependency[] memory deps = LibProdTokenParams.wrapperDependencies(token);
        string[] memory networks = LibStoxDeployNetworks.deploymentNetworks();
        uint256[] memory ids = LibRainDeploy.networkChainIds(LibRainDeploy.declaredNetworkConfigs(networks));
        assertEq(deps.length, 3 + 2 * networks.length, "dependencies");
        assertEq(deps[0].networks, networks, "factory networks");
        assertEq(deps[0].dependency.deployedAddress, CLONE_FACTORY_V8_ADDRESS, "factory address");
        assertEq(deps[0].dependency.codeHash, keccak256(CLONE_FACTORY_V8_RUNTIME_CODE), "factory code");
        assertEq(deps[1].networks, networks, "registry networks");
        assertEq(deps[1].dependency.deployedAddress, CONFIG_REGISTRY_ADDRESS, "registry address");
        assertEq(deps[1].dependency.codeHash, keccak256(CONFIG_REGISTRY_RUNTIME_CODE), "registry code");
        assertEq(deps[2].networks, networks, "wrapper networks");
        assertEq(deps[2].dependency.deployedAddress, LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_0_1_34, "wrapper address");
        assertEq(
            deps[2].dependency.codeHash,
            keccak256(LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_RUNTIME_CODE_0_1_34),
            "wrapper code"
        );
        assertBeaconPlacements(deps, 3, LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX);
        for (uint256 i = 0; i < networks.length; i++) {
            NetworkDependency memory tokenDep = deps[3 + networks.length + i];
            assertEq(tokenDep.networks.length, 1, networks[i]);
            assertEq(tokenDep.networks[0], networks[i], networks[i]);
            assertEq(tokenDep.dependency.deployedAddress, token, networks[i]);
            assertEq(
                tokenDep.dependency.codeHash,
                keccak256(
                    LibBeaconInvariants.registryBeaconProxyRuntimeCode(
                        LibBeaconInvariants.prodDerivedBeaconsForChainId(
                            ids[i]
                        )[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX]
                    )
                ),
                networks[i]
            );
        }
    }

    function testEachRowsDeployStepLandsItsTokenAtItsAddress() external {
        vm.chainId(LibSafeInvariants.BASE_CHAIN_ID);
        (IAuthorizeV1 usAuthorizer, IAuthorizeV1 euAuthorizer) = LibTestTokenEnvironment.deploy(vm, US_OWNER, EU_OWNER);

        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        uint256 productionTokenCount = LibProdTokenConfig.productionTokenConfigs().length;
        RegistryBeaconProxyParams[] memory params = LibProdTokenParams.tokenParams(configs);
        for (uint256 i = 0; i < params.length; i++) {
            address deployed = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStep(
                vm, "base", DEPLOYER, abi.encode(params[i])
            );
            assertEq(
                deployed, LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(params[i]), "address"
            );
            assertEq(deployed.code, params[i].beaconPerNetwork[0].proxyRuntimeCode, "runtime code");

            StoxReceiptVault token = StoxReceiptVault(payable(deployed));
            bool us = configs[i].region == Region.US;
            bool inSnapshot = i < productionTokenCount;
            assertEq(
                token.name(),
                string.concat(inSnapshot ? configs[i].underlyingName : configs[i].listingName, ST0X_NAME_SUFFIX),
                "name"
            );
            assertEq(
                token.symbol(), string.concat("t", inSnapshot ? configs[i].ticker : configs[i].listingTicker), "symbol"
            );
            assertEq(token.owner(), us ? US_OWNER : EU_OWNER, "owner");
            assertEq(address(token.authorizer()), address(us ? usAuthorizer : euAuthorizer), "authorizer");
        }
    }

    function assertBeaconPlacements(NetworkDependency[] memory deps, uint256 offset, uint256 slot) internal pure {
        string[] memory networks = LibStoxDeployNetworks.deploymentNetworks();
        uint256[] memory ids = LibStoxBeaconPerNetwork.chainIds();
        for (uint256 i = 0; i < networks.length; i++) {
            NetworkDependency memory placement = deps[offset + i];
            DeployDependency memory expected = LibStoxBeaconPerNetwork.beaconPlacement(ids[i], slot);
            assertEq(placement.networks.length, 1, networks[i]);
            assertEq(placement.networks[0], networks[i], networks[i]);
            assertEq(placement.dependency.deployedAddress, expected.deployedAddress, networks[i]);
            assertEq(placement.dependency.codeHash, expected.codeHash, networks[i]);
        }
    }
}
