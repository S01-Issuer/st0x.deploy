// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {CreateZerogTokens} from "./20261119-create-zerog-tokens.s.sol";
import {ChainedArtifactPath} from "./ChainedArtifactPath.sol";

/// @notice `script/20261119-create-zerog-tokens.s.sol`, writing its artifact where the chain says.
contract ChainedCreateZerogTokens is CreateZerogTokens, ChainedArtifactPath {
    /// @inheritdoc CreateZerogTokens
    function artifactPath() internal view override returns (string memory) {
        return sChainArtifactPath;
    }
}
