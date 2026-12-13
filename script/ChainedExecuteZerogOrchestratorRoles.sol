// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {ExecuteZerogOrchestratorRoles} from "./20261123-execute-zerog-orchestrator-roles.s.sol";
import {ChainedArtifactPath} from "./ChainedArtifactPath.sol";

/// @notice `script/20261123-execute-zerog-orchestrator-roles.s.sol`, writing its artifact where the chain says.
contract ChainedExecuteZerogOrchestratorRoles is ExecuteZerogOrchestratorRoles, ChainedArtifactPath {
    /// @inheritdoc ExecuteZerogOrchestratorRoles
    function artifactPath() internal view override returns (string memory) {
        return sChainArtifactPath;
    }
}
