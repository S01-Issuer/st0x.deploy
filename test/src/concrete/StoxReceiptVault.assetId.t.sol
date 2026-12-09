// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test, Vm} from "forge-std-1.17.0/src/Test.sol";
<<<<<<< HEAD
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {IAuthorizeV1} from "rain-vats-0.2.36/src/interface/IAuthorizeV1.sol";
import {CloneFactory} from "rain-factory-deploy-0.2.22/src/concrete/CloneFactory.sol";
import {LibRainDeploy} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
=======
import {IAuthorizeV1} from "rain-vats-0.2.36/src/interface/IAuthorizeV1.sol";
import {CloneFactory} from "rain-factory-deploy-0.2.22/src/concrete/CloneFactory.sol";
import {LibRainDeploy} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
>>>>>>> origin/main
import {
    StoxOffchainAssetReceiptVaultAuthorizerV1
} from "../../../src/concrete/authorize/StoxOffchainAssetReceiptVaultAuthorizerV1.sol";
import {StoxReceiptVault} from "../../../src/concrete/StoxReceiptVault.sol";
import {StoxCorporateActionsFacet} from "../../../src/concrete/StoxCorporateActionsFacet.sol";
import {IStoxAssetIdV1} from "../../../src/interface/IStoxAssetIdV1.sol";
import {IStoxUnderlyingV2} from "../../../src/interface/IStoxUnderlyingV2.sol";
import {MalformedUnderlyingSnapshot} from "../../../src/error/ErrUnderlying.sol";
import {LibProdDeployV4} from "../../../src/generated/LibProdDeployV4.sol";
import {UNDERLYING_SNAPSHOT_ROOT} from "../../../src/generated/LibUnderlyingSnapshotCode.sol";
import {LibUnderlyingSnapshotBuilder, UnderlyingSnapshotRow} from "../../../script/LibUnderlyingSnapshotBuilder.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";

