// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {BackfillMigrationRegistryV5} from "./20261030-backfill-migration-registry-v5.s.sol";
import {ChainedArtifactPath} from "./ChainedArtifactPath.sol";

/// @notice `script/20261030-backfill-migration-registry-v5.s.sol`, writing its artifact where the chain says.
contract ChainedBackfillMigrationRegistryV5 is BackfillMigrationRegistryV5, ChainedArtifactPath {
    /// @inheritdoc BackfillMigrationRegistryV5
    function artifactPath() internal view override returns (string memory) {
        return sChainArtifactPath;
    }
}
