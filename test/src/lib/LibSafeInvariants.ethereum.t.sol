// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {LibSafe} from "rain-deploy-0.1.57/src/lib/LibSafe.sol";

import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";

/// @title LibSafeInvariantsEthereumTest
/// @notice The live Ethereum Safe against the pinned policy, either side of
/// its owner addition.
contract LibSafeInvariantsEthereumTest is Test {
    /// @notice The block of the owner addition on Ethereum, tx
    /// 0xf14160ada8ba57f81f25a3b68b4d078dbd82ec82ad4ed730405db862e4fbbec7.
    uint256 internal constant ETHEREUM_OWNER_ADDITION_BLOCK = 26599889;

    /// @dev External so a test can expect the policy assertion to revert.
    function assertPolicy(Safe safe) external view {
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe);
    }

    function ethereumSafe() internal pure returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(LibSafeInvariants.ETHEREUM_CHAIN_ID)));
    }

    /// @notice After the addition the Ethereum Safe meets the policy: the
    /// seven pinned owners at threshold 3.
    function testEthereumSafeMeetsThePolicyAfterTheOwnerAddition() external {
        vm.createSelectFork(LibStoxDeployNetworks.ETHEREUM, ETHEREUM_OWNER_ADDITION_BLOCK);
        Safe safe = ethereumSafe();
        assertEq(safe.getOwners()[0], LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_OWNER_7, "added owner first");
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe);
    }

    /// @notice One block before, with the six owners only, the policy refuses
    /// the Ethereum Safe on its owner count.
    function testEthereumSafeIsRefusedBeforeTheOwnerAddition() external {
        vm.createSelectFork(LibStoxDeployNetworks.ETHEREUM, ETHEREUM_OWNER_ADDITION_BLOCK - 1);
        Safe safe = ethereumSafe();
        vm.expectRevert(
            abi.encodeWithSelector(LibSafe.SafeOwnerCountMismatch.selector, address(safe), uint256(7), uint256(6))
        );
        this.assertPolicy(safe);
    }
}