/// `assetId()` reads the current ISIN by the snapshot read rule.
contract StoxReceiptVaultAssetIdTest is Test {
    address internal constant AUTHORITY = address(uint160(uint256(keccak256("AUTHORITY"))));
    address internal constant OWNER = address(uint160(uint256(keccak256("OWNER"))));
    bytes32 internal constant RBAC_NAME = keccak256("st0x.rbac.test.v1");
    uint256 internal constant AS_OF = 1_000_000;

    string internal constant INIT_ISIN = "US67066G1040";
    string internal constant SNAPSHOT_ISIN = "US0378331005";
    string internal constant OVERRIDE_ISIN = "US30303M1027";

    StoxReceiptVault internal sVault;

    function setUp() external {
        LibTestDeploy.deployAll(vm);
        address facet = LibRainDeploy.deployZoltu(type(StoxCorporateActionsFacet).creationCode);
        require(facet == LibProdDeployV4.STOX_CORPORATE_ACTIONS_FACET_CANDIDATE, "facet address mismatch");
        StoxOffchainAssetReceiptVaultAuthorizerV1 impl = new StoxOffchainAssetReceiptVaultAuthorizerV1();
        IAuthorizeV1 authorizer = IAuthorizeV1(
            new CloneFactory()
                .cloneDeterministic(
                    address(impl), LibTestDeploy.authorizerData(vm, OWNER), bytes32(uint256(uint160(address(impl))))
                )
        );
        LibTestDeploy.bindRbac(vm, AUTHORITY, RBAC_NAME, OWNER, authorizer);
        sVault = newVault(INIT_ISIN, "NVDA", "NVIDIA Corporation");
    }

    function newVault(string memory assetId, string memory listingTicker, string memory listingName)
        internal
        returns (StoxReceiptVault)
    {
        return LibTestDeploy.newVault(
            AUTHORITY, LibTestDeploy.vaultData(assetId, listingTicker, listingName, AUTHORITY, RBAC_NAME)
        );
    }

    function assetIdOf(StoxReceiptVault vault) internal view returns (string memory) {
        return IStoxAssetIdV1(address(vault)).assetId();
    }

    /// Replaces the snapshot at its constant address with one holding
    /// `rows`, returning the shard addresses.
    function plantSnapshot(uint256 asOf, UnderlyingSnapshotRow[] memory rows) internal returns (address[] memory) {
        (bytes memory rootCode, bytes[] memory shardCodes) = LibUnderlyingSnapshotBuilder.build(asOf, rows);
        vm.etch(UNDERLYING_SNAPSHOT_ROOT, LibTestDeploy.deployUnderlyingSnapshot(vm, rootCode, shardCodes).code);
        address[] memory shards = new address[](shardCodes.length);
        for (uint256 i = 0; i < shardCodes.length; i++) {
            shards[i] = LibRainDeploy.zoltuAddress(shardCodes[i]);
        }
        return shards;
    }

    function plantSnapshotWithEntry(uint256 asOf) internal returns (address[] memory) {
        UnderlyingSnapshotRow[] memory rows = new UnderlyingSnapshotRow[](1);
        rows[0] = UnderlyingSnapshotRow(address(sVault), "NVDX", "NVIDIA Holdings", SNAPSHOT_ISIN);
        return plantSnapshot(asOf, rows);
    }

    function plantSnapshotWithoutEntry(uint256 asOf) internal {
        UnderlyingSnapshotRow[] memory rows = new UnderlyingSnapshotRow[](1);
        rows[0] = UnderlyingSnapshotRow(address(0x1111), "AAA", "Other One", "US5949181045");
        plantSnapshot(asOf, rows);
    }

    function setOverrideAt(uint256 timestamp) internal {
        vm.warp(timestamp);
        vm.prank(OWNER);
        IStoxUnderlyingV2(address(sVault)).setUnderlying("NVDO", "NVIDIA Overridden", OVERRIDE_ISIN);
    }

    function testNoSnapshotEntryNoOverrideReadsTheInitializedAssetId() external {
        StoxReceiptVault aapl = newVault("US0378331005", "AAPL", "Apple Inc.");
        plantSnapshotWithoutEntry(AS_OF);
        assertEq(assetIdOf(sVault), INIT_ISIN);
        assertEq(assetIdOf(aapl), "US0378331005");
    }

    function testSnapshotEntryWithoutOverrideWinsOverTheInitializedAssetId() external {
        plantSnapshotWithEntry(AS_OF);
        assertEq(assetIdOf(sVault), SNAPSHOT_ISIN);
    }

    /// A tie goes to the snapshot.
    function testSnapshotEntryWinsOverAnOverrideNoNewerThanAsOf(uint256 timestamp) external {
        timestamp = bound(timestamp, 1, AS_OF);
        plantSnapshotWithEntry(AS_OF);
        setOverrideAt(timestamp);
        assertEq(assetIdOf(sVault), SNAPSHOT_ISIN);
    }

    function testOverrideNewerThanAsOfWinsOverTheSnapshotEntry(uint256 timestamp) external {
        timestamp = bound(timestamp, AS_OF + 1, type(uint64).max);
        plantSnapshotWithEntry(AS_OF);
        setOverrideAt(timestamp);
        assertEq(assetIdOf(sVault), OVERRIDE_ISIN);
    }

    function testOverrideWithoutSnapshotEntryWinsAtAnyAge(uint256 timestamp) external {
        timestamp = bound(timestamp, 1, type(uint64).max);
        plantSnapshotWithoutEntry(AS_OF);
        setOverrideAt(timestamp);
        assertEq(assetIdOf(sVault), OVERRIDE_ISIN);
    }

    /// `assetId()` reports each `setUnderlying` ISIN, and only on the vault it was set on.
    function testAssetIdFollowsSetUnderlyingIsin() external {
        StoxReceiptVault aapl = newVault("US0378331005", "AAPL", "Apple Inc.");
        plantSnapshotWithoutEntry(AS_OF);
        vm.prank(OWNER);
        IStoxUnderlyingV2(address(sVault)).setUnderlying("NVDQ", "NVIDIA Corp", OVERRIDE_ISIN);
        assertEq(assetIdOf(sVault), OVERRIDE_ISIN, "first set");
        vm.prank(OWNER);
        IStoxUnderlyingV2(address(sVault)).setUnderlying("NVDQ", "NVIDIA Corp", INIT_ISIN);
        assertEq(assetIdOf(sVault), INIT_ISIN, "second set");
        assertEq(assetIdOf(aapl), "US0378331005", "other vault");
    }

    /// `UnderlyingSet`'s old ISIN is `assetId()` before the update: the snapshot entry's on the first set, the previous
    /// override after.
    function testUnderlyingSetOldIsinIsThePriorAssetId() external {
        plantSnapshotWithEntry(AS_OF);
        vm.warp(AS_OF + 1);
        string[2] memory newIsins = [OVERRIDE_ISIN, INIT_ISIN];
        string[2] memory priors = [SNAPSHOT_ISIN, OVERRIDE_ISIN];
        for (uint256 i = 0; i < newIsins.length; i++) {
            string memory prior = assetIdOf(sVault);
            assertEq(prior, priors[i]);
            vm.recordLogs();
            vm.prank(OWNER);
            IStoxUnderlyingV2(address(sVault)).setUnderlying("NVDA", "NVIDIA Corporation", newIsins[i]);
            Vm.Log[] memory logs = vm.getRecordedLogs();
            assertEq(logs.length, 1);
            assertEq(logs[0].topics[0], IStoxUnderlyingV2.UnderlyingSet.selector);
            (,, string memory oldIsin,,, string memory newIsin) =
                abi.decode(logs[0].data, (string, string, string, string, string, string));
            assertEq(oldIsin, prior);
            assertEq(newIsin, newIsins[i]);
        }
    }

    function testMissingRootRevertsLikeName() external {
        vm.etch(UNDERLYING_SNAPSHOT_ROOT, "");
        bytes memory err = abi.encodeWithSelector(MalformedUnderlyingSnapshot.selector, UNDERLYING_SNAPSHOT_ROOT);
        vm.expectRevert(err);
        sVault.name();
        vm.expectRevert(err);
        assetIdOf(sVault);
    }

    function testMissingShardRevertsLikeName() external {
        address[] memory shards = plantSnapshotWithEntry(AS_OF);
        assertEq(shards.length, 1);
        vm.etch(shards[0], "");
        bytes memory err = abi.encodeWithSelector(MalformedUnderlyingSnapshot.selector, shards[0]);
        vm.expectRevert(err);
        sVault.name();
        vm.expectRevert(err);
        assetIdOf(sVault);
    }
}
