// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {QsepSetFleetAuthoriser} from "./20261111-qsep-set-fleet-authoriser.s.sol";
import {ChainedArtifactPath} from "./ChainedArtifactPath.sol";

/// @notice `script/20261111-qsep-set-fleet-authoriser.s.sol`, writing its artifact where the chain says.
contract ChainedQsepSetFleetAuthoriser is QsepSetFleetAuthoriser, ChainedArtifactPath {
    /// @inheritdoc QsepSetFleetAuthoriser
    function artifactPath() internal view override returns (string memory) {
        return sChainArtifactPath;
    }
}
