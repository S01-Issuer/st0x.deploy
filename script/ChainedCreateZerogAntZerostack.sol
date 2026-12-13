// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {CreateZerogAntZerostack} from "./20261208-create-zerog-ant-zerostack.s.sol";
import {ChainedArtifactPath} from "./ChainedArtifactPath.sol";

/// @notice `script/20261208-create-zerog-ant-zerostack.s.sol`, writing its artifact where the chain says.
contract ChainedCreateZerogAntZerostack is CreateZerogAntZerostack, ChainedArtifactPath {
    /// @inheritdoc CreateZerogAntZerostack
    function artifactPath() internal view override returns (string memory) {
        return sChainArtifactPath;
    }
}
