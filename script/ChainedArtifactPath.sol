// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

/// @notice Where a chained script writes its artifact, set by the chain before each `run()`.
abstract contract ChainedArtifactPath {
    string internal sChainArtifactPath;

    /// @notice Sets where the next `run()` writes its Safe Transaction Builder JSON.
    /// @param path The path.
    function setChainArtifactPath(string calldata path) external {
        sChainArtifactPath = path;
    }
}
