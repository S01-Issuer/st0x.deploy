// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {SafeTx} from "rain-deploy-0.1.61/src/lib/LibSafeTx.sol";

import {ScheduleZerogOrchestratorRoles} from "../../script/20261123-schedule-zerog-orchestrator-roles.s.sol";
import {StoxSafeBundleScript} from "../../src/abstract/StoxSafeBundleScript.sol";

/// @dev Exposes the script's hooks; tags the artifact path because `run()` rewrites it and tests run in parallel.
contract ScheduleZerogOrchestratorRolesHarness is ScheduleZerogOrchestratorRoles {
    string internal sArtifactTag;
    string internal sQueueFile;

    constructor(string memory artifactTag) {
        sArtifactTag = artifactTag;
    }

    /// @notice Sets the queue file `setUp` replays, in place of the process-wide `SAFE_QUEUE`.
    function setQueueFile(string memory path) external {
        sQueueFile = path;
    }

    /// @inheritdoc StoxSafeBundleScript
    function queueFile() internal view override returns (string memory) {
        return sQueueFile;
    }

    /// @inheritdoc ScheduleZerogOrchestratorRoles
    function artifactPath() internal view override returns (string memory) {
        return vm.replace(super.artifactPath(), ".json", string.concat("-", sArtifactTag, ".json"));
    }

    /// @inheritdoc ScheduleZerogOrchestratorRoles
    function rescheduleArtifactPath() internal view override returns (string memory) {
        return vm.replace(super.rescheduleArtifactPath(), ".json", string.concat("-", sArtifactTag, ".json"));
    }

    function callReschedulePreflight() external view {
        reschedulePreflight();
    }

    function callRescheduleArtifactPath() external view returns (string memory) {
        return rescheduleArtifactPath();
    }

    function callScheduleTx() external view returns (SafeTx memory) {
        return scheduleTx();
    }

    function callPreflight() external view {
        preflight();
    }

    function callAuthorBundle() external view returns (SafeTx[] memory) {
        return authorBundle();
    }

    function callAssertPostState() external view {
        assertPostState();
    }

    function callArtifactPath() external view returns (string memory) {
        return artifactPath();
    }
}
