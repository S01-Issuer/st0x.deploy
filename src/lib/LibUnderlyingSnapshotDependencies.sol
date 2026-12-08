// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {DeployDependency} from "rain-deploy-0.1.53/src/lib/LibRainDeploy.sol";
import {LibDataContractDependency} from "./LibDataContractDependency.sol";
import {LibUnderlyingSnapshotCode} from "../generated/LibUnderlyingSnapshotCode.sol";

library LibUnderlyingSnapshotDependencies {
    /// The underlying snapshot root, then each shard it lists.
    function dependencies() internal pure returns (DeployDependency[] memory) {
        bytes[] memory shards = LibUnderlyingSnapshotCode.shardCreationCodes();
        DeployDependency[] memory deps = new DeployDependency[](shards.length + 1);
        deps[0] = LibDataContractDependency.dependency(LibUnderlyingSnapshotCode.ROOT_CREATION_CODE);
        for (uint256 i = 0; i < shards.length; i++) {
            deps[i + 1] = LibDataContractDependency.dependency(shards[i]);
        }
        return deps;
    }
}
