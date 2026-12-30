// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibSafeInvariantsRemovalForkTest} from "../../abstract/LibSafeInvariantsRemovalForkTest.sol";

/// @title LibSafeInvariantsBscRemovalTest
/// @notice BSC, removal tx 0xc5412a64812d43c1eaf44655172c9fd723aeb0ae6fcb45a726da142961215522.
contract LibSafeInvariantsBscRemovalTest is LibSafeInvariantsRemovalForkTest {
    function network() internal pure override returns (string memory) {
        return LibStoxDeployNetworks.BSC;
    }

    function chainId() internal pure override returns (uint256) {
        return LibSafeInvariants.BSC_CHAIN_ID;
    }

    function removalBlock() internal pure override returns (uint256) {
        return 141124977;
    }
}
