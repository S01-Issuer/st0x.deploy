// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibProdTokenConfig, TokenConfig, Region, UnknownUnderlying} from "../../../src/lib/LibProdTokenConfig.sol";
import {AssetIdKind} from "../../../src/interface/IStoxTokenConfigV1.sol";
import {LibTokenInvariants, TokenInstance} from "../../../src/lib/LibTokenInvariants.sol";

/// @title LibProdTokenConfigTest
/// @notice Pins the deploy-input token config against the deployed Base
/// address table (order + keys must align).
contract LibProdTokenConfigTest is Test {
    /// The config table and the Base address table pair by index over every
    /// row Base carries: same `underlying` in the same order. The config table
    /// may run AHEAD of Base — a row is authored when a ticker is chosen and
    /// Base is pinned when its deploy lands, and `_selectMissing` reads only
    /// the rows Base carries — but a config table SHORTER than Base would
    /// leave a deployed token with no name/symbol to copy, so that is the
    /// failure.
    function testConfigAlignsWithBaseTokenTable() external pure {
        TokenConfig[] memory configs = LibProdTokenConfig.productionTokenConfigs();
        TokenInstance[] memory tokens = LibTokenInvariants.productionTokensBase();
        assertGe(configs.length, tokens.length, "config table shorter than Base table");
        for (uint256 i = 0; i < tokens.length; i++) {
            assertEq(configs[i].underlying, tokens[i].underlying, "underlying order/key mismatch");
        }
    }

    /// No `underlying` appears twice in the config table — guards the
    /// ahead-of-Base window, where a ticker authored early could be appended
    /// a second time when its Base deploy is pinned.
    function testConfigHasNoDuplicateUnderlyings() external pure {
        TokenConfig[] memory configs = LibProdTokenConfig.productionTokenConfigs();
        for (uint256 i = 0; i < configs.length; i++) {
            for (uint256 j = i + 1; j < configs.length; j++) {
                assertNotEq(
                    keccak256(bytes(configs[i].underlying)),
                    keccak256(bytes(configs[j].underlying)),
                    string.concat("duplicate config underlying: ", configs[i].underlying)
                );
            }
        }
    }

    /// The Base-only rows follow the production naming: symbol "t" + underlying, name "<underlyingName> ST0x",
    /// listing ticker and name equal to the underlying's, US region, ISIN asset id.
    function testBaseOnlyRowsFollowTheProductionNaming() external pure {
        TokenConfig[] memory rows = LibProdTokenConfig.baseOnlyTokenConfigs();
        for (uint256 i = 0; i < rows.length; i++) {
            assertEq(rows[i].ticker, rows[i].underlying, rows[i].underlying);
            assertEq(rows[i].symbol, string.concat("t", rows[i].underlying), rows[i].underlying);
            assertEq(rows[i].name, string.concat(rows[i].underlyingName, " ST0x"), rows[i].underlying);
            assertEq(rows[i].listingTicker, rows[i].ticker, rows[i].underlying);
            assertEq(rows[i].listingName, rows[i].underlyingName, rows[i].underlying);
            assertEq(uint8(rows[i].region), uint8(Region.US), rows[i].underlying);
            assertEq(uint8(rows[i].assetId.kind), uint8(AssetIdKind.ISIN), rows[i].underlying);
        }
    }

    /// Every row is filled in and its symbol is "t" + its underlying key, so
    /// a `setUnderlying` batch that takes the ticker from `underlying` leaves
    /// each receipt vault's `symbol()` unchanged.
    function testSymbolIsTPlusUnderlying() external pure {
        TokenConfig[] memory configs = LibProdTokenConfig.productionTokenConfigs();
        assertGt(configs.length, 0);
        for (uint256 rowIndex = 0; rowIndex < configs.length; rowIndex++) {
            assertGt(bytes(configs[rowIndex].underlying).length, 0, "empty underlying");
            assertGt(bytes(configs[rowIndex].name).length, 0, configs[rowIndex].underlying);
            assertEq(
                configs[rowIndex].symbol, string.concat("t", configs[rowIndex].underlying), configs[rowIndex].underlying
            );
        }
    }

    function testTestRowsAreTheUsAndEuTestTokens() external pure {
        TokenConfig[] memory configs = LibProdTokenConfig.testTokenConfigs();
        assertEq(configs.length, 2, "test rows");
        assertEq(configs[0].underlying, "USTEST");
        assertEq(configs[0].name, "US Test ST0x");
        assertEq(configs[0].symbol, "tUSTEST");
        assertEq(uint8(configs[0].region), uint8(Region.US));
        assertEq(configs[1].underlying, "EUTEST");
        assertEq(configs[1].name, "EU Test ST0x");
        assertEq(configs[1].symbol, "tEUTEST");
        assertEq(uint8(configs[1].region), uint8(Region.EU));
    }

    function testRegionOf() external pure {
        assertEq(uint8(LibProdTokenConfig.regionOf("MC")), uint8(Region.EU));
        assertEq(uint8(LibProdTokenConfig.regionOf("SNES")), uint8(Region.US));
    }

    function externalRegionOf(string memory underlying) external pure returns (Region) {
        return LibProdTokenConfig.regionOf(underlying);
    }

    function externalConfigOf(string memory underlying) external pure returns (TokenConfig memory) {
        return LibProdTokenConfig.configOf(underlying);
    }

    /// `configOf` refuses a key with no row, including near misses.
    function testConfigOfUnknownUnderlyingReverts() external {
        vm.expectRevert(abi.encodeWithSelector(UnknownUnderlying.selector, "MC.DE"));
        this.externalConfigOf("MC.DE");
        vm.expectRevert(abi.encodeWithSelector(UnknownUnderlying.selector, ""));
        this.externalConfigOf("");
        vm.expectRevert(abi.encodeWithSelector(UnknownUnderlying.selector, "nvda"));
        this.externalConfigOf("nvda");
    }

    /// `configOf` returns every row by its own key.
    function testConfigOfReturnsEveryRowByItsKey() external pure {
        TokenConfig[] memory configs = LibProdTokenConfig.productionTokenConfigs();
        for (uint256 rowIndex = 0; rowIndex < configs.length; rowIndex++) {
            TokenConfig memory found = LibProdTokenConfig.configOf(configs[rowIndex].underlying);
            assertEq(found.underlying, configs[rowIndex].underlying);
            assertEq(found.name, configs[rowIndex].name);
            assertEq(found.symbol, configs[rowIndex].symbol);
            assertEq(found.underlyingName, configs[rowIndex].underlyingName);
            assertEq(uint8(found.region), uint8(configs[rowIndex].region));
        }
    }

    function testRegionOfUnknownUnderlyingReverts() external {
        vm.expectRevert(abi.encodeWithSelector(UnknownUnderlying.selector, "MC.DE"));
        this.externalRegionOf("MC.DE");
    }
}
