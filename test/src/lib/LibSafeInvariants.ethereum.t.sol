// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {LibSafe} from "rain-deploy-0.1.58/src/lib/LibSafe.sol";

import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";

/// @title LibSafeInvariantsEthereumTest
/// @notice The live Ethereum Safe against the pinned policy, either side of
/// its latest owner addition.
contract LibSafeInvariantsEthereumTest is Test {
    /// @notice The block of the latest owner addition on Ethereum, tx
    /// 0x9aeb3674d487bb139bbf63147c84dbf9221bc65b8b327190d6757f3486230c27.
    uint256 internal constant ETHEREUM_OWNER_ADDITION_BLOCK = 26640647;

    /// @dev External so a test can expect the policy assertion to revert.
    function assertPolicy(Safe safe) external view {
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe);
    }

    function ethereumSafe() internal pure returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(LibSafeInvariants.ETHEREUM_CHAIN_ID)));
    }

    /// @notice After the addition the Ethereum Safe meets the policy: the
    /// eight pinned owners at threshold 3.
    function testEthereumSafeMeetsThePolicyAfterTheOwnerAddition() external {
        vm.createSelectFork(LibStoxDeployNetworks.ETHEREUM, ETHEREUM_OWNER_ADDITION_BLOCK);
        Safe safe = ethereumSafe();
        assertEq(safe.getOwners()[0], LibSafeInvariants.expectedOwners()[0], "added owner first");
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe);
    }

    /// @notice One block before, with seven owners only, the policy refuses
    /// the Ethereum Safe on its owner count.
    function testEthereumSafeIsRefusedBeforeTheOwnerAddition() external {
        vm.createSelectFork(LibStoxDeployNetworks.ETHEREUM, ETHEREUM_OWNER_ADDITION_BLOCK - 1);
        Safe safe = ethereumSafe();
        vm.expectRevert(
            abi.encodeWithSelector(LibSafe.SafeOwnerCountMismatch.selector, address(safe), uint256(8), uint256(7))
        );
        this.assertPolicy(safe);
    }
}
