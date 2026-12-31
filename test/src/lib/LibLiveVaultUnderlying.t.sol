// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibLiveVaultUnderlying, LiveVaultUnderlying} from "../../../src/lib/LibLiveVaultUnderlying.sol";
import {LibProdTokenConfig, TokenConfig, UnknownUnderlying} from "../../../src/lib/LibProdTokenConfig.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibTokenInvariants, TokenInstance} from "../../../src/lib/LibTokenInvariants.sol";
import {LibUnderlyingSnapshot} from "../../../src/lib/LibUnderlyingSnapshot.sol";
import {LibSecurity} from "../../../src/lib/LibSecurity.sol";
import {LibStoxBeaconPerNetwork} from "../../../src/lib/LibStoxBeaconPerNetwork.sol";
import {UNDERLYING_SNAPSHOT_ROOT} from "../../../src/generated/LibUnderlyingSnapshotCode.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";

/// The generated snapshot and the overrides name every vault behind the upgraded beacon after its own underlying.
contract LibLiveVaultUnderlyingTest is Test {
    address constant A = address(0xA);
    address constant B = address(0xB);

    function setUp() external {
        LibTestDeploy.deployUnderlyingSnapshot(vm);
    }

    function liveVault(uint256 chainId, address receiptVault, string memory underlying)
        internal
        pure
        returns (LiveVaultUnderlying memory)
    {
        return LiveVaultUnderlying(chainId, receiptVault, underlying);
    }

    function pair(LiveVaultUnderlying memory first, LiveVaultUnderlying memory second)
        internal
        pure
        returns (LiveVaultUnderlying[] memory vaults)
    {
        vaults = new LiveVaultUnderlying[](2);
        vaults[0] = first;
        vaults[1] = second;
    }

    /// An address only Base lists, with one underlying, gets a row.
    function testBaseOnlyAddressHasARow() external pure {
        LiveVaultUnderlying[] memory vaults = pair(
            liveVault(LibSafeInvariants.BASE_CHAIN_ID, A, "MSTR"), liveVault(LibSafeInvariants.BASE_CHAIN_ID, B, "TSLA")
        );
        assertTrue(LibLiveVaultUnderlying.hasRow(vaults, vaults[0]));
    }

    /// An address another chain also lists gets no row, even with the same
    /// underlying, since the snapshot is read by address on every chain.
    function testAddressAlsoOnAnotherChainHasNoRow() external pure {
        LiveVaultUnderlying[] memory vaults = pair(
            liveVault(LibSafeInvariants.BASE_CHAIN_ID, A, "MSTR"),
            liveVault(LibSafeInvariants.ETHEREUM_CHAIN_ID, A, "MSTR")
        );
        assertFalse(LibLiveVaultUnderlying.hasRow(vaults, vaults[0]));
        assertFalse(LibLiveVaultUnderlying.hasRow(vaults, vaults[1]));
    }

    /// Two vaults at one Base address with different underlyings get no row.
    function testMismatchedUnderlyingHasNoRow() external pure {
        LiveVaultUnderlying[] memory vaults = pair(
            liveVault(LibSafeInvariants.BASE_CHAIN_ID, A, "MSTR"), liveVault(LibSafeInvariants.BASE_CHAIN_ID, A, "TSLA")
        );
        assertFalse(LibLiveVaultUnderlying.hasRow(vaults, vaults[0]));
        assertFalse(LibLiveVaultUnderlying.hasRow(vaults, vaults[1]));
    }

    /// A vault that tracks no share line gets no row.
    function testUnnamedVaultHasNoRow() external pure {
        LiveVaultUnderlying[] memory vaults = pair(
            liveVault(LibSafeInvariants.BASE_CHAIN_ID, A, ""), liveVault(LibSafeInvariants.BASE_CHAIN_ID, B, "TSLA")
        );
        assertFalse(LibLiveVaultUnderlying.hasRow(vaults, vaults[0]));
    }

    /// A Base address listed twice gives one row, and a vault with an underlying
    /// and no row becomes an override.
    function testSplitGivesOneRowPerAddress() external pure {
        LiveVaultUnderlying[] memory vaults = new LiveVaultUnderlying[](3);
        vaults[0] = liveVault(LibSafeInvariants.BASE_CHAIN_ID, A, "MSTR");
        vaults[1] = liveVault(LibSafeInvariants.BASE_CHAIN_ID, A, "MSTR");
        vaults[2] = liveVault(LibSafeInvariants.BSC_CHAIN_ID, B, "TSLA");
        (LiveVaultUnderlying[] memory rows, LiveVaultUnderlying[] memory overrides) =
            LibLiveVaultUnderlying.split(vaults);
        assertEq(rows.length, 1, "rows");
        assertEq(rows[0].receiptVault, A, "row");
        assertEq(overrides.length, 1, "overrides");
        assertEq(overrides[0].receiptVault, B, "override");
    }

    /// A canonical config outranks an unlisted one for the same underlying.
    function testConfigOfPrefersCanonical() external pure {
        TokenConfig[] memory canonical = new TokenConfig[](1);
        canonical[0] = LibProdTokenConfig.baseOnlyTokenConfigs()[0];
        canonical[0].isin = "US0000000001";
        assertEq(LibLiveVaultUnderlying.configOf(canonical[0].underlying, canonical).isin, "US0000000001");
    }

    function testConfigOfFallsBackToUnlisted() external pure {
        TokenConfig memory unlisted = LibProdTokenConfig.baseOnlyTokenConfigs()[0];
        assertEq(LibLiveVaultUnderlying.configOf(unlisted.underlying, new TokenConfig[](0)).isin, unlisted.isin);
    }

    function configOfEmptyCanonical(string memory underlying) external pure returns (TokenConfig memory) {
        return LibLiveVaultUnderlying.configOf(underlying, new TokenConfig[](0));
    }

    /// An underlying no list has, the empty one included, has no config.
    function testConfigOfRevertsForAnUnknownUnderlying() external {
        vm.expectRevert(abi.encodeWithSelector(UnknownUnderlying.selector, ""));
        this.configOfEmptyCanonical("");
        vm.expectRevert(abi.encodeWithSelector(UnknownUnderlying.selector, "NOPE"));
        this.configOfEmptyCanonical("NOPE");
    }

    /// Every override resolves to a config `setUnderlying` accepts, 0G's pending tokens included.
    function testEveryOverrideHasAConfig() external pure {
        (, LiveVaultUnderlying[] memory overrides) = LibLiveVaultUnderlying.split();
        TokenConfig[] memory canonical = LibProdTokenConfig.canonicalTokenConfigs();
        for (uint256 i = 0; i < overrides.length; i++) {
            TokenConfig memory config = LibLiveVaultUnderlying.configOf(overrides[i].underlying, canonical);
            assertEq(config.underlying, overrides[i].underlying, "underlying");
            assertTrue(LibSecurity.tickerWellFormed(bytes(config.ticker)), overrides[i].underlying);
            assertTrue(LibSecurity.nameWellFormed(bytes(config.underlyingName)), overrides[i].underlying);
            assertTrue(LibSecurity.isinWellFormed(config.isin), overrides[i].underlying);
        }
    }

    /// Every unlisted vault is on a chain the beacons are upgraded on.
    function testEveryUnlistedVaultIsOnAnUpgradedChain() external pure {
        LiveVaultUnderlying[] memory vaults = LibLiveVaultUnderlying.unlistedVaults();
        uint256[] memory ids = LibStoxBeaconPerNetwork.chainIds();
        for (uint256 i = 0; i < vaults.length; i++) {
            bool known = false;
            for (uint256 j = 0; j < ids.length; j++) {
                if (vaults[i].chainId == ids[j]) known = true;
            }
            assertTrue(known, vm.toString(vaults[i].receiptVault));
        }
    }

    /// Each of 0G's pending tokens is a live vault on 0G, with its own underlying. The shared deployer gives its
    /// address to another token on other chains, so the match is on 0G alone.
    function testEveryZerogPendingTokenIsALiveVaultOnZerog() external pure {
        TokenInstance[] memory pending = LibTokenInvariants.productionTokensZerogPending();
        LiveVaultUnderlying[] memory vaults = LibLiveVaultUnderlying.liveVaults();
        assertGt(pending.length, 0, "pending");
        for (uint256 i = 0; i < pending.length; i++) {
            uint256 found = 0;
            for (uint256 j = 0; j < vaults.length; j++) {
                if (vaults[j].chainId != LibSafeInvariants.ZEROG_CHAIN_ID) continue;
                if (vaults[j].receiptVault != pending[i].receiptVault) continue;
                assertEq(vaults[j].underlying, pending[i].underlying, pending[i].underlying);
                found++;
            }
            assertEq(found, 1, pending[i].underlying);
        }
    }

    /// Only Ethereum's two third party SALT notes and 0G's two slot placeholders track no share line, so every
    /// other vault off Base gets an override.
    function testOnlyTheSaltNotesAndPlaceholdersHaveNoUnderlying() external pure {
        LiveVaultUnderlying[] memory vaults = LibLiveVaultUnderlying.liveVaults();
        uint256 unnamed = 0;
        for (uint256 i = 0; i < vaults.length; i++) {
            if (bytes(vaults[i].underlying).length > 0) continue;
            unnamed++;
            bool knownAddress = vaults[i].receiptVault == 0xaAb11f0141C2AA6B9A3845EFdB1a6D16DC40924a
                || vaults[i].receiptVault == 0x516d6c697C40E24De9D17811e642a07a6D70Cf07;
            bool knownChain = vaults[i].chainId == LibSafeInvariants.ETHEREUM_CHAIN_ID
                || vaults[i].chainId == LibSafeInvariants.ZEROG_CHAIN_ID;
            assertTrue(knownAddress && knownChain, vm.toString(vaults[i].receiptVault));
        }
        assertEq(unnamed, 4, "unnamed vaults");
    }

    /// No vault is listed twice on one chain, so the fork tests' per-chain counts cannot hide an omission.
    function testLiveVaultsAreUniquePerChain() external pure {
        LiveVaultUnderlying[] memory vaults = LibLiveVaultUnderlying.liveVaults();
        for (uint256 i = 0; i < vaults.length; i++) {
            for (uint256 j = i + 1; j < vaults.length; j++) {
                assertFalse(
                    vaults[i].chainId == vaults[j].chainId && vaults[i].receiptVault == vaults[j].receiptVault,
                    vaults[i].underlying
                );
            }
        }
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
    /// a third party's included, reads another token's row. Every vault with an underlying elsewhere has an override,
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
            bool named = bytes(vaults[i].underlying).length > 0;
            assertEq(row.found, onBase && named, vaults[i].underlying);
            if (row.found) {
                TokenConfig memory config = LibLiveVaultUnderlying.configOf(vaults[i].underlying, canonical);
                assertEq(row.ticker, config.ticker, vaults[i].underlying);
                assertEq(row.name, config.underlyingName, vaults[i].underlying);
                assertEq(row.isin, config.isin, vaults[i].underlying);
            }
            bool overridden = !onBase && named;
            assertEq(isOverride(overrides, vaults[i]), overridden, vaults[i].underlying);
            if (overridden) expectedOverrides++;
        }
        assertEq(overrides.length, expectedOverrides, "override count");
    }
}
