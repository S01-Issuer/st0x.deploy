// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

/// @title LibScriptPath
/// @notice Splits the `/`-separated paths scripts read and write.
library LibScriptPath {
    /// @notice The index just past `path`'s last `/`, or zero.
    function nameStart(string memory path) private pure returns (uint256 start) {
        bytes memory pathBytes = bytes(path);
        for (uint256 i = 0; i < pathBytes.length; i++) {
            if (pathBytes[i] == "/") start = i + 1;
        }
    }

    /// @notice `path` from `start` for `length` bytes.
    function slice(string memory path, uint256 start, uint256 length) private pure returns (string memory) {
        bytes memory pathBytes = bytes(path);
        bytes memory out = new bytes(length);
        for (uint256 i = 0; i < length; i++) {
            out[i] = pathBytes[start + i];
        }
        return string(out);
    }

    /// @notice `path` after its last `/`.
    /// @param path The path.
    /// @return The file name.
    function basename(string memory path) internal pure returns (string memory) {
        uint256 start = nameStart(path);
        return slice(path, start, bytes(path).length - start);
    }

    /// @notice `path` up to and including its last `/`, or empty when it has none.
    /// @param path The path.
    /// @return The directory, with a trailing `/`.
    function dirname(string memory path) internal pure returns (string memory) {
        return slice(path, 0, nameStart(path));
    }
}
