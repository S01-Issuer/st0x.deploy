// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibRainDeploy} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {LibSafe} from "rain-deploy-0.1.62/src/lib/LibSafe.sol";

import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibSafeInvariantsRemovalForkTest} from "../../abstract/LibSafeInvariantsRemovalForkTest.sol";

/// @title LibSafeInvariantsBaseRemovalTest
/// @notice Base, removal tx 0xbcdffa3c7e9b0707303900711056829fe72f289dd178d0e937c1de9ade45699d.
contract LibSafeInvariantsBaseRemovalTest is LibSafeInvariantsRemovalForkTest {
    function network() internal pure override returns (string memory) {
        return LibRainDeploy.BASE;
    }

    function chainId() internal pure override returns (uint256) {
        return LibSafeInvariants.BASE_CHAIN_ID;
    }

    function removalBlock() internal pure override returns (uint256) {
        return 74417994;
    }

    /// @notice `LibInvariants.assertAll` checks Base's owners in order, so Base's Safe also lists them in exactly the
    /// pinned order after the removal.
    function testSafeMeetsThePolicyAfterTheOwnerRemoval() external override {
        vm.createSelectFork(network(), removalBlock());
        LibSafeInvariants.assertTokenOwnerSafePolicy(chainSafe());
        LibSafe.assertOwnersInOrder(chainSafe(), LibSafeInvariants.expectedOwners());
    }
}
