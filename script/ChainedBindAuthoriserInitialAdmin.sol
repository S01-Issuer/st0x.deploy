// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {BindAuthoriserInitialAdmin} from "./20261130-bind-authoriser-initial-admin.s.sol";
import {ChainedArtifactPath} from "./ChainedArtifactPath.sol";

/// @notice `script/20261130-bind-authoriser-initial-admin.s.sol`, writing its artifact where the chain says.
contract ChainedBindAuthoriserInitialAdmin is BindAuthoriserInitialAdmin, ChainedArtifactPath {
    /// @inheritdoc BindAuthoriserInitialAdmin
    function artifactPath() internal view override returns (string memory) {
        return sChainArtifactPath;
    }
}
