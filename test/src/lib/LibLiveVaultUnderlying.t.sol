// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibLiveVaultUnderlying, LiveVaultUnderlying} from "../../../src/lib/LibLiveVaultUnderlying.sol";
import {LibProdTokenConfig, TokenConfig} from "../../../src/lib/LibProdTokenConfig.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibUnderlyingSnapshot} from "../../../src/lib/LibUnderlyingSnapshot.sol";
import {UNDERLYING_SNAPSHOT_ROOT} from "../../../src/generated/LibUnderlyingSnapshotCode.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";

/// The generated snapshot and the overrides name every vault behind the upgraded beacon after its own underlying.
contract LibLiveVaultUnderlyingTest is Test {
    function setUp() external {
        LibTestDeploy.deployUnderlyingSnapshot(vm);
    }

    function isOverride(LiveVaultUnderlying[] memory overrides, LiveVaultUnderlying memory vault)
        internal
        pure
        returns (bool)
    {
        for (uint256 i = 0; i < overrides.length; i++) {
            if (overrides[i].chainId == vault.chainId && overrides[i].receiptVault == vault.receiptVault) return true;
        }
        return false;
    }

    /// Only Base's own vaults have a row, holding their own ticker, name and ISIN, so no vault on any chain,
    /// a third party's included, reads another token's row. Every renamed vault elsewhere has an override,
    /// which no later snapshot can outrank while its address has no row, and nothing else has one.
    function testEveryLiveVaultIsNamedAfterItsUnderlying() external view {
        LiveVaultUnderlying[] memory vaults = LibLiveVaultUnderlying.liveVaults();
        (, LiveVaultUnderlying[] memory overrides) = LibLiveVaultUnderlying.split();
        TokenConfig[] memory canonical = LibProdTokenConfig.canonicalTokenConfigs();
        uint256 expectedOverrides = 0;
        for (uint256 i = 0; i < vaults.length; i++) {
            LibUnderlyingSnapshot.Lookup memory row =
                LibUnderlyingSnapshot.lookup(UNDERLYING_SNAPSHOT_ROOT, vaults[i].receiptVault);
            bool onBase = vaults[i].chainId == LibSafeInvariants.BASE_CHAIN_ID;
            assertEq(row.found, onBase && vaults[i].renamed, vaults[i].underlying);
            if (row.found) {
                TokenConfig memory config = LibLiveVaultUnderlying.configOf(vaults[i].underlying, canonical);
                assertEq(row.ticker, config.ticker, vaults[i].underlying);
                assertEq(row.name, config.underlyingName, vaults[i].underlying);
                assertEq(row.isin, config.isin, vaults[i].underlying);
            }
            bool overridden = !onBase && vaults[i].renamed;
            assertEq(isOverride(overrides, vaults[i]), overridden, vaults[i].underlying);
            if (overridden) expectedOverrides++;
        }
        assertEq(overrides.length, expectedOverrides, "override count");
    }
}
