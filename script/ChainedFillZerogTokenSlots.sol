// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {FillZerogTokenSlots} from "./20261207-fill-zerog-token-slots.s.sol";
import {ChainedArtifactPath} from "./ChainedArtifactPath.sol";

/// @notice `script/20261207-fill-zerog-token-slots.s.sol`, writing its artifact where the chain says.
contract ChainedFillZerogTokenSlots is FillZerogTokenSlots, ChainedArtifactPath {
    /// @inheritdoc FillZerogTokenSlots
    function artifactPath() internal view override returns (string memory) {
        return sChainArtifactPath;
    }
}
