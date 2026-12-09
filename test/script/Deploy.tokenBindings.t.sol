// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeploySuite} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
import {SupportedNetwork} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.56/src/interface/IConfigRegistryV5.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
import {IAuthorizeV1} from "rain-vats-0.2.36/src/interface/IAuthorizeV1.sol";
import {
    OffchainAssetReceiptVaultRbacV1,
    OFFCHAIN_ASSET_RECEIPT_VAULT_RBAC_V1_VALUE_TYPE
} from "rain-vats-0.2.36/src/lib/LibOffchainAssetReceiptVaultRbac.sol";
import {
    VaultBeaconMismatch,
    ReceiptBeaconMismatch,
    RbacOwnerMismatch,
    RbacAuthorizerMismatch,
    WrapperBeaconMismatch
} from "../../script/Deploy.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {
    BeaconCodehashMismatch,
    BeaconImplementationMismatch,
    BeaconImplNotDeployed,
    BeaconNotDeployed,
    BeaconOwnerMismatch,
    LibBeaconInvariants
} from "../../src/lib/LibBeaconInvariants.sol";
<<<<<<< HEAD
import {LibTimelockController} from "rain-deploy-0.1.56/src/lib/LibTimelockController.sol";
=======
import {LibProdDeployCurrent} from "../../src/generated/LibProdDeployCurrent.sol";
import {LibTimelockController} from "rain-deploy-0.1.56/src/lib/LibTimelockController.sol";
>>>>>>> origin/main
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibProdTokenConfig, Region, TokenConfig} from "../../src/lib/LibProdTokenConfig.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibLocalProdState} from "../lib/LibLocalProdState.sol";
import {LibTestDeploy} from "../lib/LibTestDeploy.sol";
import {LibTestTokenRows} from "../lib/LibTestTokenRows.sol";
import {DeployPreDeployCheckHarness} from "./DeployPreDeployCheckHarness.sol";
import {BuildSuitesHarness} from "./BuildSuitesHarness.sol";

