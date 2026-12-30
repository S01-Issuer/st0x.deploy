// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {LibTokenInvariants, NoTokenTableForChain, TokenInstance} from "./LibTokenInvariants.sol";
import {LibSafeInvariants} from "./LibSafeInvariants.sol";
import {LibProdTokenConfig, TokenConfig} from "./LibProdTokenConfig.sol";
import {AssetId, AssetIdKind, Region} from "../interface/IStoxTokenConfigV1.sol";

/// @notice A receipt vault behind the upgraded vault beacon on one chain.
/// @param chainId The chain id.
/// @param receiptVault The receipt vault.
/// @param underlying The underlying ticker, the `configOf` join key, or empty
/// for a vault that tracks no share line.
/// @param renamed Whether the vault is named after its underlying: S01's Safe
/// or a timelock owns it and it tracks a share line.
struct LiveVaultUnderlying {
    uint256 chainId;
    address receiptVault;
    string underlying;
    bool renamed;
}

/// @title LibLiveVaultUnderlying
/// @notice Splits every receipt vault behind the upgraded vault beacon into
/// underlying snapshot rows and owner `setUnderlying` overrides. The snapshot
/// is one contract read by address alone on every chain. The shared vault
/// deployer gives the same address to the token at the same creation index on
/// every chain it is on, Base included, so none of its addresses can hold a
/// row. Base's own deployer is on Base alone, so its vaults get the rows. Every
/// renamed vault at any other address is named by an override, which a later
/// snapshot cannot outrank because its address has no row.
library LibLiveVaultUnderlying {
    /// @notice The chains in listing order, index-aligned with the chain bits.
    /// @return The chain ids.
    function chainIds() internal pure returns (uint256[6] memory) {
        return [
            LibSafeInvariants.BASE_CHAIN_ID,
            LibSafeInvariants.ETHEREUM_CHAIN_ID,
            LibSafeInvariants.HYPEREVM_CHAIN_ID,
            LibSafeInvariants.ZEROG_CHAIN_ID,
            LibSafeInvariants.ROBINHOOD_CHAIN_ID,
            LibSafeInvariants.BSC_CHAIN_ID
        ];
    }

    /// @notice The vaults behind the upgraded beacon that no token table lists:
    /// Ethereum's two third party SALT notes and 0G's two slot placeholders,
    /// which track no share line; BSC's first 41 vaults, owned by the Safe; and
    /// Base's vaults owned by the Safe or the timelock. Base's vaults owned by
    /// anyone else are left out: only their owner can name them, and a row
    /// would name them without it. tSPLG tracks SPYM, the same fund renamed.
    /// @return vaults The vaults.
    function unlistedVaults() internal pure returns (LiveVaultUnderlying[] memory vaults) {
        vaults = new LiveVaultUnderlying[](74);
        vaults[0] = LiveVaultUnderlying(
            LibSafeInvariants.ETHEREUM_CHAIN_ID, 0xaAb11f0141C2AA6B9A3845EFdB1a6D16DC40924a, "", false
        );
        vaults[1] = LiveVaultUnderlying(
            LibSafeInvariants.ETHEREUM_CHAIN_ID, 0x516d6c697C40E24De9D17811e642a07a6D70Cf07, "", false
        );
        vaults[2] = LiveVaultUnderlying(
            LibSafeInvariants.ZEROG_CHAIN_ID, 0xaAb11f0141C2AA6B9A3845EFdB1a6D16DC40924a, "", false
        );
        vaults[3] = LiveVaultUnderlying(
            LibSafeInvariants.ZEROG_CHAIN_ID, 0x516d6c697C40E24De9D17811e642a07a6D70Cf07, "", false
        );
        vaults[4] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x8500189061e2206Bc33Bf04DC10fFB1Fe7dED637, "MSTR", true
        );
        vaults[5] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xB41fD00d0bA60D9Ae8dCE405cB6AAd5710E5F84d, "TSLA", true
        );
        vaults[6] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x5100ED387Ab3ED37667199aD8f9F6D963157d28e, "COIN", true
        );
        vaults[7] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x484AaA9e6542774026b24aeD4EC3058400eD2439, "SPYM", true
        );
        vaults[8] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xc6100518997004eFb0701Da3c56000B3d093470a, "SIVR", true
        );
        vaults[9] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xeF63EdB9F39Dcd03C103A11e2e7E1878308b9586, "CRCL", true
        );
        vaults[10] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xf6A89b0c9FF897000E37bBD06397992278FfC50d, "NVDA", true
        );
        vaults[11] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xb9A1D1822F57f52959b8c5097A8322D534bceDEe, "IAU", true
        );
        vaults[12] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x47C2e6644eFDF58E86dA45dC60e0f67A65043B99, "PPLT", true
        );
        vaults[13] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x6615f3D82989949fa7d167b40FEc0Ef30cdbA476, "AMZN", true
        );
        vaults[14] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x00472aA0D0611F933c22b8148F02B0cDd1Ae5fbc, "BMNR", true
        );
        vaults[15] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x36b30F5B5D1AcD3D8135Afe7a5516A300021f139, "IBHG", true
        );
        vaults[16] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x344147366F648640076d363FAF659c214788E99d, "SGOV", true
        );
        vaults[17] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x5Aa65dfF455C7f18C21370086EaFaEe4f2b63608, "QQQM", true
        );
        vaults[18] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x2cc8DCfC649f9633C482C81473cC251226375fE3, "VWO", true
        );
        vaults[19] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xDf406836D5A092894ee5d5bdC7F58e5bdc8D196A, "ARKK", true
        );
        vaults[20] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x659Ea9dd1C833fc76E5328E0E616d8b9D9836dc3, "SPCX", true
        );
        vaults[21] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x6240E93f1A08d43002e52b210cD49c54C813D780, "CEG", true
        );
        vaults[22] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x5F5a1Bdc00ade7702ea5944B1374DC598dA3759f, "DRAM", true
        );
        vaults[23] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x7Ac659f601bEa2d9f490E0D0D8a68c4282fD9B21, "TSM", true
        );
        vaults[24] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xa3a7BEcF428b250Ec1b88Dbc65F579a9570670c7, "SKHY", true
        );
        vaults[25] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x77Ee94C8B85cF48a426F84B0F2d796eC77e41c7b, "ASML", true
        );
        vaults[26] =
            LiveVaultUnderlying(LibSafeInvariants.BSC_CHAIN_ID, 0x2C845ed32c5fDE012eb14508d0d24BD3300B1D71, "MU", true);
        vaults[27] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xe2De878d8Ca6bA544BFE80a10fAb0395DF32Cff0, "AMD", true
        );
        vaults[28] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x503a69b2918DFA152eb0e0803174ed90ba5be756, "AVGO", true
        );
        vaults[29] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x26139195f7a82a52c62C4047F843C99c61Ed9a5E, "AMAT", true
        );
        vaults[30] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xe68A46547CdBBB181587B32cCD1A505Bedf0a994, "LRCX", true
        );
        vaults[31] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xb62E913f0cC881862527Fa7e41e1C98eEf09cedD, "TTWO", true
        );
        vaults[32] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xED0c085d92C262FB46937CB0B3C9763Af7fCCf30, "RKLB", true
        );
        vaults[33] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xDA52106FC0D44096Fd500E096b9045FdAc1d27B9, "GOOGL", true
        );
        vaults[34] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xC982730643321f3643436Eb4a6E910219Caa55f0, "AAPL", true
        );
        vaults[35] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x3b3936b5Ec170Cdb5823012dBF4dF1d56Cfa1ba5, "MSFT", true
        );
        vaults[36] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x15d415952a36D4cE80671e918B2531bdB25274E5, "LLY", true
        );
        vaults[37] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xf3875383506677BCdA6b9F12c48Ff7fE300970D7, "PTY", true
        );
        vaults[38] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xb526Bf49DAB7F72B772FEF4B6D572C254A454ef7, "INTC", true
        );
        vaults[39] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x50DE74136b67911799fc39B726bFC2707cCec769, "HOOD", true
        );
        vaults[40] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x06aE3f6CFaE124039902a79Da44ad2a4A4489250, "ORCL", true
        );
        vaults[41] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x1eE2cE9654FFa008029e8e328a95f45EBfB3bC63, "SMCI", true
        );
        vaults[42] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xb3f9A61b0e97c7F7Bb85Ea5E9Dad0da8f3496B57, "BABA", true
        );
        vaults[43] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xdf4F0897Ec6f0C37Bfc974a815cA440A3c2C2e8B, "TQQQ", true
        );
        vaults[44] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x334ccaD2e7D774F5e6A13437977dD0878926deF8, "FTF", true
        );
        vaults[45] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xDFeD616B3246306c72c634f8fD1f9def21C763E7, "RKLB", true
        );
        vaults[46] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x821fA59BDff190443E2F4212953B58219d3be664, "SPYM", true
        );
        vaults[47] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x3Ee8455a2CE06830218c87De27A859d4a428a79D, "TSLA", true
        );
        vaults[48] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xDA1087ceAC09c8ca1FFf9283D4Db6fac24691766, "AMZN", true
        );
        vaults[49] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xe4C2f86fBCC314F9298e8e7fc4359A9194685a3A, "NVDA", true
        );
        vaults[50] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xA51a91845815a80ac70807d39544E6c6eACfB70d, "MSTR", true
        );
        vaults[51] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x3d28020D2531a7d1D1152a8FA3E6763f508226B2, "QSEP", true
        );
        vaults[52] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x936C906E9839b09F874090624D57Bc20ca562189, "IAU", true
        );
        vaults[53] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x74A5c92Fe1185bDc4DCC0ebA4A42DC090B46bE9E, "COIN", true
        );
        vaults[54] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x135c095Beeb69881e1Fb1EfB4599518E4977C3cd, "SIVR", true
        );
        vaults[55] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x8104aCbD0f748F4C3d327B56F54dfBf59F0540b3, "CRCL", true
        );
        vaults[56] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xA134E0Cfa73Fd0c7460Fe5321d8d035e110E3AfB, "PPLT", true
        );
        vaults[57] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xDeb89fb5406d04f17173C1e6A72bF797DF0C7330, "BMNR", true
        );
        vaults[58] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xAd206bA0CB873778C3c333D5fb9D5dbAD23Bfd3B, "RKLB", true
        );
        vaults[59] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xE729C5D758f1F1Ba4Ef19742e6a807B646eD5278, "SPYM", true
        );
        vaults[60] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x7E03988887fC2480c7814E373A3a563660E3E77B, "RKLB", true
        );
        vaults[61] =
            LiveVaultUnderlying(LibSafeInvariants.BASE_CHAIN_ID, LibTokenInvariants.QSEP_RECEIPT_VAULT, "QSEP", true);
        vaults[62] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x01C07a1D4F569e0AAe674B3509b3AAB57Ee73bd4, "QQQM", true
        );
        vaults[63] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xE63904F6c8eF88c6640AC2197CCCa6f036B182A1, "VWO", true
        );
        vaults[64] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xdC33ce232a0cdE841d3a3092C6A91786381E6B76, "ARKK", true
        );
        vaults[65] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xAF07a843A6221d3E6540122Fa712DF8541B05E26, "META", true
        );
        vaults[66] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xDdB07ADd0e23BB7eC97f53C0959d9c6Cc09624f4, "AIR.PA", true
        );
        vaults[67] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x9610C265EB8F38B22Fec78498C74924D9fe55891, "BMW.DE", true
        );
        vaults[68] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xF5245a17E5eb64D53dEa213d40aBa01821D465Cd, "MC.PA", true
        );
        vaults[69] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xa662066a60964a528aD05209139a79BDa3a7577f, "SIE.DE", true
        );
        vaults[70] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x07d7ca9384812b86e7E429473dF354fb59DA73A0, "MBG.DE", true
        );
        vaults[71] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x725E0Df28D1EB09338f63776B76bCfc00f3b6f44, "RHM.DE", true
        );
        vaults[72] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0x47C04A6f705f755C10641E975607ecE8f18BC60c, "GM", true
        );
        vaults[73] = LiveVaultUnderlying(
            LibSafeInvariants.BASE_CHAIN_ID, 0xBAf11c95e73b3091D1133E68C14c9ff1ce848563, "WMT", true
        );
    }

    /// @notice Every receipt vault behind the upgraded beacon: the token tables
    /// in `chainIds` order, 0G's pending tokens, then `unlistedVaults`.
    /// @return vaults The vaults.
    function liveVaults() internal pure returns (LiveVaultUnderlying[] memory vaults) {
        uint256[6] memory ids = chainIds();
        TokenInstance[][7] memory tables;
        uint256[7] memory tableChains;
        uint256 total = 0;
        for (uint256 i = 0; i < ids.length; i++) {
            tables[i] = LibTokenInvariants.productionTokensForChainId(ids[i]);
            tableChains[i] = ids[i];
        }
        tables[6] = LibTokenInvariants.productionTokensZerogPending();
        tableChains[6] = LibSafeInvariants.ZEROG_CHAIN_ID;
        for (uint256 i = 0; i < tables.length; i++) {
            total += tables[i].length;
        }
        LiveVaultUnderlying[] memory unlisted = unlistedVaults();
        vaults = new LiveVaultUnderlying[](total + unlisted.length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < tables.length; i++) {
            for (uint256 j = 0; j < tables[i].length; j++) {
                vaults[cursor++] =
                    LiveVaultUnderlying(tableChains[i], tables[i][j].receiptVault, tables[i][j].underlying, true);
            }
        }
        for (uint256 i = 0; i < unlisted.length; i++) {
            vaults[cursor++] = unlisted[i];
        }
    }

    /// @notice The bit of `chainId` in `chainIds` order.
    /// @param chainId The chain id.
    /// @return The bit.
    function chainBit(uint256 chainId) internal pure returns (uint256) {
        uint256[6] memory ids = chainIds();
        for (uint256 i = 0; i < ids.length; i++) {
            // forge-lint: disable-next-line(incorrect-shift)
            if (ids[i] == chainId) return 1 << i;
        }
        revert NoTokenTableForChain(chainId);
    }

    /// @notice Whether the snapshot can hold a row for `vault`'s address: every
    /// vault there holds `vault`'s underlying, and the address is on Base alone,
    /// where only Base's own deployer creates vaults.
    /// @param vaults Every vault behind the upgraded beacon.
    /// @param vault The vault.
    /// @return Whether the address gets a row.
    function hasRow(LiveVaultUnderlying[] memory vaults, LiveVaultUnderlying memory vault)
        internal
        pure
        returns (bool)
    {
        if (bytes(vault.underlying).length == 0) return false;
        bytes32 underlying = keccak256(bytes(vault.underlying));
        uint256 chains = 0;
        for (uint256 i = 0; i < vaults.length; i++) {
            if (vaults[i].receiptVault != vault.receiptVault) continue;
            if (keccak256(bytes(vaults[i].underlying)) != underlying) return false;
            chains |= chainBit(vaults[i].chainId);
        }
        return chains == chainBit(LibSafeInvariants.BASE_CHAIN_ID);
    }

    /// @notice The configs of the underlyings no production table has: the
    /// share lines of Base vaults that were never deployed to other chains.
    /// @return configs The configs.
    function unlistedConfigs() internal pure returns (TokenConfig[] memory configs) {
        configs = new TokenConfig[](3);
        configs[0] = TokenConfig({
            underlying: "QSEP",
            ticker: "QSEP",
            assetId: AssetId({kind: AssetIdKind.ISIN, id: "US74736R1068"}),
            listingTicker: "QSEP",
            listingName: "QS Energy Inc",
            name: "QS Energy Inc ST0x",
            symbol: "tQSEP",
            region: Region.US,
            underlyingName: "QS Energy Inc",
            isin: "US74736R1068"
        });
        configs[1] = TokenConfig({
            underlying: "META",
            ticker: "META",
            assetId: AssetId({kind: AssetIdKind.ISIN, id: "US30303M1027"}),
            listingTicker: "META",
            listingName: "Meta Platforms, Inc.",
            name: "Meta Platforms, Inc. ST0x",
            symbol: "tMETA",
            region: Region.US,
            underlyingName: "Meta Platforms, Inc.",
            isin: "US30303M1027"
        });
        configs[2] = TokenConfig({
            underlying: "GM",
            ticker: "GM",
            assetId: AssetId({kind: AssetIdKind.ISIN, id: "US37045V1008"}),
            listingTicker: "GM",
            listingName: "General Motors Company",
            name: "General Motors Company ST0x",
            symbol: "tGM",
            region: Region.US,
            underlyingName: "General Motors Company",
            isin: "US37045V1008"
        });
    }

    /// @notice The config of `underlying` in `canonical`, else in
    /// `unlistedConfigs` or `LibProdTokenConfig.zerogPendingTokenConfigs()`.
    /// @param underlying The ticker join key.
    /// @param canonical `LibProdTokenConfig.canonicalTokenConfigs()`.
    /// @return The config. Reverts `UnknownUnderlying` when none has one.
    function configOf(string memory underlying, TokenConfig[] memory canonical)
        internal
        pure
        returns (TokenConfig memory)
    {
        TokenConfig[] memory unlisted = unlistedConfigs();
        TokenConfig[] memory zerogPending = LibProdTokenConfig.zerogPendingTokenConfigs();
        TokenConfig[] memory fallbacks = new TokenConfig[](unlisted.length + zerogPending.length);
        for (uint256 i = 0; i < unlisted.length; i++) {
            fallbacks[i] = unlisted[i];
        }
        for (uint256 i = 0; i < zerogPending.length; i++) {
            fallbacks[unlisted.length + i] = zerogPending[i];
        }
        return LibProdTokenConfig.rowIn(underlying, canonical, fallbacks);
    }

    /// @notice `split` over `liveVaults`.
    /// @return rows A vault holding each row's underlying, in `liveVaults` order.
    /// @return overrides The vaults the owner names with `setUnderlying`.
    function split() internal pure returns (LiveVaultUnderlying[] memory rows, LiveVaultUnderlying[] memory overrides) {
        return split(liveVaults());
    }

    /// @notice The snapshot rows, one per address, and the renamed vaults whose
    /// address has no row.
    /// @param vaults Every vault behind the upgraded beacon.
    /// @return rows A vault holding each row's underlying, in `vaults` order.
    /// @return overrides The vaults the owner names with `setUnderlying`.
    function split(LiveVaultUnderlying[] memory vaults)
        internal
        pure
        returns (LiveVaultUnderlying[] memory rows, LiveVaultUnderlying[] memory overrides)
    {
        LiveVaultUnderlying[] memory rowBuffer = new LiveVaultUnderlying[](vaults.length);
        LiveVaultUnderlying[] memory overrideBuffer = new LiveVaultUnderlying[](vaults.length);
        uint256 rowCount = 0;
        uint256 overrideCount = 0;
        for (uint256 i = 0; i < vaults.length; i++) {
            if (!hasRow(vaults, vaults[i])) {
                if (vaults[i].renamed) overrideBuffer[overrideCount++] = vaults[i];
                continue;
            }
            bool listed = false;
            for (uint256 j = 0; j < rowCount; j++) {
                if (rowBuffer[j].receiptVault == vaults[i].receiptVault) {
                    listed = true;
                    break;
                }
            }
            if (!listed) rowBuffer[rowCount++] = vaults[i];
        }
        rows = new LiveVaultUnderlying[](rowCount);
        for (uint256 i = 0; i < rowCount; i++) {
            rows[i] = rowBuffer[i];
        }
        overrides = new LiveVaultUnderlying[](overrideCount);
        for (uint256 i = 0; i < overrideCount; i++) {
            overrides[i] = overrideBuffer[i];
        }
    }
}
