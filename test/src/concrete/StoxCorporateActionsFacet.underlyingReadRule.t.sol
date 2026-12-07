// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {BeaconProxy} from "@openzeppelin-contracts-5.7.0/proxy/beacon/BeaconProxy.sol";
import {IAuthorizeV1} from "rain-vats-0.2.32/src/interface/IAuthorizeV1.sol";
import {
    OFFCHAIN_ASSET_RECEIPT_VAULT_CONFIG_V4_TAG,
    OffchainAssetReceiptVaultConfigV4
} from "rain-vats-0.2.32/src/interface/IOffchainAssetReceiptVaultV2.sol";
import {CloneFactory} from "rain-factory-deploy-0.2.19/src/concrete/CloneFactory.sol";
import {LibRainDeploy} from "rain-deploy-0.1.53/src/lib/LibRainDeploy.sol";
import {
    StoxOffchainAssetReceiptVaultAuthorizerV1
} from "../../../src/concrete/authorize/StoxOffchainAssetReceiptVaultAuthorizerV1.sol";
import {StoxReceiptVault} from "../../../src/concrete/StoxReceiptVault.sol";
import {StoxWrappedTokenVault} from "../../../src/concrete/StoxWrappedTokenVault.sol";
import {StoxCorporateActionsFacet} from "../../../src/concrete/StoxCorporateActionsFacet.sol";
import {IStoxUnderlyingV2} from "../../../src/interface/IStoxUnderlyingV2.sol";
import {IStoxAssetIdV1} from "../../../src/interface/IStoxAssetIdV1.sol";
import {MalformedUnderlyingSnapshot} from "../../../src/error/ErrUnderlying.sol";
import {LibProdDeployV1} from "../../../src/lib/LibProdDeployV1.sol";
import {LibProdDeployV4} from "../../../src/generated/LibProdDeployV4.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {UNDERLYING_SNAPSHOT_ROOT} from "../../../src/generated/LibUnderlyingSnapshotCode.sol";
import {UNDERLYING_SNAPSHOT_ROOT_HEADER_LENGTH} from "../../../src/lib/LibUnderlyingSnapshot.sol";
import {LibUnderlyingSnapshotBuilder, UnderlyingSnapshotRow} from "../../../script/LibUnderlyingSnapshotBuilder.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {LegacyInitStoxReceiptVault} from "../../concrete/LegacyInitStoxReceiptVault.sol";

