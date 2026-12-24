// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {ExecuteRevokeEuMinterConfiscation} from "../../script/20261224-execute-revoke-eu-minter-confiscation.s.sol";

contract ExecuteRevokeEuMinterConfiscationHarness is ExecuteRevokeEuMinterConfiscation {
    string private sTag;

    constructor(string memory tag) {
        sTag = tag;
    }

    function artifactPath() internal view override returns (string memory) {
        return vm.replace(super.artifactPath(), ".json", string.concat("-", sTag, ".json"));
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
}
