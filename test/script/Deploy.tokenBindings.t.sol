// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeploySuite} from "rain-deploy-0.1.62/src/abstract/RainDeploySuitesBase.sol";
import {SupportedNetwork} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.62/src/interface/IConfigRegistryV5.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.62/src/lib/LibRegistryAuthority.sol";
import {IAuthorizeV1} from "rain-vats-0.2.42/src/interface/IAuthorizeV1.sol";
import {
    OffchainAssetReceiptVaultRbacV1,
    OFFCHAIN_ASSET_RECEIPT_VAULT_RBAC_V1_VALUE_TYPE
} from "rain-vats-0.2.42/src/lib/LibOffchainAssetReceiptVaultRbac.sol";
import {
    VaultBeaconMismatch,
    ReceiptBeaconMismatch,
    RbacOwnerMismatch,
    RbacAuthorizerMismatch,
    WrapperBeaconMismatch
} from "../../script/Deploy.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {
    BeaconCodehashMismatch,
    BeaconImplementationMismatch,
    BeaconImplNotDeployed,
    BeaconNotDeployed,
    BeaconOwnerMismatch,
    LibBeaconInvariants
} from "../../src/lib/LibBeaconInvariants.sol";
import {LibProdDeployCurrent} from "../../src/generated/LibProdDeployCurrent.sol";
import {LibTimelockController} from "rain-deploy-0.1.62/src/lib/LibTimelockController.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibTestBeaconInitialOwnerBind} from "../lib/LibTestBeaconInitialOwnerBind.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibLiveBeaconUpgrade} from "../../src/lib/LibLiveBeaconUpgrade.sol";
import {LibProdTokenConfig, Region, TokenConfig} from "../../src/lib/LibProdTokenConfig.sol";
import {LibProdTokenParams} from "../../src/lib/LibProdTokenParams.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibLocalProdState} from "../lib/LibLocalProdState.sol";
import {LibTestDeploy} from "../lib/LibTestDeploy.sol";
import {LibTestTokenRows} from "../lib/LibTestTokenRows.sol";
import {DeployPreDeployCheckHarness} from "./DeployPreDeployCheckHarness.sol";
import {BuildSuitesHarness} from "./BuildSuitesHarness.sol";