/// Which of the override, the snapshot entry and the listing values every name,
/// ticker and ISIN read resolves to, for vaults behind the real beacon proxy.
contract StoxCorporateActionsFacetUnderlyingReadRuleTest is Test {
    address internal constant AUTHORITY = address(uint160(uint256(keccak256("AUTHORITY"))));
    bytes32 internal constant RBAC_NAME = keccak256("st0x.rbac.test.v1");
    uint256 internal constant AS_OF = 1_000_000;

    string internal constant LISTING_TICKER = "NVDA";
    string internal constant LISTING_NAME = "NVIDIA Corporation";
    string internal constant LISTING_ISIN = "US67066G1040";
    string internal constant SNAPSHOT_TICKER = "NVDX";
    string internal constant SNAPSHOT_NAME = "NVIDIA Holdings";
    string internal constant SNAPSHOT_ISIN = "US0378331005";
    string internal constant OVERRIDE_TICKER = "NVDO";
    string internal constant OVERRIDE_NAME = "NVIDIA Overridden";
    string internal constant OVERRIDE_ISIN = "US30303M1027";

    StoxReceiptVault internal sVault;
    StoxWrappedTokenVault internal sWrapper;

    function setUp() public {
        LibTestDeploy.deployAll(vm);
        address facet = LibRainDeploy.deployZoltu(type(StoxCorporateActionsFacet).creationCode);
        require(facet == LibProdDeployV4.STOX_CORPORATE_ACTIONS_FACET_CANDIDATE, "facet address mismatch");

        StoxOffchainAssetReceiptVaultAuthorizerV1 impl = new StoxOffchainAssetReceiptVaultAuthorizerV1();
        IAuthorizeV1 authorizer = IAuthorizeV1(
            new CloneFactory()
                .cloneDeterministic(
                    address(impl),
                    LibTestDeploy.authorizerData(vm, address(this)),
                    bytes32(uint256(uint160(address(impl))))
                )
        );
        LibTestDeploy.bindRbac(vm, AUTHORITY, RBAC_NAME, address(this), authorizer);
        sVault = LibTestDeploy.newVault(
            AUTHORITY, LibTestDeploy.vaultData(LISTING_ISIN, LISTING_TICKER, LISTING_NAME, AUTHORITY, RBAC_NAME)
        );
        sWrapper = LibTestDeploy.newWrapper(AUTHORITY, address(sVault));
    }

    /// A vault initialized without a token config before the beacon moved to
    /// the current implementation.
    function newLegacyVault() internal returns (StoxReceiptVault) {
        address beacon = LibProdDeployV1.STOX_RECEIPT_VAULT_BEACON_V1;
        address owner = UpgradeableBeacon(beacon).owner();
        address legacyImplementation = address(new LegacyInitStoxReceiptVault());
        vm.prank(owner);
        UpgradeableBeacon(beacon).upgradeTo(legacyImplementation);
        LegacyInitStoxReceiptVault legacy = LegacyInitStoxReceiptVault(payable(address(new BeaconProxy(beacon, ""))));
        legacy.initializeLegacy(
            abi.encode(
                OFFCHAIN_ASSET_RECEIPT_VAULT_CONFIG_V4_TAG,
                OffchainAssetReceiptVaultConfigV4({
                    name: "NVIDIA Corporation ST0x",
                    symbol: "tNVDA",
                    authority: AUTHORITY,
                    rbacName: RBAC_NAME,
                    receiptBeaconName: LibStoxConfig.RECEIPT_BEACON_NAME,
                    metadata: "",
                    domainConfig: hex"01"
                })
            )
        );
        vm.prank(owner);
        UpgradeableBeacon(beacon).upgradeTo(LibProdDeployV4.STOX_RECEIPT_VAULT_CANDIDATE);
        return StoxReceiptVault(payable(address(legacy)));
    }

    /// Replaces the snapshot at its constant address with one holding `rows`.
    function plantSnapshot(uint256 asOf, UnderlyingSnapshotRow[] memory rows) internal {
        (bytes memory rootCode, bytes[] memory shardCodes) = LibUnderlyingSnapshotBuilder.build(asOf, rows);
        for (uint256 i = 0; i < shardCodes.length; i++) {
            if (LibRainDeploy.zoltuAddress(shardCodes[i]).code.length == 0) LibRainDeploy.deployZoltu(shardCodes[i]);
        }
        address root = LibRainDeploy.zoltuAddress(rootCode);
        if (root.code.length == 0) LibRainDeploy.deployZoltu(rootCode);
        vm.etch(UNDERLYING_SNAPSHOT_ROOT, root.code);
    }

    /// A snapshot with an entry for `token` among entries for other tokens.
    function plantSnapshotWithEntry(uint256 asOf, address token) internal {
        UnderlyingSnapshotRow[] memory rows = new UnderlyingSnapshotRow[](3);
        rows[0] = UnderlyingSnapshotRow(address(0x1111), "AAA", "Other One", "US5949181045");
        rows[1] = UnderlyingSnapshotRow(token, SNAPSHOT_TICKER, SNAPSHOT_NAME, SNAPSHOT_ISIN);
        rows[2] = UnderlyingSnapshotRow(address(0x2222), "BBB", "Other Two", "US5949181045");
        plantSnapshot(asOf, rows);
    }

    function plantSnapshotWithoutEntry(uint256 asOf) internal {
        UnderlyingSnapshotRow[] memory rows = new UnderlyingSnapshotRow[](1);
        rows[0] = UnderlyingSnapshotRow(address(0x1111), "AAA", "Other One", "US5949181045");
        plantSnapshot(asOf, rows);
    }

    function setOverrideAt(StoxReceiptVault vault, uint256 timestamp) internal {
        vm.warp(timestamp);
        IStoxUnderlyingV2(address(vault)).setUnderlying(OVERRIDE_TICKER, OVERRIDE_NAME, OVERRIDE_ISIN);
    }

    function assertResolves(StoxReceiptVault vault, string memory ticker, string memory name, string memory isin)
        internal
        view
    {
        assertEq(IStoxUnderlyingV2(address(vault)).underlyingTicker(), ticker, "underlyingTicker");
        assertEq(IStoxUnderlyingV2(address(vault)).underlyingName(), name, "underlyingName");
        assertEq(IStoxAssetIdV1(address(vault)).assetId(), isin, "assetId");
        assertEq(vault.symbol(), string.concat("t", ticker), "symbol");
        assertEq(vault.name(), string.concat(name, " (ST0x)"), "name");
    }

    function assertResolvesToOverride(StoxReceiptVault vault) internal view {
        assertResolves(vault, OVERRIDE_TICKER, OVERRIDE_NAME, OVERRIDE_ISIN);
    }

    function assertResolvesToSnapshotEntry(StoxReceiptVault vault) internal view {
        assertResolves(vault, SNAPSHOT_TICKER, SNAPSHOT_NAME, SNAPSHOT_ISIN);
    }

    function assertResolvesToListing(StoxReceiptVault vault) internal view {
        assertResolves(vault, LISTING_TICKER, LISTING_NAME, LISTING_ISIN);
    }

    function assertEveryReadReverts(StoxReceiptVault vault) internal {
        assertEveryReadRevertsWith(
            vault, abi.encodeWithSelector(MalformedUnderlyingSnapshot.selector, UNDERLYING_SNAPSHOT_ROOT)
        );
    }

    function assertEveryReadRevertsWith(StoxReceiptVault vault, bytes memory err) internal {
        vm.expectRevert(err);
        IStoxUnderlyingV2(address(vault)).underlyingTicker();
        vm.expectRevert(err);
        IStoxUnderlyingV2(address(vault)).underlyingName();
        vm.expectRevert(err);
        IStoxAssetIdV1(address(vault)).assetId();
        vm.expectRevert(err);
        vault.symbol();
        vm.expectRevert(err);
        vault.name();
    }

    function testEveryReadRevertsWithoutSnapshotRoot() external {
        vm.etch(UNDERLYING_SNAPSHOT_ROOT, "");
        assertEveryReadReverts(sVault);
    }

    /// Even an override needs the snapshot's `asOf` to be compared against.
    function testOverrideStillRevertsWithoutSnapshotRoot() external {
        setOverrideAt(sVault, type(uint64).max);
        vm.etch(UNDERLYING_SNAPSHOT_ROOT, "");
        assertEveryReadReverts(sVault);
    }

    function testLegacyVaultReadsRevertWithoutSnapshotRoot() external {
        StoxReceiptVault legacy = newLegacyVault();
        vm.etch(UNDERLYING_SNAPSHOT_ROOT, "");
        assertEveryReadReverts(legacy);
    }

    /// A root whose shard has no code refuses every read, the wrapper's included.
    function testEveryReadRevertsWithoutItsShard() external {
        UnderlyingSnapshotRow[] memory rows = new UnderlyingSnapshotRow[](1);
        rows[0] = UnderlyingSnapshotRow(address(sVault), SNAPSHOT_TICKER, SNAPSHOT_NAME, SNAPSHOT_ISIN);
        plantSnapshot(AS_OF, rows);
        (, bytes[] memory shardCodes) = LibUnderlyingSnapshotBuilder.build(AS_OF, rows);
        assertEq(shardCodes.length, 1);
        address shard = LibRainDeploy.zoltuAddress(shardCodes[0]);
        assertResolvesToSnapshotEntry(sVault);
        vm.etch(shard, "");
        bytes memory err = abi.encodeWithSelector(MalformedUnderlyingSnapshot.selector, shard);
        assertEveryReadRevertsWith(sVault, err);
        vm.expectRevert(err);
        sWrapper.symbol();
        vm.expectRevert(err);
        sWrapper.name();
    }

    /// A root whose magic is wrong refuses every read, though its length and
    /// shard list are intact.
    function testEveryReadRevertsOnAWrongMagicRoot() external {
        bytes memory root = UNDERLYING_SNAPSHOT_ROOT.code;
        assertEq(root.length, 1 + UNDERLYING_SNAPSHOT_ROOT_HEADER_LENGTH + 20);
        // Byte 0 is the data contract's STOP prefix; the magic follows.
        root[1] = ~root[1];
        vm.etch(UNDERLYING_SNAPSHOT_ROOT, root);
        assertEveryReadReverts(sVault);
        vm.expectRevert(abi.encodeWithSelector(MalformedUnderlyingSnapshot.selector, UNDERLYING_SNAPSHOT_ROOT));
        sWrapper.symbol();
        vm.expectRevert(abi.encodeWithSelector(MalformedUnderlyingSnapshot.selector, UNDERLYING_SNAPSHOT_ROOT));
        sWrapper.name();
    }

    /// The old values `setUnderlying` reports are a read, so it refuses
    /// without the snapshot root and stores nothing.
    function testSetUnderlyingRevertsWithoutSnapshotRoot() external {
        vm.etch(UNDERLYING_SNAPSHOT_ROOT, "");
        vm.expectRevert(abi.encodeWithSelector(MalformedUnderlyingSnapshot.selector, UNDERLYING_SNAPSHOT_ROOT));
        IStoxUnderlyingV2(address(sVault)).setUnderlying(OVERRIDE_TICKER, OVERRIDE_NAME, OVERRIDE_ISIN);
    }

    function testNoOverrideNoSnapshotEntryReadsListingValues() external {
        plantSnapshotWithoutEntry(AS_OF);
        assertResolvesToListing(sVault);
        assertEq(sWrapper.symbol(), "NVDAs");
        assertEq(sWrapper.name(), "NVIDIA Corporation (ST0x)");
    }

    function testNoOverrideReadsSnapshotEntry() external {
        plantSnapshotWithEntry(AS_OF, address(sVault));
        assertResolvesToSnapshotEntry(sVault);
        assertEq(sWrapper.symbol(), "NVDXs");
        assertEq(sWrapper.name(), "NVIDIA Holdings (ST0x)");
    }

    function testOverrideNewerThanAsOfBeatsSnapshotEntry() external {
        plantSnapshotWithEntry(AS_OF, address(sVault));
        setOverrideAt(sVault, AS_OF + 1);
        assertResolvesToOverride(sVault);
        assertEq(sWrapper.symbol(), "NVDOs");
        assertEq(sWrapper.name(), "NVIDIA Overridden (ST0x)");
    }

    /// A tie goes to the snapshot.
    function testOverrideAtAsOfLosesToSnapshotEntry() external {
        plantSnapshotWithEntry(AS_OF, address(sVault));
        setOverrideAt(sVault, AS_OF);
        assertResolvesToSnapshotEntry(sVault);
    }

    function testOverrideOlderThanAsOfLosesToSnapshotEntry(uint256 timestamp) external {
        timestamp = bound(timestamp, 1, AS_OF);
        plantSnapshotWithEntry(AS_OF, address(sVault));
        setOverrideAt(sVault, timestamp);
        assertResolvesToSnapshotEntry(sVault);
    }

    /// A newer snapshot cut after the override takes the entry back.
    function testNewerSnapshotTakesEntryBackFromOverride() external {
        plantSnapshotWithEntry(AS_OF, address(sVault));
        setOverrideAt(sVault, AS_OF + 1);
        assertResolvesToOverride(sVault);
        plantSnapshotWithEntry(AS_OF + 1, address(sVault));
        assertResolvesToSnapshotEntry(sVault);
    }

    /// With no snapshot entry to compete with, an override applies at any age.
    function testOverrideWithoutSnapshotEntryAppliesAtAnyAge(uint256 timestamp) external {
        timestamp = bound(timestamp, 1, type(uint64).max);
        plantSnapshotWithoutEntry(AS_OF);
        setOverrideAt(sVault, timestamp);
        assertResolvesToOverride(sVault);
    }

    /// The rule as one oracle over every combination of override, snapshot entry and age.
    function testReadRuleMatchesOracle(bool hasOverride, bool hasSnapshotEntry, uint256 asOf, uint256 timestamp)
        external
    {
        asOf = bound(asOf, 0, type(uint64).max);
        timestamp = bound(timestamp, 1, type(uint64).max);
        if (hasSnapshotEntry) {
            plantSnapshotWithEntry(asOf, address(sVault));
        } else {
            plantSnapshotWithoutEntry(asOf);
        }
        if (hasOverride) setOverrideAt(sVault, timestamp);

        if (hasOverride && (timestamp > asOf || !hasSnapshotEntry)) {
            assertResolvesToOverride(sVault);
        } else if (hasSnapshotEntry) {
            assertResolvesToSnapshotEntry(sVault);
        } else {
            assertResolvesToListing(sVault);
        }
    }

    function testLegacyVaultWithoutOverrideKeepsItsStoredNames() external {
        StoxReceiptVault legacy = newLegacyVault();
        StoxWrappedTokenVault legacyWrapper = LibTestDeploy.newWrapper(AUTHORITY, address(legacy));
        assertEq(IStoxUnderlyingV2(address(legacy)).underlyingTicker(), "");
        assertEq(IStoxUnderlyingV2(address(legacy)).underlyingName(), "");
        assertEq(IStoxAssetIdV1(address(legacy)).assetId(), "");
        assertEq(legacy.symbol(), "tNVDA");
        assertEq(legacy.name(), "NVIDIA Corporation ST0x");
        assertEq(legacyWrapper.symbol(), "wtNVDA");
        assertEq(legacyWrapper.name(), "Wrapped NVIDIA Corporation ST0x");
    }

    function testLegacyVaultOverrideApplies(uint256 timestamp) external {
        timestamp = bound(timestamp, 1, type(uint64).max);
        StoxReceiptVault legacy = newLegacyVault();
        StoxWrappedTokenVault legacyWrapper = LibTestDeploy.newWrapper(AUTHORITY, address(legacy));
        setOverrideAt(legacy, timestamp);
        assertResolvesToOverride(legacy);
        assertEq(legacyWrapper.symbol(), "NVDOs");
        assertEq(legacyWrapper.name(), "NVIDIA Overridden (ST0x)");
    }
}
