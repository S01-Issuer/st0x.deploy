// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";

import {
    ZEROG_NEW_TOKENS_FIRST_SLOT,
    ZerogNewToken,
    zerogNewTokens
} from "../../../script/20261208-create-zerog-ant-zerostack.s.sol";
import {AssetIdKind, Region} from "../../../src/interface/IStoxTokenConfigV1.sol";
import {LibProdTokenConfig, TokenConfig} from "../../../src/lib/LibProdTokenConfig.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations} from "../../../src/lib/LibStoxMigrations.sol";
import {LibTokenInvariants, TokenInstance} from "../../../src/lib/LibTokenInvariants.sol";
import {LibTestSafeOwnerAddition} from "../../lib/LibTestSafeOwnerAddition.sol";
import {CreateZerogAntZerostackHarness} from "../../script/CreateZerogAntZerostackHarness.sol";
import {ZerogUnmintableTokenFixture} from "../../script/ZerogUnmintableTokenFixture.sol";

/// @title LibTokenInvariantsZerogPendingTest
/// @notice The 0G pending rows against live 0G at the block that created tANT and tZSTK.
contract LibTokenInvariantsZerogPendingTest is ZerogUnmintableTokenFixture {
    /// @notice The 0G block whose `CREATE_ZEROG_ANT_ZEROSTACK` bundle created tANT and tZSTK.
    uint256 internal constant ZEROG_ANT_ZEROSTACK_BLOCK = 53204446;

    /// @notice Each pending row is paired with the config of the same underlying, and neither is a production or
    /// off-Base row, so `configOf` cannot resolve it.
    function testPendingRowsPairWithTheirConfigsOutsideTheCanonicalTable() external pure {
        TokenInstance[] memory tokens = LibTokenInvariants.productionTokensZerogPending();
        TokenConfig[] memory configs = LibProdTokenConfig.zerogPendingTokenConfigs();
        TokenConfig[] memory production = LibProdTokenConfig.productionTokenConfigs();
        TokenConfig[] memory offBase = LibProdTokenConfig.offBaseTokenConfigs();
        assertEq(tokens.length, configs.length, "one row per config");
        for (uint256 i = 0; i < tokens.length; i++) {
            assertEq(tokens[i].underlying, configs[i].underlying, "paired by underlying");
            bytes32 key = keccak256(bytes(tokens[i].underlying));
            for (uint256 j = 0; j < production.length; j++) {
                assertTrue(keccak256(bytes(production[j].underlying)) != key, "not production");
            }
            for (uint256 j = 0; j < offBase.length; j++) {
                assertTrue(keccak256(bytes(offBase[j].underlying)) != key, "not off-Base");
            }
        }
    }

    /// @notice Each row holds the addresses the creation script derives for its slot, and each config the listing,
    /// name, symbol, and region the token was created and issued under.
    function testPendingRowsAreTheScriptsTokens() external {
        TokenInstance[] memory tokens = LibTokenInvariants.productionTokensZerogPending();
        TokenConfig[] memory configs = LibProdTokenConfig.zerogPendingTokenConfigs();
        ZerogNewToken[] memory created = zerogNewTokens();
        CreateZerogAntZerostackHarness script = new CreateZerogAntZerostackHarness("pending-offline");
        string[2] memory tickers = ["ANT", "ZSTK"];
        string[2] memory issuers = ["Anthropic, PBC", "ZeroStack Corp."];
        assertEq(tokens.length, tickers.length, "rows");
        assertEq(configs.length, tickers.length, "configs");
        assertEq(created.length, tickers.length, "created");
        for (uint256 i = 0; i < tokens.length; i++) {
            string memory label = tickers[i];
            TokenInstance memory derived = script.callToken(ZEROG_NEW_TOKENS_FIRST_SLOT + i);
            assertEq(tokens[i].underlying, tickers[i], string.concat(label, " row underlying"));
            assertEq(tokens[i].receipt, derived.receipt, string.concat(label, " derived receipt"));
            assertEq(tokens[i].receiptVault, derived.receiptVault, string.concat(label, " derived vault"));
            assertEq(tokens[i].wrappedTokenVault, derived.wrappedTokenVault, string.concat(label, " derived wrapper"));

            TokenConfig memory config = configs[i];
            assertEq(config.underlying, tickers[i], string.concat(label, " underlying"));
            assertEq(config.ticker, tickers[i], string.concat(label, " ticker"));
            assertEq(config.listingTicker, tickers[i], string.concat(label, " listingTicker"));
            assertEq(config.listingName, issuers[i], string.concat(label, " listingName"));
            assertEq(config.underlyingName, issuers[i], string.concat(label, " underlyingName"));
            assertEq(config.name, created[i].name, string.concat(label, " name"));
            assertEq(config.symbol, created[i].symbol, string.concat(label, " symbol"));
            assertEq(config.name, string.concat(issuers[i], " ST0x"), string.concat(label, " name pattern"));
            assertEq(config.symbol, string.concat("t", tickers[i]), string.concat(label, " symbol pattern"));
            assertEq(uint8(config.region), uint8(Region.US), string.concat(label, " region"));
            assertEq(uint8(config.assetId.kind), uint8(AssetIdKind.ISIN), string.concat(label, " asset id kind"));
        }
    }

    /// @notice At the creation block the script's post-state holds for both tokens, and each row's vault and wrapper
    /// have 18 decimals and refuse every mint.
    function testEachPendingRowIsALiveUnmintableZerogToken() external {
        vm.createSelectFork(LibStoxDeployNetworks.ZEROG, ZEROG_ANT_ZEROSTACK_BLOCK);
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK, "line at the creation");
        LibTestSafeOwnerAddition.addPinnedOwner(vm);
        new CreateZerogAntZerostackHarness("pending-fork").callAssertPostState();

        TokenInstance[] memory tokens = LibTokenInvariants.productionTokensZerogPending();
        for (uint256 i = 0; i < tokens.length; i++) {
            TokenInstance memory token = tokens[i];
            string memory label = token.underlying;
            assertEq(IERC20Metadata(token.receiptVault).decimals(), 18, string.concat(label, " vault decimals"));
            assertEq(IERC20Metadata(token.wrappedTokenVault).decimals(), 18, string.concat(label, " wrapper decimals"));
            assertMintRefused(token.receiptVault, token.wrappedTokenVault, address(0xBEEF));
        }
    }
}
