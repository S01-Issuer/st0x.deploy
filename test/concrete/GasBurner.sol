// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

/// @notice Writes fresh storage slots, to spend a known amount of gas.
contract GasBurner {
    mapping(uint256 => uint256) internal sSlots;
    uint256 internal sNext;

    /// @param slots How many fresh slots to write.
    function burn(uint256 slots) external {
        uint256 next = sNext;
        for (uint256 i = 0; i < slots; i++) {
            sSlots[next + i] = 1;
        }
        sNext = next + slots;
    }

    /// @param slots How many slots, from the first, to read and write again, each one more than it holds.
    function rewrite(uint256 slots) external {
        for (uint256 i = 0; i < slots; i++) {
            sSlots[i] += 1;
        }
    }

    /// @param index The slot to write.
    /// @param value The value to write.
    function set(uint256 index, uint256 value) external {
        sSlots[index] = value;
    }
}
