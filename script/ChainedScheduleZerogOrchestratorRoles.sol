// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {ScheduleZerogOrchestratorRoles} from "./20261123-schedule-zerog-orchestrator-roles.s.sol";
import {ChainedArtifactPath} from "./ChainedArtifactPath.sol";

/// @notice `script/20261123-schedule-zerog-orchestrator-roles.s.sol`, writing its artifact where the chain says.
contract ChainedScheduleZerogOrchestratorRoles is ScheduleZerogOrchestratorRoles, ChainedArtifactPath {
    /// @inheritdoc ScheduleZerogOrchestratorRoles
    function artifactPath() internal view override returns (string memory) {
        return sChainArtifactPath;
    }
}
