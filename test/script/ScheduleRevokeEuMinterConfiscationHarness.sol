// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {ScheduleRevokeEuMinterConfiscation} from "../../script/20261224-schedule-revoke-eu-minter-confiscation.s.sol";

contract ScheduleRevokeEuMinterConfiscationHarness is ScheduleRevokeEuMinterConfiscation {
    string private sTag;

    constructor(string memory tag) {
        sTag = tag;
    }

    function artifactPath() internal view override returns (string memory) {
        return vm.replace(super.artifactPath(), ".json", string.concat("-", sTag, ".json"));
    }

    function rescheduleArtifactPath() internal view override returns (string memory) {
        return vm.replace(super.rescheduleArtifactPath(), ".json", string.concat("-", sTag, ".json"));
    }

    function callArtifactPath() external view returns (string memory) {
        return artifactPath();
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

    function callAssertReversible() external {
        assertReversible();
    }

    function callReschedulePreflight() external view {
        reschedulePreflight();
    }

    function callScheduleTx() external view returns (SafeTx memory) {
        return scheduleTx();
    }

    function callRescheduleArtifactPath() external view returns (string memory) {
        return rescheduleArtifactPath();
    }
}
