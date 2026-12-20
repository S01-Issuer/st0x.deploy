// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

/// @dev The storage slot of a Safe v1.4.1's `nonce`.
uint256 constant SAFE_NONCE_SLOT = 5;

/// @notice Delegatecalled by a Safe, writes the Safe's nonce.
contract SafeNonceWriter {
    /// @param nonce The nonce the Safe is left at.
    function writeNonce(uint256 nonce) external {
        assembly ("memory-safe") {
            sstore(SAFE_NONCE_SLOT, nonce)
        }
    }
}
