// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {LibTokenInvariants, TokenInstance} from "./LibTokenInvariants.sol";
import {LibSafeInvariants} from "./LibSafeInvariants.sol";

/// @notice A live receipt vault on one chain and the underlying it holds.
/// @param chainId The chain id.
/// @param receiptVault The receipt vault.
/// @param underlying The underlying ticker, the `LibProdTokenConfig` join key.
struct LiveVaultUnderlying {
    uint256 chainId;
    address receiptVault;
    string underlying;
}

/// @title LibLiveVaultUnderlying
/// @notice Splits the live receipt vaults of every token table into underlying
/// snapshot rows and owner `setUnderlying` overrides. The snapshot is one
/// contract read by address alone, and one address can be a different token on
/// another chain, so an address gets the row of the first chain in `chainIds`
/// that lists it, and each later chain holding another underlying there needs
/// an override.
library LibLiveVaultUnderlying {
    /// @notice The chains in row precedence. Robinhood and BSC go last: they
    /// created their copies in a different order, so their addresses are other
    /// tokens on the other chains.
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

    /// @notice Every live receipt vault, chain by chain in `chainIds` order.
    /// @return vaults The vaults.
    function liveVaults() internal pure returns (LiveVaultUnderlying[] memory vaults) {
        uint256[6] memory ids = chainIds();
        TokenInstance[][6] memory tables;
        uint256 total = 0;
        for (uint256 i = 0; i < ids.length; i++) {
            tables[i] = LibTokenInvariants.productionTokensForChainId(ids[i]);
            total += tables[i].length;
        }
        vaults = new LiveVaultUnderlying[](total);
        uint256 k = 0;
        for (uint256 i = 0; i < ids.length; i++) {
            for (uint256 j = 0; j < tables[i].length; j++) {
                vaults[k++] = LiveVaultUnderlying(ids[i], tables[i][j].receiptVault, tables[i][j].underlying);
            }
        }
    }

    /// @notice The live vaults split into one snapshot row per address and the
    /// overrides for the vaults whose address already has another underlying's
    /// row.
    /// @return rows The vault whose underlying each address's row holds.
    /// @return overrides The vaults the owner sets with `setUnderlying`.
    function split() internal pure returns (LiveVaultUnderlying[] memory rows, LiveVaultUnderlying[] memory overrides) {
        LiveVaultUnderlying[] memory vaults = liveVaults();
        LiveVaultUnderlying[] memory rowBuffer = new LiveVaultUnderlying[](vaults.length);
        LiveVaultUnderlying[] memory overrideBuffer = new LiveVaultUnderlying[](vaults.length);
        uint256 rowCount = 0;
        uint256 overrideCount = 0;
        for (uint256 i = 0; i < vaults.length; i++) {
            bool listed = false;
            for (uint256 j = 0; j < rowCount; j++) {
                if (rowBuffer[j].receiptVault == vaults[i].receiptVault) {
                    listed = true;
                    if (keccak256(bytes(rowBuffer[j].underlying)) != keccak256(bytes(vaults[i].underlying))) {
                        overrideBuffer[overrideCount++] = vaults[i];
                    }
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
