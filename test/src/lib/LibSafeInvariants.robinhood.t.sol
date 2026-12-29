// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibSafeInvariantsRemovalForkTest} from "../../abstract/LibSafeInvariantsRemovalForkTest.sol";

/// @title LibSafeInvariantsRobinhoodRemovalTest
/// @notice Robinhood, removal tx 0xc45dede0075b2fda385d8fbf48c2d7b1ccd50e3f9e8ba0a02e78422a316ff313.
contract LibSafeInvariantsRobinhoodRemovalTest is LibSafeInvariantsRemovalForkTest {
    function network() internal pure override returns (string memory) {
        return LibStoxDeployNetworks.ROBINHOOD;
    }

    function chainId() internal pure override returns (uint256) {
        return LibSafeInvariants.ROBINHOOD_CHAIN_ID;
    }

    function removalBlock() internal pure override returns (uint256) {
        return 145281435;
    }
}
