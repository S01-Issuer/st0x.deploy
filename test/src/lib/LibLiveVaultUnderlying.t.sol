// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibLiveVaultUnderlying, LiveVaultUnderlying} from "../../../src/lib/LibLiveVaultUnderlying.sol";
import {LibProdTokenConfig, TokenConfig} from "../../../src/lib/LibProdTokenConfig.sol";
import {LibUnderlyingSnapshot} from "../../../src/lib/LibUnderlyingSnapshot.sol";
import {UNDERLYING_SNAPSHOT_ROOT} from "../../../src/generated/LibUnderlyingSnapshotCode.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";

/// The generated snapshot plus the overrides name every live vault on every chain after its own underlying.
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

    function matches(LibUnderlyingSnapshot.Lookup memory row, TokenConfig memory config) internal pure returns (bool) {
        return keccak256(bytes(row.ticker)) == keccak256(bytes(config.ticker))
            && keccak256(bytes(row.name)) == keccak256(bytes(config.underlyingName))
            && keccak256(bytes(row.isin)) == keccak256(bytes(config.isin));
    }

    /// A vault without an override reads its own ticker, name and ISIN from the snapshot. A vault with one has a
    /// row holding another underlying, so the override is what names it.
    function testEveryLiveVaultIsNamedAfterItsUnderlying() external view {
        LiveVaultUnderlying[] memory vaults = LibLiveVaultUnderlying.liveVaults();
        (, LiveVaultUnderlying[] memory overrides) = LibLiveVaultUnderlying.split();
        TokenConfig[] memory canonical = LibProdTokenConfig.canonicalTokenConfigs();
        for (uint256 i = 0; i < vaults.length; i++) {
            TokenConfig memory config = LibProdTokenConfig.configOf(vaults[i].underlying, canonical);
            LibUnderlyingSnapshot.Lookup memory row =
                LibUnderlyingSnapshot.lookup(UNDERLYING_SNAPSHOT_ROOT, vaults[i].receiptVault);
            assertTrue(row.found, vaults[i].underlying);
            if (isOverride(overrides, vaults[i])) {
                assertFalse(matches(row, config), vaults[i].underlying);
            } else {
                assertTrue(matches(row, config), vaults[i].underlying);
            }
        }
    }
}
