// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibSafeInvariantsRemovalForkTest} from "../../abstract/LibSafeInvariantsRemovalForkTest.sol";

/// @title LibSafeInvariantsEthereumRemovalTest
/// @notice Ethereum, removal tx 0x70cb55550b7c4f8b9c1a925812f712287aae1e1859c445c3982bb5b3be0342dd.
contract LibSafeInvariantsEthereumRemovalTest is LibSafeInvariantsRemovalForkTest {
    function network() internal pure override returns (string memory) {
        return LibStoxDeployNetworks.ETHEREUM;
    }

    function chainId() internal pure override returns (uint256) {
        return LibSafeInvariants.ETHEREUM_CHAIN_ID;
    }

    function removalBlock() internal pure override returns (uint256) {
        return 26696814;
    }
}