contract DeployTokenBindingsTest is Test {
    uint256 internal constant RECEIPT = LibBeaconInvariants.RECEIPT_BEACON_INDEX;
    uint256 internal constant VAULT = LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX;
    uint256 internal constant WRAPPER = LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX;

    DeployPreDeployCheckHarness internal harness;

    BuildSuitesHarness internal build;

    function setUp() external {
        harness = new DeployPreDeployCheckHarness();
        build = new BuildSuitesHarness();
        LibTestDeploy.etchConfigRegistry(vm);
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            LibLocalProdState.beacons(vm, chainIds[i]);
        }
    }

    /// The active chain is `chainId`, its live beacons serving their expected implementations and owned by its
    /// timelock. Every chain but Base shares one beacon set, so its owner is set again per chain.
    function onChain(uint256 chainId) internal {
        vm.chainId(chainId);
        LibLocalProdState.beacons(vm, chainId);
    }

    function liveBeacon(uint256 index) internal view returns (address) {
        return LibBeaconInvariants.prodBeaconsForChainId(block.chainid)[index];
    }

    function liveImplementation(uint256 index) internal view returns (address) {
        return LibBeaconInvariants.prodExpectedImplementationsForChainId(block.chainid)[index];
    }

    function liveCodehash(uint256 index) internal view returns (bytes32) {
        return LibBeaconInvariants.prodBeaconCodehashesForChainId(block.chainid)[index];
    }

    function chainTimelock() internal view returns (address) {
        return LibTimelockInvariants.timelockForChainId(block.chainid);
    }

    function assumeNoLiveBeacon(address candidate, uint256 index) internal view {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            vm.assume(candidate != LibBeaconInvariants.prodBeaconsForChainId(chainIds[i])[index]);
        }
    }

    function assumeNoChainTimelock(address candidate) internal pure {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            vm.assume(candidate != LibTimelockInvariants.timelockForChainId(chainIds[i]));
        }
    }

    /// Deploys the active chain's governance timelock with its Safe as proposer.
    function deployChainTimelock() internal {
        LibLocalProdState.timelock(vm, block.chainid);
    }

    function bindAddress(bytes32 name, address value) internal {
        LibTestDeploy.bind(vm, LibRegistryAuthority.ROOT_AUTHORITY, name, "address", abi.encode(value));
    }

    function bindRbac(bytes32 name, address owner, address authorizer) internal {
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            name,
            OFFCHAIN_ASSET_RECEIPT_VAULT_RBAC_V1_VALUE_TYPE,
            abi.encode(OffchainAssetReceiptVaultRbacV1({owner: owner, authorizer: IAuthorizeV1(authorizer)}))
        );
    }

    function bindLiveBeacons() internal {
        bindAddress(LibStoxConfig.VAULT_BEACON_NAME, liveBeacon(VAULT));
        bindAddress(LibStoxConfig.RECEIPT_BEACON_NAME, liveBeacon(RECEIPT));
    }

    function bindPinned() internal {
        bindLiveBeacons();
        bindRbac(LibStoxConfig.RBAC_US_NAME, chainTimelock(), pinnedAuthorizer(Region.US, block.chainid));
        bindRbac(LibStoxConfig.RBAC_EU_NAME, chainTimelock(), pinnedAuthorizer(Region.EU, block.chainid));
    }

    function rbacName(Region region) internal pure returns (bytes32) {
        return region == Region.US ? LibStoxConfig.RBAC_US_NAME : LibStoxConfig.RBAC_EU_NAME;
    }

    function pinnedAuthorizer(Region region, uint256 chainId) internal pure returns (address) {
        return region == Region.US
            ? LibAuthoriserInvariants.authoriserForChainId(chainId)
            : LibAuthoriserInvariants.euAuthoriserForChainId(chainId);
    }

    function testTokensRefuseUnboundVaultBeacon() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = build.candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        IConfigRegistryV5.NameNotRegistered.selector,
                        LibRegistryAuthority.ROOT_AUTHORITY,
                        LibStoxConfig.VAULT_BEACON_NAME
                    )
                );
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
        }
    }

    function testTokensRefuseUnboundReceiptBeacon() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = build.candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindAddress(LibStoxConfig.VAULT_BEACON_NAME, liveBeacon(VAULT));
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        IConfigRegistryV5.NameNotRegistered.selector,
                        LibRegistryAuthority.ROOT_AUTHORITY,
                        LibStoxConfig.RECEIPT_BEACON_NAME
                    )
                );
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseUnboundRegionRbac() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = build.candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindLiveBeacons();
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        IConfigRegistryV5.NameNotRegistered.selector,
                        LibRegistryAuthority.ROOT_AUTHORITY,
                        rbacName(configs[j].region)
                    )
                );
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function oneRowPerRegion(uint256 usSeed, uint256 euSeed) internal pure returns (TokenConfig[] memory) {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        uint256 usCount = 0;
        for (uint256 i = 0; i < configs.length; i++) {
            if (configs[i].region == Region.US) {
                usCount++;
            }
        }
        uint256 usPick = bound(usSeed, 0, usCount - 1);
        uint256 euPick = bound(euSeed, 0, configs.length - usCount - 1);
        TokenConfig[] memory sample = new TokenConfig[](2);
        uint256 usSeen = 0;
        uint256 euSeen = 0;
        for (uint256 i = 0; i < configs.length; i++) {
            if (configs[i].region == Region.US) {
                if (usSeen++ == usPick) {
                    sample[0] = configs[i];
                }
            } else if (euSeen++ == euPick) {
                sample[1] = configs[i];
            }
        }
        return sample;
    }

    /// A US token on 0G is checked against the pinned 0G clone, so an RBAC
    /// binding of the zero address is refused as a mismatch with the pin.
    function testUsTokenOnZerogRefusesAZeroAuthoriserBinding() external {
        TokenConfig[] memory us = new TokenConfig[](1);
        us[0] = oneRowPerRegion(0, 0)[0];
<<<<<<< HEAD
        DeploySuite[] memory tokens = harness.declaredTokenSuites(us);
        onChain(LibSafeInvariants.ZEROG_CHAIN_ID);
        bindLiveBeacons();
        bindRbac(LibStoxConfig.RBAC_US_NAME, chainTimelock(), address(0));
=======
        DeploySuite[] memory tokens = build.candidateTokenSuites(us);
        vm.chainId(LibSafeInvariants.ZEROG_CHAIN_ID);
        bindPinnedBeacons();
        bindRbac(LibStoxConfig.RBAC_US_NAME, LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK, address(0));
>>>>>>> origin/main
        vm.expectRevert(
            abi.encodeWithSelector(
                RbacAuthorizerMismatch.selector,
                LibStoxConfig.RBAC_US_NAME,
                address(0),
                LibAuthoriserInvariants.authoriserForChainId(LibSafeInvariants.ZEROG_CHAIN_ID)
            )
        );
        harness.exposedPreDeployCheck(
            tokens[0], SupportedNetwork(LibStoxDeployNetworks.ZEROG, LibSafeInvariants.ZEROG_CHAIN_ID, "", "")
        );
    }

    function testTokensRefuseOtherVaultBeacon(address wrong, uint256 usSeed, uint256 euSeed) external {
<<<<<<< HEAD
        assumeNoLiveBeacon(wrong, VAULT);
        DeploySuite[] memory tokens = harness.declaredTokenSuites(oneRowPerRegion(usSeed, euSeed));
=======
        vm.assume(wrong != LibProdTokenParams.vaultBeacon());
        DeploySuite[] memory tokens = build.candidateTokenSuites(oneRowPerRegion(usSeed, euSeed));
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            bindPinned();
            bindAddress(LibStoxConfig.VAULT_BEACON_NAME, wrong);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(abi.encodeWithSelector(VaultBeaconMismatch.selector, wrong, liveBeacon(VAULT)));
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
        }
    }

    function testTokensRefuseAVaultBeaconServingAnotherImplementation(
        address implementation,
        uint256 usSeed,
        uint256 euSeed
    ) external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            vm.assume(implementation != LibBeaconInvariants.prodExpectedImplementationsForChainId(chainIds[i])[VAULT]);
        }
        assumeNotPrecompile(implementation);
        assumeNotForgeAddress(implementation);
