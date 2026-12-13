// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {HandSafeOwnedBaseVaultsToTimelock} from "./20261103-hand-safe-owned-base-vaults-to-timelock.s.sol";
import {ChainedArtifactPath} from "./ChainedArtifactPath.sol";

/// @notice `script/20261103-hand-safe-owned-base-vaults-to-timelock.s.sol`, writing its artifact where the chain says.
contract ChainedHandSafeOwnedBaseVaultsToTimelock is HandSafeOwnedBaseVaultsToTimelock, ChainedArtifactPath {
    /// @inheritdoc HandSafeOwnedBaseVaultsToTimelock
    function artifactPath() internal view override returns (string memory) {
        return sChainArtifactPath;
    }
}
