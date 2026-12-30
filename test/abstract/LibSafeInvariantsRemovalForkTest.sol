// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {LibSafe} from "rain-deploy-0.1.62/src/lib/LibSafe.sol";

import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";

/// @title LibSafeInvariantsRemovalForkTest
/// @notice A live Safe against the pinned policy, either side of the block that removed the three retired owners.
abstract contract LibSafeInvariantsRemovalForkTest is Test {
    function network() internal pure virtual returns (string memory);

    function chainId() internal pure virtual returns (uint256);

    function removalBlock() internal pure virtual returns (uint256);

    /// @dev External so a test can expect the policy assertion to revert.
    function assertPolicy(Safe safe) external view {
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe);
    }

    function chainSafe() internal pure returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(chainId())));
    }

    /// @notice After the removal the Safe meets the policy: the five pinned owners at threshold 3.
    function testSafeMeetsThePolicyAfterTheOwnerRemoval() external virtual {
        vm.createSelectFork(network(), removalBlock());
        LibSafeInvariants.assertTokenOwnerSafePolicy(chainSafe());
    }

    /// @notice One block before, with the eight owners, the policy refuses the Safe on its owner count.
    function testSafeIsRefusedBeforeTheOwnerRemoval() external {
        vm.createSelectFork(network(), removalBlock() - 1);
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeOwnerCountMismatch.selector, address(chainSafe()), uint256(5), uint256(8)
            )
        );
        this.assertPolicy(chainSafe());
    }
}