<<<<<<< HEAD
        if (implementation.code.length == 0) {
            vm.etch(implementation, hex"00");
        }
        DeploySuite[] memory tokens = harness.declaredTokenSuites(oneRowPerRegion(usSeed, euSeed));
=======
        placeOwnedBeacon(
            LibProdTokenParams.vaultBeacon(), implementation, LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK
        );
        DeploySuite[] memory tokens = build.candidateTokenSuites(oneRowPerRegion(usSeed, euSeed));
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            UpgradeableBeacon beacon = UpgradeableBeacon(liveBeacon(VAULT));
            vm.prank(beacon.owner());
            beacon.upgradeTo(implementation);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        BeaconImplementationMismatch.selector,
                        address(beacon),
                        liveImplementation(VAULT),
                        implementation
                    )
                );
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseAVaultBeaconOwnedByAnother(address owner, uint256 usSeed, uint256 euSeed) external {
<<<<<<< HEAD
        assumeNoChainTimelock(owner);
        DeploySuite[] memory tokens = harness.declaredTokenSuites(oneRowPerRegion(usSeed, euSeed));
=======
        vm.assume(owner != LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK);
        UpgradeableBeacon beacon = UpgradeableBeacon(LibProdTokenParams.vaultBeacon());
        vm.prank(LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK);
        if (owner == address(0)) {
            beacon.renounceOwnership();
        } else {
            beacon.transferOwnership(owner);
        }
        DeploySuite[] memory tokens = build.candidateTokenSuites(oneRowPerRegion(usSeed, euSeed));
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            UpgradeableBeacon beacon = UpgradeableBeacon(liveBeacon(VAULT));
            vm.prank(beacon.owner());
            if (owner == address(0)) {
                beacon.renounceOwnership();
            } else {
                beacon.transferOwnership(owner);
            }
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(BeaconOwnerMismatch.selector, address(beacon), chainTimelock(), owner)
                );
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    /// Other code over the pinned owner and implementation storage is refused with its hash.
    function testTokensRefuseAVaultBeaconWithOtherCode(bytes memory code, uint256 usSeed, uint256 euSeed) external {
<<<<<<< HEAD
        vm.assume(code.length > 0);
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            vm.assume(keccak256(code) != LibBeaconInvariants.prodBeaconCodehashesForChainId(chainIds[i])[VAULT]);
        }
        DeploySuite[] memory tokens = harness.declaredTokenSuites(oneRowPerRegion(usSeed, euSeed));
