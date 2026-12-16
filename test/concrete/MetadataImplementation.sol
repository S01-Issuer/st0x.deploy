// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {ShortString, ShortStrings} from "@openzeppelin-contracts-5.7.0/utils/ShortStrings.sol";

/// @notice A beacon implementation that only answers `name` and `symbol`,
/// fixed at construction so proxies behind it read them without storage.
contract MetadataImplementation {
    ShortString private immutable NAME;
    ShortString private immutable SYMBOL;

    constructor(string memory name_, string memory symbol_) {
        NAME = ShortStrings.toShortString(name_);
        SYMBOL = ShortStrings.toShortString(symbol_);
    }

    function name() external view returns (string memory) {
        return ShortStrings.toString(NAME);
    }

    function symbol() external view returns (string memory) {
        return ShortStrings.toString(SYMBOL);
    }
}
