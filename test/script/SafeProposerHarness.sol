// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {SafeProposer} from "../../script/SafeProposer.sol";

/// @title SafeProposerHarness
/// @notice `SafeProposer` over a given queue file.
contract SafeProposerHarness is SafeProposer {
    string internal sQueueFile;

    constructor(string memory queue) {
        sQueueFile = queue;
    }

    function queueFile() internal view override returns (string memory) {
        return sQueueFile;
    }

    /// @return The queue file of the default hook.
    function defaultQueueFile() external view returns (string memory) {
        return super.queueFile();
    }
}
