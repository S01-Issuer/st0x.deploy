// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibLiveVaultUnderlying, LiveVaultUnderlying} from "../../../src/lib/LibLiveVaultUnderlying.sol";
import {LibProdTokenConfig, TokenConfig} from "../../../src/lib/LibProdTokenConfig.sol";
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

    function configOf(string memory underlying) internal pure returns (TokenConfig memory) {
        TokenConfig[] memory pending = LibProdTokenConfig.zerogPendingTokenConfigs();
        for (uint256 i = 0; i < pending.length; i++) {
            if (keccak256(bytes(pending[i].underlying)) == keccak256(bytes(underlying))) return pending[i];
        }
        return LibProdTokenConfig.configOf(underlying);
    }

    /// A row a vault finds holds that vault's own ticker, name and ISIN, so no vault, a third party's included,
    /// reads another token's row. A renamed vault without a row has an override, which no later snapshot can
    /// outrank while its address has no row.
    function testEveryLiveVaultIsNamedAfterItsUnderlying() external view {
        LiveVaultUnderlying[] memory vaults = LibLiveVaultUnderlying.liveVaults();
        (, LiveVaultUnderlying[] memory overrides) = LibLiveVaultUnderlying.split();
        for (uint256 i = 0; i < vaults.length; i++) {
            LibUnderlyingSnapshot.Lookup memory row =
                LibUnderlyingSnapshot.lookup(UNDERLYING_SNAPSHOT_ROOT, vaults[i].receiptVault);
            if (row.found) {
                assertGt(bytes(vaults[i].underlying).length, 0, "unnamed vault has a row");
                TokenConfig memory config = configOf(vaults[i].underlying);
                assertEq(row.ticker, config.ticker, vaults[i].underlying);
                assertEq(row.name, config.underlyingName, vaults[i].underlying);
                assertEq(row.isin, config.isin, vaults[i].underlying);
                assertFalse(isOverride(overrides, vaults[i]), vaults[i].underlying);
            } else if (vaults[i].renamed) {
                assertTrue(isOverride(overrides, vaults[i]), vaults[i].underlying);
            }
        }
    }
}