=======
        vm.assume(code.length > 0 && keccak256(code) != LibProdDeployCurrent.STOX_RECEIPT_VAULT_BEACON_CODEHASH);
        vm.etch(LibProdTokenParams.vaultBeacon(), code);
        DeploySuite[] memory tokens = build.candidateTokenSuites(oneRowPerRegion(usSeed, euSeed));
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            vm.etch(liveBeacon(VAULT), code);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        BeaconCodehashMismatch.selector, liveBeacon(VAULT), liveCodehash(VAULT), keccak256(code)
                    )
                );
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseAVaultBeaconWithNoCode() external {
<<<<<<< HEAD
        DeploySuite[] memory tokens = harness.declaredTokenSuites(LibProdTokenConfig.testTokenConfigs());
=======
        vm.etch(LibProdTokenParams.vaultBeacon(), "");
        DeploySuite[] memory tokens = build.candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            vm.etch(liveBeacon(VAULT), "");
            vm.expectRevert(abi.encodeWithSelector(BeaconNotDeployed.selector, liveBeacon(VAULT)));
            harness.exposedPreDeployCheck(tokens[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseAVaultBeaconServingAnImplementationWithNoCode() external {
<<<<<<< HEAD
        DeploySuite[] memory tokens = harness.declaredTokenSuites(LibProdTokenConfig.testTokenConfigs());
=======
        vm.etch(LibProdDeployCurrent.STOX_RECEIPT_VAULT, "");
        DeploySuite[] memory tokens = build.candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            vm.etch(liveImplementation(VAULT), "");
            vm.expectRevert(
                abi.encodeWithSelector(BeaconImplNotDeployed.selector, liveBeacon(VAULT), liveImplementation(VAULT))
            );
            harness.exposedPreDeployCheck(tokens[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseOtherReceiptBeacon(address wrong, uint256 usSeed, uint256 euSeed) external {
<<<<<<< HEAD
        assumeNoLiveBeacon(wrong, RECEIPT);
        DeploySuite[] memory tokens = harness.declaredTokenSuites(oneRowPerRegion(usSeed, euSeed));
=======
        vm.assume(wrong != LibProdDeployCurrent.STOX_RECEIPT_BEACON);
        DeploySuite[] memory tokens = build.candidateTokenSuites(oneRowPerRegion(usSeed, euSeed));
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            bindAddress(LibStoxConfig.RECEIPT_BEACON_NAME, wrong);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(abi.encodeWithSelector(ReceiptBeaconMismatch.selector, wrong, liveBeacon(RECEIPT)));
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseOtherRbacOwner(address owner, uint256 usSeed, uint256 euSeed) external {
        assumeNoChainTimelock(owner);
        TokenConfig[] memory configs = oneRowPerRegion(usSeed, euSeed);
        DeploySuite[] memory tokens = build.candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            uint256 chainId = networks[i].chainId;
            onChain(chainId);
            bindLiveBeacons();
            bindRbac(LibStoxConfig.RBAC_US_NAME, owner, pinnedAuthorizer(Region.US, chainId));
            bindRbac(LibStoxConfig.RBAC_EU_NAME, owner, pinnedAuthorizer(Region.EU, chainId));
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        RbacOwnerMismatch.selector, rbacName(configs[j].region), owner, chainTimelock()
                    )
                );
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseOtherRbacAuthorizer(address authorizer, uint256 usSeed, uint256 euSeed) external {
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.assume(authorizer != pinnedAuthorizer(Region.US, networks[i].chainId));
            vm.assume(authorizer != pinnedAuthorizer(Region.EU, networks[i].chainId));
        }
        TokenConfig[] memory configs = oneRowPerRegion(usSeed, euSeed);
        DeploySuite[] memory tokens = build.candidateTokenSuites(configs);
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            uint256 chainId = networks[i].chainId;
            onChain(chainId);
            bindLiveBeacons();
            bindRbac(LibStoxConfig.RBAC_US_NAME, chainTimelock(), authorizer);
            bindRbac(LibStoxConfig.RBAC_EU_NAME, chainTimelock(), authorizer);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        RbacAuthorizerMismatch.selector,
                        rbacName(configs[j].region),
                        authorizer,
                        pinnedAuthorizer(configs[j].region, chainId)
                    )
                );
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseOtherRegionAuthoriser() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = build.candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            uint256 chainId = networks[i].chainId;
            onChain(chainId);
            bindLiveBeacons();
            bindRbac(LibStoxConfig.RBAC_US_NAME, chainTimelock(), pinnedAuthorizer(Region.EU, chainId));
            bindRbac(LibStoxConfig.RBAC_EU_NAME, chainTimelock(), pinnedAuthorizer(Region.US, chainId));
            for (uint256 j = 0; j < tokens.length; j++) {
                Region region = configs[j].region;
                Region other = region == Region.US ? Region.EU : Region.US;
                vm.expectRevert(
                    abi.encodeWithSelector(
                        RbacAuthorizerMismatch.selector,
                        rbacName(region),
                        pinnedAuthorizer(other, chainId),
                        pinnedAuthorizer(region, chainId)
                    )
                );
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensIgnoreOtherRegionRbac() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = build.candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            deployChainTimelock();
            for (uint256 j = 0; j < tokens.length; j++) {
                bindPinned();
                Region other = configs[j].region == Region.US ? Region.EU : Region.US;
                bindRbac(rbacName(other), address(0), address(0));
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensAcceptPinnedBindings() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = build.candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            deployChainTimelock();
            for (uint256 j = 0; j < tokens.length; j++) {
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    /// With every binding right but no timelock at its address, the tokens are refused.
    function testTokensRefuseAnUndeployedGovernanceTimelock() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = build.candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(LibTimelockController.TimelockNotDeployed.selector, chainTimelock())
                );
                harness.exposedPreDeployCheck(tokens[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    /// Other code at the governance timelock's address is refused, with its hash.
    function testTokensRefuseAGovernanceTimelockWithOtherCode() external {
        bytes memory code = hex"00";
<<<<<<< HEAD
        DeploySuite[] memory tokens = harness.declaredTokenSuites(LibProdTokenConfig.testTokenConfigs());
=======
        TokenConfig[] memory configs = LibProdTokenConfig.testTokenConfigs();
        DeploySuite[] memory tokens = build.candidateTokenSuites(configs);
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            vm.etch(chainTimelock(), code);
            vm.expectRevert(
                abi.encodeWithSelector(
                    LibTimelockController.TimelockCodehashMismatch.selector,
                    chainTimelock(),
                    LibTimelockInvariants.timelockCodehash(chainTimelock()),
                    keccak256(code)
                )
            );
            harness.exposedPreDeployCheck(tokens[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    /// A timelock with the pinned code but another proposer than the chain's Safe is refused.
    function testTokensRefuseAGovernanceTimelockWithAnotherProposer(address proposer) external {
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
<<<<<<< HEAD
        for (uint256 i = 0; i < networks.length; i++) {
            vm.assume(proposer != LibSafeInvariants.safeForChainId(networks[i].chainId));
        }
        vm.assume(proposer != address(0));
        DeploySuite[] memory tokens = harness.declaredTokenSuites(LibProdTokenConfig.testTokenConfigs());
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            deployChainTimelock();
            address safe = LibSafeInvariants.safeForChainId(block.chainid);
            vm.startPrank(chainTimelock());
            IAccessControl(chainTimelock()).revokeRole(LibTimelockInvariants.TIMELOCK_PROPOSER_ROLE, safe);
            IAccessControl(chainTimelock()).grantRole(LibTimelockInvariants.TIMELOCK_PROPOSER_ROLE, proposer);
            vm.stopPrank();
            vm.expectRevert(
                abi.encodeWithSelector(
                    LibTimelockController.TimelockMissingRole.selector,
                    chainTimelock(),
                    LibTimelockInvariants.TIMELOCK_PROPOSER_ROLE,
                    safe
                )
            );
            harness.exposedPreDeployCheck(tokens[0], networks[i]);
            vm.revertToState(snapshot);
        }
=======
        address safe = LibSafeInvariants.safeForChainId(networks[0].chainId);
        vm.assume(proposer != safe && proposer != address(0));
        DeploySuite[] memory tokens = build.candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
        vm.chainId(networks[0].chainId);
        bindPinned(networks[0].chainId);
        deployTimelock(proposer);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockMissingRole.selector,
                LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK,
                LibTimelockInvariants.TIMELOCK_PROPOSER_ROLE,
                safe
            )
        );
        harness.exposedPreDeployCheck(tokens[0], networks[0]);
>>>>>>> origin/main
    }

    /// The binding checks run first: with the timelock missing too, an unbound vault beacon is what the operator sees.
    function testTokensReportTheBindingBeforeTheTimelock() external {
<<<<<<< HEAD
        DeploySuite[] memory tokens = harness.declaredTokenSuites(LibProdTokenConfig.testTokenConfigs());
=======
        TokenConfig[] memory configs = LibProdTokenConfig.testTokenConfigs();
        DeploySuite[] memory tokens = build.candidateTokenSuites(configs);
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            vm.expectRevert(
                abi.encodeWithSelector(
                    IConfigRegistryV5.NameNotRegistered.selector,
                    LibRegistryAuthority.ROOT_AUTHORITY,
                    LibStoxConfig.VAULT_BEACON_NAME
                )
            );
            harness.exposedPreDeployCheck(tokens[0], networks[i]);
        }
    }

    function testWrappersRefuseUnboundWrapperBeacon() external {
        DeploySuite[] memory wrappers = build.candidateWrapperSuites(LibTestTokenRows.allRows());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            bindPinned();
            for (uint256 j = 0; j < wrappers.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        IConfigRegistryV5.NameNotRegistered.selector,
                        LibRegistryAuthority.ROOT_AUTHORITY,
                        LibStoxConfig.WRAPPER_BEACON_NAME
                    )
                );
                harness.exposedPreDeployCheck(wrappers[j], networks[i]);
            }
        }
    }

    function testWrappersRefuseOtherWrapperBeacon(address wrong, uint256 usSeed, uint256 euSeed) external {
<<<<<<< HEAD
        assumeNoLiveBeacon(wrong, WRAPPER);
        DeploySuite[] memory wrappers = harness.declaredWrapperSuites(oneRowPerRegion(usSeed, euSeed));
=======
        vm.assume(wrong != LibProdTokenParams.wrapperBeacon());
        DeploySuite[] memory wrappers = build.candidateWrapperSuites(oneRowPerRegion(usSeed, euSeed));
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            bindPinned();
            bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, wrong);
            for (uint256 j = 0; j < wrappers.length; j++) {
                vm.expectRevert(abi.encodeWithSelector(WrapperBeaconMismatch.selector, wrong, liveBeacon(WRAPPER)));
                harness.exposedPreDeployCheck(wrappers[j], networks[i]);
            }
        }
    }

    /// The wrapper beacon is the only binding a wrapper reads, so the token bindings stay unbound.
    function testWrappersAcceptPinnedWrapperBeacon() external {
        DeploySuite[] memory wrappers = build.candidateWrapperSuites(LibTestTokenRows.allRows());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, liveBeacon(WRAPPER));
            deployChainTimelock();
            for (uint256 j = 0; j < wrappers.length; j++) {
                harness.exposedPreDeployCheck(wrappers[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    /// With the wrapper beacon right but no timelock at its address, the wrappers are refused.
    function testWrappersRefuseAnUndeployedGovernanceTimelock() external {
        DeploySuite[] memory wrappers = build.candidateWrapperSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, liveBeacon(WRAPPER));
            vm.expectRevert(abi.encodeWithSelector(LibTimelockController.TimelockNotDeployed.selector, chainTimelock()));
            harness.exposedPreDeployCheck(wrappers[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    /// A live receipt beacon owned by anyone but the chain's timelock is refused: its owner upgrades every receipt.
    function testTokensRefuseAReceiptBeaconWithAnotherOwner(address owner) external {
<<<<<<< HEAD
        assumeNoChainTimelock(owner);
        vm.assume(owner != address(0));
        DeploySuite[] memory tokens = harness.declaredTokenSuites(LibProdTokenConfig.testTokenConfigs());
=======
        vm.assume(owner != LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK && owner != address(0));
        placeOwnedBeacon(LibProdDeployCurrent.STOX_RECEIPT_BEACON, LibProdDeployCurrent.STOX_RECEIPT, owner);
        DeploySuite[] memory tokens = build.candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            UpgradeableBeacon beacon = UpgradeableBeacon(liveBeacon(RECEIPT));
            vm.prank(beacon.owner());
            beacon.transferOwnership(owner);
            vm.expectRevert(
                abi.encodeWithSelector(BeaconOwnerMismatch.selector, address(beacon), chainTimelock(), owner)
            );
            harness.exposedPreDeployCheck(tokens[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    /// A live wrapper beacon owned by anyone but the chain's timelock is refused: its owner upgrades every wrapper.
    function testWrappersRefuseAWrapperBeaconWithAnotherOwner(address owner) external {
<<<<<<< HEAD
        assumeNoChainTimelock(owner);
        vm.assume(owner != address(0));
        DeploySuite[] memory wrappers = harness.declaredWrapperSuites(LibProdTokenConfig.testTokenConfigs());
=======
        vm.assume(owner != LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK && owner != address(0));
        placeOwnedBeacon(LibProdTokenParams.wrapperBeacon(), LibProdDeployCurrent.STOX_WRAPPED_TOKEN_VAULT, owner);
        DeploySuite[] memory wrappers = build.candidateWrapperSuites(LibProdTokenConfig.testTokenConfigs());
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, liveBeacon(WRAPPER));
            UpgradeableBeacon beacon = UpgradeableBeacon(liveBeacon(WRAPPER));
            vm.prank(beacon.owner());
            beacon.transferOwnership(owner);
            vm.expectRevert(
                abi.encodeWithSelector(BeaconOwnerMismatch.selector, address(beacon), chainTimelock(), owner)
            );
            harness.exposedPreDeployCheck(wrappers[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    /// A live receipt beacon address holding other code is refused: the receipt beacon is not a token-suite
    /// dependency, so the pre-flight checks its code itself.
    function testTokensRefuseAReceiptBeaconWithOtherCode() external {
<<<<<<< HEAD
        DeploySuite[] memory tokens = harness.declaredTokenSuites(LibProdTokenConfig.testTokenConfigs());
=======
        vm.etch(LibProdDeployCurrent.STOX_RECEIPT_BEACON, hex"00");
        DeploySuite[] memory tokens = build.candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            vm.etch(liveBeacon(RECEIPT), hex"00");
            vm.expectRevert(
                abi.encodeWithSelector(
                    BeaconCodehashMismatch.selector, liveBeacon(RECEIPT), liveCodehash(RECEIPT), keccak256(hex"00")
                )
            );
            harness.exposedPreDeployCheck(tokens[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseAReceiptBeaconWithNoCode() external {
<<<<<<< HEAD
        DeploySuite[] memory tokens = harness.declaredTokenSuites(LibProdTokenConfig.testTokenConfigs());
=======
        vm.etch(LibProdDeployCurrent.STOX_RECEIPT_BEACON, "");
        DeploySuite[] memory tokens = build.candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            vm.etch(liveBeacon(RECEIPT), "");
            vm.expectRevert(abi.encodeWithSelector(BeaconNotDeployed.selector, liveBeacon(RECEIPT)));
            harness.exposedPreDeployCheck(tokens[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    function testWrappersRefuseAWrapperBeaconServingOtherImplementation() external {
<<<<<<< HEAD
        DeploySuite[] memory wrappers = harness.declaredWrapperSuites(LibProdTokenConfig.testTokenConfigs());
=======
        address other = LibProdDeployCurrent.STOX_RECEIPT_VAULT;
        placeOwnedBeacon(LibProdTokenParams.wrapperBeacon(), other, LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK);
        DeploySuite[] memory wrappers = build.candidateWrapperSuites(LibProdTokenConfig.testTokenConfigs());
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, liveBeacon(WRAPPER));
            address other = liveImplementation(VAULT);
            UpgradeableBeacon beacon = UpgradeableBeacon(liveBeacon(WRAPPER));
            vm.prank(beacon.owner());
            beacon.upgradeTo(other);
            vm.expectRevert(
                abi.encodeWithSelector(
                    BeaconImplementationMismatch.selector, address(beacon), liveImplementation(WRAPPER), other
                )
            );
            harness.exposedPreDeployCheck(wrappers[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    function testWrappersRefuseAWrapperBeaconWithOtherCode() external {
<<<<<<< HEAD
        DeploySuite[] memory wrappers = harness.declaredWrapperSuites(LibProdTokenConfig.testTokenConfigs());
=======
        vm.etch(LibProdTokenParams.wrapperBeacon(), hex"00");
        DeploySuite[] memory wrappers = build.candidateWrapperSuites(LibProdTokenConfig.testTokenConfigs());
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, liveBeacon(WRAPPER));
            vm.etch(liveBeacon(WRAPPER), hex"00");
            vm.expectRevert(
                abi.encodeWithSelector(
                    BeaconCodehashMismatch.selector, liveBeacon(WRAPPER), liveCodehash(WRAPPER), keccak256(hex"00")
                )
            );
            harness.exposedPreDeployCheck(wrappers[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    function testWrappersRefuseAWrapperBeaconWithNoCode() external {
<<<<<<< HEAD
        DeploySuite[] memory wrappers = harness.declaredWrapperSuites(LibProdTokenConfig.testTokenConfigs());
=======
        vm.etch(LibProdTokenParams.wrapperBeacon(), "");
        DeploySuite[] memory wrappers = build.candidateWrapperSuites(LibProdTokenConfig.testTokenConfigs());
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, liveBeacon(WRAPPER));
            vm.etch(liveBeacon(WRAPPER), "");
            vm.expectRevert(abi.encodeWithSelector(BeaconNotDeployed.selector, liveBeacon(WRAPPER)));
            harness.exposedPreDeployCheck(wrappers[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    function testWrappersRefuseAWrapperBeaconServingAnImplementationWithNoCode() external {
<<<<<<< HEAD
        DeploySuite[] memory wrappers = harness.declaredWrapperSuites(LibProdTokenConfig.testTokenConfigs());
=======
        vm.etch(LibProdDeployCurrent.STOX_WRAPPED_TOKEN_VAULT, "");
        DeploySuite[] memory wrappers = build.candidateWrapperSuites(LibProdTokenConfig.testTokenConfigs());
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, liveBeacon(WRAPPER));
            vm.etch(liveImplementation(WRAPPER), "");
            vm.expectRevert(
                abi.encodeWithSelector(BeaconImplNotDeployed.selector, liveBeacon(WRAPPER), liveImplementation(WRAPPER))
            );
            harness.exposedPreDeployCheck(wrappers[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseAReceiptBeaconServingOtherImplementation() external {
<<<<<<< HEAD
        DeploySuite[] memory tokens = harness.declaredTokenSuites(LibProdTokenConfig.testTokenConfigs());
=======
        address other = LibProdDeployCurrent.STOX_RECEIPT_VAULT;
        placeOwnedBeacon(LibProdDeployCurrent.STOX_RECEIPT_BEACON, other, LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK);
        DeploySuite[] memory tokens = build.candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            address other = liveImplementation(VAULT);
            UpgradeableBeacon beacon = UpgradeableBeacon(liveBeacon(RECEIPT));
            vm.prank(beacon.owner());
            beacon.upgradeTo(other);
            vm.expectRevert(
                abi.encodeWithSelector(
                    BeaconImplementationMismatch.selector, address(beacon), liveImplementation(RECEIPT), other
                )
            );
            harness.exposedPreDeployCheck(tokens[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseAReceiptBeaconServingAnImplementationWithNoCode() external {
<<<<<<< HEAD
        DeploySuite[] memory tokens = harness.declaredTokenSuites(LibProdTokenConfig.testTokenConfigs());
=======
        vm.etch(LibProdDeployCurrent.STOX_RECEIPT, "");
        DeploySuite[] memory tokens = build.candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
>>>>>>> origin/main
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onChain(networks[i].chainId);
            bindPinned();
            vm.etch(liveImplementation(RECEIPT), "");
            vm.expectRevert(
                abi.encodeWithSelector(BeaconImplNotDeployed.selector, liveBeacon(RECEIPT), liveImplementation(RECEIPT))
            );
            harness.exposedPreDeployCheck(tokens[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }
}
