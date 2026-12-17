// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {LibProdDeployV4 as V4} from "../generated/LibProdDeployV4.sol";

/// @title LibLiveBeaconUpgrade
/// @notice The implementations every chain's live beacons are upgraded to, index-aligned with
/// `LibBeaconInvariants.prodBeaconsForChainId`.
library LibLiveBeaconUpgrade {
    /// @return The four implementations.
    function implementations() internal pure returns (address[4] memory) {
        return [
            V4.STOX_RECEIPT_0_1_36,
            V4.STOX_RECEIPT_VAULT_0_1_36,
            V4.STOX_WRAPPED_TOKEN_VAULT_0_1_36,
            V4.ST0X_ORCHESTRATOR_0_1_36
        ];
    }

    /// @return The four implementations' code hashes, index-aligned with `implementations`.
    function codeHashes() internal pure returns (bytes32[4] memory) {
        return [
            V4.STOX_RECEIPT_CODEHASH_0_1_36,
            V4.STOX_RECEIPT_VAULT_CODEHASH_0_1_36,
            V4.STOX_WRAPPED_TOKEN_VAULT_CODEHASH_0_1_36,
            V4.ST0X_ORCHESTRATOR_CODEHASH_0_1_36
        ];
    }
}
