// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {MockERC20} from "./MockERC20.sol";

/// @dev ERC20 asset exposing settable `underlyingTicker()` / `underlyingName()`
/// getters, standing in for a `StoxReceiptVault`.
contract MockUnderlyingERC20 is MockERC20 {
    string internal sUnderlyingTicker;
    string internal sUnderlyingName;

    function setUnderlyingValues(string memory newTicker, string memory newName) external {
        sUnderlyingTicker = newTicker;
        sUnderlyingName = newName;
    }

    function underlyingTicker() external view returns (string memory) {
        return sUnderlyingTicker;
    }

    function underlyingName() external view returns (string memory) {
        return sUnderlyingName;
    }
}