contract DeployTokenBindingsTest is Test, BuildSuitesHarness {
    DeployPreDeployCheckHarness internal harness;

    function setUp() external {
        harness = new DeployPreDeployCheckHarness();
        LibTestDeploy.etchConfigRegistry(vm);
    }

    /// `chainId` active, with its live beacons upgraded to the `LibLiveBeaconUpgrade` implementations and owned by
    /// its timelock.
    function onNetwork(uint256 chainId) internal {
        vm.chainId(chainId);
        LibLocalProdState.upgradedBeacons(vm, chainId);
    }

    /// The active chain's live beacon at `slot`.
    function liveBeacon(uint256 slot) internal view returns (address) {
        return LibBeaconInvariants.prodBeaconsForChainId(block.chainid)[slot];
    }

    /// The implementation the live beacons at `slot` are upgraded to.
    function upgrade(uint256 slot) internal pure returns (address) {
        return LibLiveBeaconUpgrade.implementations()[slot];
    }

    function beaconCodehash(uint256 slot) internal view returns (bytes32) {
        return LibBeaconInvariants.prodBeaconCodehashesForChainId(block.chainid)[slot];
    }

    function chainTimelock() internal view returns (address) {
        return LibTimelockInvariants.timelockForChainId(block.chainid);
    }

    /// The live beacon at `slot` upgraded by its owner to `implementation`, given code if it has none.
    function upgradeLiveBeacon(uint256 slot, address implementation) internal {
        if (implementation.code.length == 0) {
            vm.etch(implementation, hex"00");
        }
        UpgradeableBeacon beacon = UpgradeableBeacon(liveBeacon(slot));
        vm.prank(chainTimelock());
        beacon.upgradeTo(implementation);
    }

    /// The live beacon at `slot` handed by its owner to `owner`, renounced for the zero address.
    function transferLiveBeacon(uint256 slot, address owner) internal {
        UpgradeableBeacon beacon = UpgradeableBeacon(liveBeacon(slot));
        vm.prank(chainTimelock());
        if (owner == address(0)) {
            beacon.renounceOwnership();
        } else {
            beacon.transferOwnership(owner);
        }
    }

    /// Whether `account` is any deployment chain's live beacon at `slot`.
    function isAnyLiveBeacon(address account, uint256 slot) internal pure returns (bool) {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            if (account == LibBeaconInvariants.prodDerivedBeaconsForChainId(chainIds[i])[slot]) return true;
        }
        return false;
    }

    /// Whether `account` is any deployment chain's timelock.
    function isAnyChainTimelock(address account) internal pure returns (bool) {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            if (account == LibTimelockInvariants.timelockForChainId(chainIds[i])) return true;
        }
        return false;
    }

    /// Deploys the governance timelock with `proposer` as its proposer.
    function deployTimelock(address proposer) internal {
        LibTestBeaconInitialOwnerBind.deployTimelock(vm, proposer);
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

    function bindPinnedBeacons() internal {
        bindAddress(LibStoxConfig.VAULT_BEACON_NAME, LibProdTokenParams.vaultBeacon());
        bindAddress(LibStoxConfig.RECEIPT_BEACON_NAME, liveBeacon(LibBeaconInvariants.RECEIPT_BEACON_INDEX));
    }

    function bindPinned(uint256 chainId) internal {
        bindPinnedBeacons();
        bindRbac(
            LibStoxConfig.RBAC_US_NAME,
            chainTimelock(),
            LibAuthoriserInvariants.authoriserForChainId(chainId)
        );
        bindRbac(
            LibStoxConfig.RBAC_EU_NAME,
            chainTimelock(),
            LibAuthoriserInvariants.euAuthoriserForChainId(chainId)
        );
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
        DeploySuite[] memory tokens = candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        IConfigRegistryV5.NameNotRegistered.selector,
                        LibRegistryAuthority.ROOT_AUTHORITY,
                        LibStoxConfig.VAULT_BEACON_NAME
                    )
                );
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseUnboundReceiptBeacon() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            bindAddress(LibStoxConfig.VAULT_BEACON_NAME, LibProdTokenParams.vaultBeacon());
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        IConfigRegistryV5.NameNotRegistered.selector,
                        LibRegistryAuthority.ROOT_AUTHORITY,
                        LibStoxConfig.RECEIPT_BEACON_NAME
                    )
                );
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseUnboundRegionRbac() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            bindPinnedBeacons();
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        IConfigRegistryV5.NameNotRegistered.selector,
                        LibRegistryAuthority.ROOT_AUTHORITY,
                        rbacName(configs[j].region)
                    )
                );
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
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
        DeploySuite[] memory tokens = candidateTokenSuites(us);
        onNetwork(LibSafeInvariants.ZEROG_CHAIN_ID);
        bindPinnedBeacons();
        bindRbac(LibStoxConfig.RBAC_US_NAME, chainTimelock(), address(0));
        vm.expectRevert(
            abi.encodeWithSelector(
                RbacAuthorizerMismatch.selector,
                LibStoxConfig.RBAC_US_NAME,
                address(0),
                LibAuthoriserInvariants.authoriserForChainId(LibSafeInvariants.ZEROG_CHAIN_ID)
            )
        );
        harness.exposedPreDeployCheck(
            tokens[0].suite, SupportedNetwork(LibStoxDeployNetworks.ZEROG, LibSafeInvariants.ZEROG_CHAIN_ID, "", "")
        );
    }

    function testTokensRefuseOtherVaultBeacon(address wrong, uint256 usSeed, uint256 euSeed) external {
        vm.assume(!isAnyLiveBeacon(wrong, LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX));
        DeploySuite[] memory tokens = candidateTokenSuites(oneRowPerRegion(usSeed, euSeed));
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            bindPinned(networks[i].chainId);
            bindAddress(LibStoxConfig.VAULT_BEACON_NAME, wrong);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(VaultBeaconMismatch.selector, wrong, LibProdTokenParams.vaultBeacon())
                );
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseAVaultBeaconServingAnotherImplementation(
        address implementation,
        uint256 usSeed,
        uint256 euSeed
    ) external {
        uint256 slot = LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX;
        vm.assume(implementation != upgrade(slot));
        assumeNotPrecompile(implementation);
        assumeNotForgeAddress(implementation);
        DeploySuite[] memory tokens = candidateTokenSuites(oneRowPerRegion(usSeed, euSeed));
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            upgradeLiveBeacon(slot, implementation);
            bindPinned(networks[i].chainId);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        BeaconImplementationMismatch.selector,
                        LibProdTokenParams.vaultBeacon(),
                        upgrade(slot),
                        implementation
                    )
                );
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseAVaultBeaconOwnedByAnother(address owner, uint256 usSeed, uint256 euSeed) external {
        vm.assume(!isAnyChainTimelock(owner));
        DeploySuite[] memory tokens = candidateTokenSuites(oneRowPerRegion(usSeed, euSeed));
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            address timelock = chainTimelock();
            transferLiveBeacon(LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX, owner);
            bindPinned(networks[i].chainId);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        BeaconOwnerMismatch.selector, LibProdTokenParams.vaultBeacon(), timelock, owner
                    )
                );
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    /// Other code over the live owner and implementation storage is refused with its hash.
    function testTokensRefuseAVaultBeaconWithOtherCode(bytes memory code, uint256 usSeed, uint256 euSeed) external {
        uint256 slot = LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX;
        DeploySuite[] memory tokens = candidateTokenSuites(oneRowPerRegion(usSeed, euSeed));
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            vm.assume(code.length > 0 && keccak256(code) != beaconCodehash(slot));
            bindPinned(networks[i].chainId);
            vm.etch(LibProdTokenParams.vaultBeacon(), code);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        BeaconCodehashMismatch.selector,
                        LibProdTokenParams.vaultBeacon(),
                        beaconCodehash(slot),
                        keccak256(code)
                    )
                );
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseAVaultBeaconWithNoCode() external {
        DeploySuite[] memory tokens = candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        bindPinned(networks[0].chainId);
        address vaultBeacon = LibProdTokenParams.vaultBeacon();
        vm.etch(vaultBeacon, "");
        vm.expectRevert(abi.encodeWithSelector(BeaconNotDeployed.selector, vaultBeacon));
        harness.exposedPreDeployCheck(tokens[0].suite, networks[0]);
    }

    function testTokensRefuseAVaultBeaconServingAnImplementationWithNoCode() external {
        uint256 slot = LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX;
        DeploySuite[] memory tokens = candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        bindPinned(networks[0].chainId);
        vm.etch(upgrade(slot), "");
        vm.expectRevert(
            abi.encodeWithSelector(BeaconImplNotDeployed.selector, LibProdTokenParams.vaultBeacon(), upgrade(slot))
        );
        harness.exposedPreDeployCheck(tokens[0].suite, networks[0]);
    }

    function testTokensRefuseOtherReceiptBeacon(address wrong, uint256 usSeed, uint256 euSeed) external {
        vm.assume(!isAnyLiveBeacon(wrong, LibBeaconInvariants.RECEIPT_BEACON_INDEX));
        DeploySuite[] memory tokens = candidateTokenSuites(oneRowPerRegion(usSeed, euSeed));
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            bindPinned(networks[i].chainId);
            bindAddress(LibStoxConfig.RECEIPT_BEACON_NAME, wrong);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        ReceiptBeaconMismatch.selector, wrong, liveBeacon(LibBeaconInvariants.RECEIPT_BEACON_INDEX)
                    )
                );
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseOtherRbacOwner(address owner, uint256 usSeed, uint256 euSeed) external {
        vm.assume(!isAnyChainTimelock(owner));
        TokenConfig[] memory configs = oneRowPerRegion(usSeed, euSeed);
        DeploySuite[] memory tokens = candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            uint256 chainId = networks[i].chainId;
            onNetwork(chainId);
            bindPinnedBeacons();
            bindRbac(LibStoxConfig.RBAC_US_NAME, owner, pinnedAuthorizer(Region.US, chainId));
            bindRbac(LibStoxConfig.RBAC_EU_NAME, owner, pinnedAuthorizer(Region.EU, chainId));
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        RbacOwnerMismatch.selector,
                        rbacName(configs[j].region),
                        owner,
                        chainTimelock()
                    )
                );
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    /// Base's timelock differs from the other chains', so a constant expectation would pass one of them here.
    function testTokensRefuseAnRbacOwnedByAnotherChainsTimelock() external {
        TokenConfig[] memory configs = oneRowPerRegion(0, 0);
        DeploySuite[] memory tokens = candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        uint256 refused = 0;
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 chainId = networks[i].chainId;
            for (uint256 k = 0; k < networks.length; k++) {
                address other = LibTimelockInvariants.timelockForChainId(networks[k].chainId);
                if (other == LibTimelockInvariants.timelockForChainId(chainId)) {
                    continue;
                }
                uint256 snapshot = vm.snapshotState();
                onNetwork(chainId);
                bindPinnedBeacons();
                bindRbac(LibStoxConfig.RBAC_US_NAME, other, pinnedAuthorizer(Region.US, chainId));
                bindRbac(LibStoxConfig.RBAC_EU_NAME, other, pinnedAuthorizer(Region.EU, chainId));
                for (uint256 j = 0; j < tokens.length; j++) {
                    vm.expectRevert(
                        abi.encodeWithSelector(
                            RbacOwnerMismatch.selector, rbacName(configs[j].region), other, chainTimelock()
                        )
                    );
                    harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
                    refused++;
                }
                vm.revertToState(snapshot);
            }
        }
        assertTrue(refused > 0, "some chain's timelock differs from another's");
    }

    function testTokensRefuseOtherRbacAuthorizer(address authorizer, uint256 usSeed, uint256 euSeed) external {
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.assume(authorizer != pinnedAuthorizer(Region.US, networks[i].chainId));
            vm.assume(authorizer != pinnedAuthorizer(Region.EU, networks[i].chainId));
        }
        TokenConfig[] memory configs = oneRowPerRegion(usSeed, euSeed);
        DeploySuite[] memory tokens = candidateTokenSuites(configs);
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            uint256 chainId = networks[i].chainId;
            onNetwork(chainId);
            bindPinnedBeacons();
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
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensRefuseOtherRegionAuthoriser() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            uint256 chainId = networks[i].chainId;
            onNetwork(chainId);
            bindPinnedBeacons();
            bindRbac(
                LibStoxConfig.RBAC_US_NAME,
                chainTimelock(),
                pinnedAuthorizer(Region.EU, chainId)
            );
            bindRbac(
                LibStoxConfig.RBAC_EU_NAME,
                chainTimelock(),
                pinnedAuthorizer(Region.US, chainId)
            );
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
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensIgnoreOtherRegionRbac() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            uint256 chainId = networks[i].chainId;
            onNetwork(chainId);
            deployTimelock(LibSafeInvariants.safeForChainId(chainId));
            for (uint256 j = 0; j < tokens.length; j++) {
                bindPinned(chainId);
                Region other = configs[j].region == Region.US ? Region.EU : Region.US;
                bindRbac(rbacName(other), address(0), address(0));
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testTokensAcceptPinnedBindings() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            bindPinned(networks[i].chainId);
            deployTimelock(LibSafeInvariants.safeForChainId(networks[i].chainId));
            for (uint256 j = 0; j < tokens.length; j++) {
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    /// With every binding right but no timelock at its address, the tokens are refused.
    function testTokensRefuseAnUndeployedGovernanceTimelock() external {
        TokenConfig[] memory configs = LibTestTokenRows.allRows();
        DeploySuite[] memory tokens = candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            bindPinned(networks[i].chainId);
            for (uint256 j = 0; j < tokens.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        LibTimelockController.TimelockNotDeployed.selector,
                        LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK
                    )
                );
                harness.exposedPreDeployCheck(tokens[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    /// Other code at the governance timelock's address is refused, with its hash.
    function testTokensRefuseAGovernanceTimelockWithOtherCode() external {
        bytes memory code = hex"00";
        TokenConfig[] memory configs = LibProdTokenConfig.testTokenConfigs();
        DeploySuite[] memory tokens = candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        bindPinned(networks[0].chainId);
        vm.etch(LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK, code);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockCodehashMismatch.selector,
                LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK,
                LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK_CODEHASH,
                keccak256(code)
            )
        );
        harness.exposedPreDeployCheck(tokens[0].suite, networks[0]);
    }

    /// A timelock with the pinned code but another proposer than the chain's Safe is refused.
    function testTokensRefuseAGovernanceTimelockWithAnotherProposer(address proposer) external {
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        address safe = LibSafeInvariants.safeForChainId(networks[0].chainId);
        vm.assume(proposer != safe && proposer != address(0));
        DeploySuite[] memory tokens = candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
        onNetwork(networks[0].chainId);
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
        harness.exposedPreDeployCheck(tokens[0].suite, networks[0]);
    }

    /// The binding checks run first: with the timelock missing too, an unbound vault beacon is what the operator sees.
    function testTokensReportTheBindingBeforeTheTimelock() external {
        TokenConfig[] memory configs = LibProdTokenConfig.testTokenConfigs();
        DeploySuite[] memory tokens = candidateTokenSuites(configs);
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        vm.expectRevert(
            abi.encodeWithSelector(
                IConfigRegistryV5.NameNotRegistered.selector,
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.VAULT_BEACON_NAME
            )
        );
        harness.exposedPreDeployCheck(tokens[0].suite, networks[0]);
    }

    function testWrappersRefuseUnboundWrapperBeacon() external {
        DeploySuite[] memory wrappers = candidateWrapperSuites(LibTestTokenRows.allRows());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            bindPinned(networks[i].chainId);
            for (uint256 j = 0; j < wrappers.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        IConfigRegistryV5.NameNotRegistered.selector,
                        LibRegistryAuthority.ROOT_AUTHORITY,
                        LibStoxConfig.WRAPPER_BEACON_NAME
                    )
                );
                harness.exposedPreDeployCheck(wrappers[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    function testWrappersRefuseOtherWrapperBeacon(address wrong, uint256 usSeed, uint256 euSeed) external {
        vm.assume(!isAnyLiveBeacon(wrong, LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX));
        DeploySuite[] memory wrappers = candidateWrapperSuites(oneRowPerRegion(usSeed, euSeed));
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            bindPinned(networks[i].chainId);
            bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, wrong);
            for (uint256 j = 0; j < wrappers.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(WrapperBeaconMismatch.selector, wrong, LibProdTokenParams.wrapperBeacon())
                );
                harness.exposedPreDeployCheck(wrappers[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    /// The wrapper beacon is the only binding a wrapper reads, so the token bindings stay unbound.
    function testWrappersAcceptPinnedWrapperBeacon() external {
        DeploySuite[] memory wrappers = candidateWrapperSuites(LibTestTokenRows.allRows());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            onNetwork(networks[i].chainId);
            bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, LibProdTokenParams.wrapperBeacon());
            deployTimelock(LibSafeInvariants.safeForChainId(networks[i].chainId));
            for (uint256 j = 0; j < wrappers.length; j++) {
                harness.exposedPreDeployCheck(wrappers[j].suite, networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    /// With the wrapper beacon right but no timelock at its address, the wrappers are refused.
    function testWrappersRefuseAnUndeployedGovernanceTimelock() external {
        DeploySuite[] memory wrappers = candidateWrapperSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, LibProdTokenParams.wrapperBeacon());
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockNotDeployed.selector, LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK
            )
        );
        harness.exposedPreDeployCheck(wrappers[0].suite, networks[0]);
    }

    /// A live receipt beacon owned by anyone but the chain's timelock is refused: its owner upgrades every receipt.
    function testTokensRefuseAReceiptBeaconWithAnotherOwner(address owner) external {
        vm.assume(!isAnyChainTimelock(owner) && owner != address(0));
        DeploySuite[] memory tokens = candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        address timelock = chainTimelock();
        transferLiveBeacon(LibBeaconInvariants.RECEIPT_BEACON_INDEX, owner);
        bindPinned(networks[0].chainId);
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconOwnerMismatch.selector, liveBeacon(LibBeaconInvariants.RECEIPT_BEACON_INDEX), timelock, owner
            )
        );
        harness.exposedPreDeployCheck(tokens[0].suite, networks[0]);
    }

    /// A live wrapper beacon owned by anyone but the chain's timelock is refused: its owner upgrades every wrapper.
    function testWrappersRefuseAWrapperBeaconWithAnotherOwner(address owner) external {
        vm.assume(!isAnyChainTimelock(owner) && owner != address(0));
        DeploySuite[] memory wrappers = candidateWrapperSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        address timelock = chainTimelock();
        transferLiveBeacon(LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX, owner);
        bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, LibProdTokenParams.wrapperBeacon());
        vm.expectRevert(
            abi.encodeWithSelector(BeaconOwnerMismatch.selector, LibProdTokenParams.wrapperBeacon(), timelock, owner)
        );
        harness.exposedPreDeployCheck(wrappers[0].suite, networks[0]);
    }

    /// A live receipt beacon address holding other code is refused: the receipt beacon is not a token-suite
    /// dependency, so the pre-flight checks its code itself.
    function testTokensRefuseAReceiptBeaconWithOtherCode() external {
        uint256 slot = LibBeaconInvariants.RECEIPT_BEACON_INDEX;
        DeploySuite[] memory tokens = candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        bindPinned(networks[0].chainId);
        address receiptBeacon = liveBeacon(slot);
        vm.etch(receiptBeacon, hex"00");
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconCodehashMismatch.selector, receiptBeacon, beaconCodehash(slot), keccak256(hex"00")
            )
        );
        harness.exposedPreDeployCheck(tokens[0].suite, networks[0]);
    }

    /// A live receipt beacon address with no code is refused.
    function testTokensRefuseAReceiptBeaconWithNoCode() external {
        DeploySuite[] memory tokens = candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        bindPinned(networks[0].chainId);
        address receiptBeacon = liveBeacon(LibBeaconInvariants.RECEIPT_BEACON_INDEX);
        vm.etch(receiptBeacon, "");
        vm.expectRevert(abi.encodeWithSelector(BeaconNotDeployed.selector, receiptBeacon));
        harness.exposedPreDeployCheck(tokens[0].suite, networks[0]);
    }

    /// A live wrapper beacon serving another implementation is refused.
    function testWrappersRefuseAWrapperBeaconServingOtherImplementation() external {
        address other = upgrade(LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX);
        DeploySuite[] memory wrappers = candidateWrapperSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        upgradeLiveBeacon(LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX, other);
        bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, LibProdTokenParams.wrapperBeacon());
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconImplementationMismatch.selector,
                LibProdTokenParams.wrapperBeacon(),
                upgrade(LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX),
                other
            )
        );
        harness.exposedPreDeployCheck(wrappers[0].suite, networks[0]);
    }

    /// A live wrapper beacon address holding other code is refused.
    function testWrappersRefuseAWrapperBeaconWithOtherCode() external {
        uint256 slot = LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX;
        DeploySuite[] memory wrappers = candidateWrapperSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, LibProdTokenParams.wrapperBeacon());
        vm.etch(LibProdTokenParams.wrapperBeacon(), hex"00");
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconCodehashMismatch.selector,
                LibProdTokenParams.wrapperBeacon(),
                beaconCodehash(slot),
                keccak256(hex"00")
            )
        );
        harness.exposedPreDeployCheck(wrappers[0].suite, networks[0]);
    }

    /// A live wrapper beacon address with no code is refused.
    function testWrappersRefuseAWrapperBeaconWithNoCode() external {
        DeploySuite[] memory wrappers = candidateWrapperSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, LibProdTokenParams.wrapperBeacon());
        vm.etch(LibProdTokenParams.wrapperBeacon(), "");
        vm.expectRevert(abi.encodeWithSelector(BeaconNotDeployed.selector, LibProdTokenParams.wrapperBeacon()));
        harness.exposedPreDeployCheck(wrappers[0].suite, networks[0]);
    }

    function testWrappersRefuseAWrapperBeaconServingAnImplementationWithNoCode() external {
        uint256 slot = LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX;
        DeploySuite[] memory wrappers = candidateWrapperSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        bindAddress(LibStoxConfig.WRAPPER_BEACON_NAME, LibProdTokenParams.wrapperBeacon());
        vm.etch(upgrade(slot), "");
        vm.expectRevert(
            abi.encodeWithSelector(BeaconImplNotDeployed.selector, LibProdTokenParams.wrapperBeacon(), upgrade(slot))
        );
        harness.exposedPreDeployCheck(wrappers[0].suite, networks[0]);
    }

    /// A live receipt beacon serving another implementation is refused.
    function testTokensRefuseAReceiptBeaconServingOtherImplementation() external {
        uint256 slot = LibBeaconInvariants.RECEIPT_BEACON_INDEX;
        address other = upgrade(LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX);
        DeploySuite[] memory tokens = candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        upgradeLiveBeacon(slot, other);
        bindPinned(networks[0].chainId);
        vm.expectRevert(
            abi.encodeWithSelector(BeaconImplementationMismatch.selector, liveBeacon(slot), upgrade(slot), other)
        );
        harness.exposedPreDeployCheck(tokens[0].suite, networks[0]);
    }

    function testTokensRefuseAReceiptBeaconServingAnImplementationWithNoCode() external {
        uint256 slot = LibBeaconInvariants.RECEIPT_BEACON_INDEX;
        DeploySuite[] memory tokens = candidateTokenSuites(LibProdTokenConfig.testTokenConfigs());
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        onNetwork(networks[0].chainId);
        bindPinned(networks[0].chainId);
        vm.etch(upgrade(slot), "");
        vm.expectRevert(abi.encodeWithSelector(BeaconImplNotDeployed.selector, liveBeacon(slot), upgrade(slot)));
        harness.exposedPreDeployCheck(tokens[0].suite, networks[0]);
    }
}
