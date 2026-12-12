// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {SafeTx} from "rain-deploy-0.1.57/src/lib/LibSafeTx.sol";

import {QsepSetFleetAuthoriser} from "../../script/20261111-qsep-set-fleet-authoriser.s.sol";

/// @title QsepSetFleetAuthoriserHarness
/// @notice The script, writing its artifact under a per-test stem so parallel
/// tests never read each other's file.
contract QsepSetFleetAuthoriserHarness is QsepSetFleetAuthoriser {
    string internal sStem;

    constructor(string memory stem) {
        sStem = stem;
    }

    function artifactPath() internal view override returns (string memory) {
        return string.concat("out/20261111-qsep-set-fleet-authoriser-", sStem, "-", vm.toString(block.chainid), ".json");
    }

    function path() external view returns (string memory) {
        return artifactPath();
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

    function callSwapPending() external view returns (bool) {
        return swapPending();
    }

    /// @dev The record-only post-state, as `run()` checks it when no swap is pending.
    function callAssertPostState() external view {
        assertPostState(false);
    }

    /// @dev The post-state as `run()` checks it after a bundle carrying the swap.
    function callAssertPostStateAfterTheSwap() external view {
        assertPostState(true);
    }
}
