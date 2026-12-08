// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {SafeTx} from "rain-deploy-0.1.47/src/lib/LibSafeTx.sol";

import {CreateZerogAntZerostack, ZerogNewToken} from "../../script/20261208-create-zerog-ant-zerostack.s.sol";
import {TokenInstance} from "../../src/lib/LibTokenInvariants.sol";

/// @dev Exposes the script's hooks; tags the artifact path because `run()` rewrites it and tests run in parallel.
contract CreateZerogAntZerostackHarness is CreateZerogAntZerostack {
    string internal sArtifactTag;

    constructor(string memory artifactTag) {
        sArtifactTag = artifactTag;
    }

    /// @inheritdoc CreateZerogAntZerostack
    function artifactPath() internal view override returns (string memory) {
        return vm.replace(super.artifactPath(), ".json", string.concat("-", sArtifactTag, ".json"));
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

    function callNewTokens() external view returns (ZerogNewToken[] memory) {
        return newTokens();
    }

    function callToken(uint256 slot) external pure returns (TokenInstance memory) {
        return token(slot);
    }
}
