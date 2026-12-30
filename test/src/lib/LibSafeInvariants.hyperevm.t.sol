// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibSafeInvariantsRemovalForkTest} from "../../abstract/LibSafeInvariantsRemovalForkTest.sol";

/// @title LibSafeInvariantsHyperEvmRemovalTest
/// @notice HyperEVM, removal tx 0x6577fe17cbee6f5d171c9e64f884e9f44a226e9d5bad2a4a50c4e731ebdbb7ae.
contract LibSafeInvariantsHyperEvmRemovalTest is LibSafeInvariantsRemovalForkTest {
    function network() internal pure override returns (string memory) {
        return LibStoxDeployNetworks.HYPEREVM;
    }

    function chainId() internal pure override returns (uint256) {
        return LibSafeInvariants.HYPEREVM_CHAIN_ID;
    }

    function removalBlock() internal pure override returns (uint256) {
        return 54713781;
    }
}
