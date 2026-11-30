// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibBeaconUpgrade, BeaconRepoint} from "../../../src/lib/LibBeaconUpgrade.sol";
import {TokenInstance} from "../../../src/lib/LibTokenInvariants.sol";

/// @notice External calls into `LibBeaconUpgrade`'s asserts so
/// `vm.expectRevert` sees their reverts one call deeper than the cheatcode.
contract LibBeaconUpgradeHarness {
    function callAssertPreflight(BeaconRepoint memory repoint, address timelock) external view {
        LibBeaconUpgrade.assertPreflight(repoint, timelock);
    }

    function callAssertExecuted(BeaconRepoint memory repoint, TokenInstance[] memory tokens, string[] memory expected)
        external
        view
    {
        LibBeaconUpgrade.assertExecuted(repoint, tokens, expected);
    }
}
