// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {BindOrchestratorConfig} from "./20261113-bind-orchestrator-config.s.sol";
import {ChainedArtifactPath} from "./ChainedArtifactPath.sol";

/// @notice `script/20261113-bind-orchestrator-config.s.sol`, writing its artifact where the chain says.
contract ChainedBindOrchestratorConfig is BindOrchestratorConfig, ChainedArtifactPath {
    /// @inheritdoc BindOrchestratorConfig
    function artifactPath() internal view override returns (string memory) {
        return sChainArtifactPath;
    }
}
