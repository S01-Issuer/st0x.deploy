// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {AuthorMigrationChain} from "../../script/20261213-author-migration-chain.s.sol";

/// @notice Exposes the chain's own `queuePath()`, which the harness overrides.
contract AuthorMigrationChainQueuePath is AuthorMigrationChain {
    /// @return The queue file the chain reads.
    function callQueuePath() external view returns (string memory) {
        return queuePath();
    }
}
