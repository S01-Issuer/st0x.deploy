// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {CheckZerogEthereumDeployerParity} from "../../script/CheckZerogEthereumDeployerParity.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";

/// @dev Selects forks the test built instead of the head forks; must be persistent across them.
contract CheckZerogEthereumDeployerParityHarness is CheckZerogEthereumDeployerParity {
    uint256 internal immutable iZerogFork;
    uint256 internal immutable iEthereumFork;

    constructor(uint256 zerogFork, uint256 ethereumFork) {
        iZerogFork = zerogFork;
        iEthereumFork = ethereumFork;
    }

    /// @inheritdoc CheckZerogEthereumDeployerParity
    function selectNetwork(string memory network) internal override {
        vm.selectFork(
            keccak256(bytes(network)) == keccak256(bytes(LibStoxDeployNetworks.ZEROG)) ? iZerogFork : iEthereumFork
        );
    }
}
