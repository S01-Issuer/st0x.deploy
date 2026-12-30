// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {LibTokenInvariants, NoTokenTableForChain, TokenInstance} from "./LibTokenInvariants.sol";
import {LibSafeInvariants} from "./LibSafeInvariants.sol";

/// @notice A receipt vault behind the upgraded vault beacon on one chain.
/// @param chainId The chain id.
/// @param receiptVault The receipt vault.
/// @param underlying The underlying ticker, the `LibProdTokenConfig` join key,
/// or empty for a vault that is not one of the production tokens.
/// @param renamed Whether the upgrade renames the vault: a token table row,
/// not an unlisted vault.
struct LiveVaultUnderlying {
    uint256 chainId;
    address receiptVault;
    string underlying;
    bool renamed;
}

/// @title LibLiveVaultUnderlying
/// @notice Splits every receipt vault behind the upgraded vault beacon into
/// underlying snapshot rows and owner `setUnderlying` overrides. The snapshot
/// is one contract read by address alone, and the shared vault deployer gives
/// the same address to the token at the same creation index on every chain, so
/// an address gets a row only when no chain can hold another token there. Every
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

    /// @notice The bit of every chain whose vaults come from the shared vault
    /// deployer. Base's vaults have their own addresses.
    uint256 internal constant SHARED_DEPLOYER_CHAINS = 0x3e;

    /// @notice The vaults behind the upgraded beacon that no token table lists:
    /// Ethereum's two third party SALT notes, 0G's two slot placeholders and
    /// BSC's first 41 vaults, all at addresses other chains use for tokens.
    /// @return vaults The vaults.
    function unlistedVaults() internal pure returns (LiveVaultUnderlying[] memory vaults) {
        vaults = new LiveVaultUnderlying[](45);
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
            LibSafeInvariants.BSC_CHAIN_ID, 0x8500189061e2206Bc33Bf04DC10fFB1Fe7dED637, "MSTR", false
        );
        vaults[5] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xB41fD00d0bA60D9Ae8dCE405cB6AAd5710E5F84d, "TSLA", false
        );
        vaults[6] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x5100ED387Ab3ED37667199aD8f9F6D963157d28e, "COIN", false
        );
        vaults[7] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x484AaA9e6542774026b24aeD4EC3058400eD2439, "SPYM", false
        );
        vaults[8] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xc6100518997004eFb0701Da3c56000B3d093470a, "SIVR", false
        );
        vaults[9] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xeF63EdB9F39Dcd03C103A11e2e7E1878308b9586, "CRCL", false
        );
        vaults[10] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xf6A89b0c9FF897000E37bBD06397992278FfC50d, "NVDA", false
        );
        vaults[11] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xb9A1D1822F57f52959b8c5097A8322D534bceDEe, "IAU", false
        );
        vaults[12] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x47C2e6644eFDF58E86dA45dC60e0f67A65043B99, "PPLT", false
        );
        vaults[13] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x6615f3D82989949fa7d167b40FEc0Ef30cdbA476, "AMZN", false
        );
        vaults[14] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x00472aA0D0611F933c22b8148F02B0cDd1Ae5fbc, "BMNR", false
        );
        vaults[15] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x36b30F5B5D1AcD3D8135Afe7a5516A300021f139, "IBHG", false
        );
        vaults[16] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x344147366F648640076d363FAF659c214788E99d, "SGOV", false
        );
        vaults[17] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x5Aa65dfF455C7f18C21370086EaFaEe4f2b63608, "QQQM", false
        );
        vaults[18] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x2cc8DCfC649f9633C482C81473cC251226375fE3, "VWO", false
        );
        vaults[19] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xDf406836D5A092894ee5d5bdC7F58e5bdc8D196A, "ARKK", false
        );
        vaults[20] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x659Ea9dd1C833fc76E5328E0E616d8b9D9836dc3, "SPCX", false
        );
        vaults[21] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x6240E93f1A08d43002e52b210cD49c54C813D780, "CEG", false
        );
        vaults[22] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x5F5a1Bdc00ade7702ea5944B1374DC598dA3759f, "DRAM", false
        );
        vaults[23] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x7Ac659f601bEa2d9f490E0D0D8a68c4282fD9B21, "TSM", false
        );
        vaults[24] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xa3a7BEcF428b250Ec1b88Dbc65F579a9570670c7, "SKHY", false
        );
        vaults[25] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x77Ee94C8B85cF48a426F84B0F2d796eC77e41c7b, "ASML", false
        );
        vaults[26] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x2C845ed32c5fDE012eb14508d0d24BD3300B1D71, "MU", false
        );
        vaults[27] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xe2De878d8Ca6bA544BFE80a10fAb0395DF32Cff0, "AMD", false
        );
        vaults[28] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x503a69b2918DFA152eb0e0803174ed90ba5be756, "AVGO", false
        );
        vaults[29] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x26139195f7a82a52c62C4047F843C99c61Ed9a5E, "AMAT", false
        );
        vaults[30] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xe68A46547CdBBB181587B32cCD1A505Bedf0a994, "LRCX", false
        );
        vaults[31] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xb62E913f0cC881862527Fa7e41e1C98eEf09cedD, "TTWO", false
        );
        vaults[32] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xED0c085d92C262FB46937CB0B3C9763Af7fCCf30, "RKLB", false
        );
        vaults[33] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xDA52106FC0D44096Fd500E096b9045FdAc1d27B9, "GOOGL", false
        );
        vaults[34] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xC982730643321f3643436Eb4a6E910219Caa55f0, "AAPL", false
        );
        vaults[35] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x3b3936b5Ec170Cdb5823012dBF4dF1d56Cfa1ba5, "MSFT", false
        );
        vaults[36] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x15d415952a36D4cE80671e918B2531bdB25274E5, "LLY", false
        );
        vaults[37] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xf3875383506677BCdA6b9F12c48Ff7fE300970D7, "PTY", false
        );
        vaults[38] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xb526Bf49DAB7F72B772FEF4B6D572C254A454ef7, "INTC", false
        );
        vaults[39] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x50DE74136b67911799fc39B726bFC2707cCec769, "HOOD", false
        );
        vaults[40] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x06aE3f6CFaE124039902a79Da44ad2a4A4489250, "ORCL", false
        );
        vaults[41] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x1eE2cE9654FFa008029e8e328a95f45EBfB3bC63, "SMCI", false
        );
        vaults[42] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xb3f9A61b0e97c7F7Bb85Ea5E9Dad0da8f3496B57, "BABA", false
        );
        vaults[43] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0xdf4F0897Ec6f0C37Bfc974a815cA440A3c2C2e8B, "TQQQ", false
        );
        vaults[44] = LiveVaultUnderlying(
            LibSafeInvariants.BSC_CHAIN_ID, 0x334ccaD2e7D774F5e6A13437977dD0878926deF8, "FTF", false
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
        uint256 k = 0;
        for (uint256 i = 0; i < tables.length; i++) {
            for (uint256 j = 0; j < tables[i].length; j++) {
                vaults[k++] =
                    LiveVaultUnderlying(tableChains[i], tables[i][j].receiptVault, tables[i][j].underlying, true);
            }
        }
        for (uint256 i = 0; i < unlisted.length; i++) {
            vaults[k++] = unlisted[i];
        }
    }

    /// @notice The bit of `chainId` in `chainIds` order.
    /// @param chainId The chain id.
    /// @return The bit.
    function chainBit(uint256 chainId) internal pure returns (uint256) {
        uint256[6] memory ids = chainIds();
        for (uint256 i = 0; i < ids.length; i++) {
            if (ids[i] == chainId) return 1 << i;
        }
        revert NoTokenTableForChain(chainId);
    }

    /// @notice Whether the snapshot can hold a row for `vault`'s address: every
    /// vault there holds `vault`'s underlying, and the address is on Base alone
    /// or on every shared deployer chain, so no chain can create another token
    /// at it.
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
        return chains == chainBit(LibSafeInvariants.BASE_CHAIN_ID) || chains == SHARED_DEPLOYER_CHAINS;
    }

    /// @notice The snapshot rows, one per address, and the renamed vaults whose
    /// address has no row.
    /// @return rows A vault holding each row's underlying, in `liveVaults` order.
    /// @return overrides The vaults the owner names with `setUnderlying`.
    function split() internal pure returns (LiveVaultUnderlying[] memory rows, LiveVaultUnderlying[] memory overrides) {
        LiveVaultUnderlying[] memory vaults = liveVaults();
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
