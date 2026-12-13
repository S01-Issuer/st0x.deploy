// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {BindBeaconInitialOwner} from "./20261022-bind-beacon-initial-owner.s.sol";
import {ChainedArtifactPath} from "./ChainedArtifactPath.sol";

/// @notice `script/20261022-bind-beacon-initial-owner.s.sol`, writing its artifact where the chain says.
contract ChainedBindBeaconInitialOwner is BindBeaconInitialOwner, ChainedArtifactPath {
    /// @inheritdoc BindBeaconInitialOwner
    function artifactPath() internal view override returns (string memory) {
        return sChainArtifactPath;
    }
}
