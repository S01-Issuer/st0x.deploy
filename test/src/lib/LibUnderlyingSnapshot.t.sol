// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeploy} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {LibTestUnderlyingSnapshotRows} from "../../lib/LibTestUnderlyingSnapshotRows.sol";
import {LibUnderlyingSnapshot} from "../../../src/lib/LibUnderlyingSnapshot.sol";
import {LibProdTokenConfig, TokenConfig, UNDERLYING_SNAPSHOT_AS_OF} from "../../../src/lib/LibProdTokenConfig.sol";
import {LibProdTokenParams} from "../../../src/lib/LibProdTokenParams.sol";
import {LibLiveVaultUnderlying, LiveVaultUnderlying} from "../../../src/lib/LibLiveVaultUnderlying.sol";
import {
    LibUnderlyingSnapshotCode,
    UNDERLYING_SNAPSHOT_ROOT
} from "../../../src/generated/LibUnderlyingSnapshotCode.sol";
import {LibUnderlyingSnapshotBuilder, UnderlyingSnapshotRow} from "../../../script/LibUnderlyingSnapshotBuilder.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";

contract LibUnderlyingSnapshotTest is Test {
    function productionTokens() internal pure returns (address[] memory, TokenConfig[] memory) {
        TokenConfig[] memory configs = LibProdTokenConfig.productionTokenConfigs();
        address[] memory tokens = new address[](configs.length);
        for (uint256 i = 0; i < configs.length; i++) {
            tokens[i] = LibProdTokenParams.tokenAddress(configs[i]);
        }
        return (tokens, configs);
    }

    /// The rows `Build` generates: every production token, then every live vault address once.
    function productionRows() internal pure returns (UnderlyingSnapshotRow[] memory rows) {
        (address[] memory tokens, TokenConfig[] memory configs) = productionTokens();
        (LiveVaultUnderlying[] memory live,) = LibLiveVaultUnderlying.split();
        TokenConfig[] memory canonical = LibProdTokenConfig.canonicalTokenConfigs();
        rows = new UnderlyingSnapshotRow[](tokens.length + live.length);
        for (uint256 i = 0; i < tokens.length; i++) {
            rows[i] = UnderlyingSnapshotRow(tokens[i], configs[i].ticker, configs[i].underlyingName, configs[i].isin);
        }
        for (uint256 i = 0; i < live.length; i++) {
            TokenConfig memory config = LibLiveVaultUnderlying.configOf(live[i].underlying, canonical);
            rows[tokens.length + i] =
                UnderlyingSnapshotRow(live[i].receiptVault, config.ticker, config.underlyingName, config.isin);
        }
    }

    function deploy(uint256 asOf, UnderlyingSnapshotRow[] memory rows) internal returns (address, uint256) {
        (bytes memory rootCode, bytes[] memory shardCodes) = LibUnderlyingSnapshotBuilder.build(asOf, rows);
        return (LibTestDeploy.deployUnderlyingSnapshot(vm, rootCode, shardCodes), shardCodes.length);
    }

    /// The deployed generated snapshot holds every production token's current
    /// ticker, name and ISIN under its address.
    function testEveryProductionTokenReadsItsRow() external {
        LibTestDeploy.deployUnderlyingSnapshot(vm);
        (address[] memory tokens, TokenConfig[] memory configs) = productionTokens();
        for (uint256 i = 0; i < tokens.length; i++) {
            LibUnderlyingSnapshot.Lookup memory row = LibUnderlyingSnapshot.lookup(UNDERLYING_SNAPSHOT_ROOT, tokens[i]);
            assertEq(row.asOf, UNDERLYING_SNAPSHOT_AS_OF, "asOf");
            assertTrue(row.found, configs[i].ticker);
            assertEq(row.ticker, configs[i].ticker, "ticker");
            assertEq(row.name, configs[i].underlyingName, "name");
            assertEq(row.isin, configs[i].isin, "isin");
        }
    }

    /// The generated root and shards are what the builder makes from the
    /// production table and the live vaults today.
    function testGeneratedSnapshotMatchesTheProductionTable() external pure {
        (bytes memory rootCode, bytes[] memory shardCodes) =
            LibUnderlyingSnapshotBuilder.build(UNDERLYING_SNAPSHOT_AS_OF, productionRows());
        assertEq(rootCode, LibUnderlyingSnapshotCode.ROOT_CREATION_CODE, "root");
        bytes[] memory generated = LibUnderlyingSnapshotCode.shardCreationCodes();
        assertEq(shardCodes.length, generated.length, "shard count");
        for (uint256 i = 0; i < shardCodes.length; i++) {
            assertEq(shardCodes[i], generated[i], "shard");
        }
        assertEq(LibRainDeploy.zoltuAddress(rootCode), UNDERLYING_SNAPSHOT_ROOT, "root address");
    }

    function testNonMemberIsNotFound(address token) external {
        LibTestDeploy.deployUnderlyingSnapshot(vm);
        UnderlyingSnapshotRow[] memory rows = productionRows();
        for (uint256 i = 0; i < rows.length; i++) {
            vm.assume(token != rows[i].token);
        }
        LibUnderlyingSnapshot.Lookup memory row = LibUnderlyingSnapshot.lookup(UNDERLYING_SNAPSHOT_ROOT, token);
        assertEq(row.asOf, UNDERLYING_SNAPSHOT_AS_OF, "asOf");
        assertFalse(row.found, "found");
        assertEq(row.ticker, "", "ticker");
        assertEq(row.name, "", "name");
        assertEq(row.isin, "", "isin");
    }

    function assertRoundTrips(uint256 asOf, bytes32 seed, UnderlyingSnapshotRow[] memory rows)
        internal
        returns (uint256)
    {
        (address root, uint256 shardCount) = deploy(asOf, rows);
        for (uint256 i = 0; i < rows.length; i++) {
            LibUnderlyingSnapshot.Lookup memory row = LibUnderlyingSnapshot.lookup(root, rows[i].token);
            assertEq(row.asOf, asOf, "asOf");
            assertTrue(row.found, "found");
            assertEq(row.ticker, rows[i].ticker, "ticker");
            assertEq(row.name, rows[i].name, "name");
            assertEq(row.isin, rows[i].isin, "isin");
        }
        address outsider = address(uint160(uint256(keccak256(abi.encode(seed, "outsider")))));
        assertFalse(LibUnderlyingSnapshot.lookup(root, outsider).found, "outsider");
        return shardCount;
    }

    function testBuiltRowsRoundTrip(uint256 asOf, bytes32 seed, uint8 count) external {
        assertRoundTrips(asOf, seed, LibTestUnderlyingSnapshotRows.rowsFrom(vm, seed, bound(count, 1, 40)));
    }

    function testManyBuiltRowsRoundTripAcrossShards() external {
        bytes32 seed = keccak256("many rows");
        assertGt(
            assertRoundTrips(UNDERLYING_SNAPSHOT_AS_OF, seed, LibTestUnderlyingSnapshotRows.rowsFrom(vm, seed, 600)),
            1,
            "shard count"
        );
    }
}
