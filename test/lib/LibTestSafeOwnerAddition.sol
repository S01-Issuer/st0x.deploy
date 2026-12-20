// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {LibSafeFork} from "rain-deploy-0.1.62/src/lib/LibSafeFork.sol";

import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";

/// @title LibTestSafeOwnerAddition
/// @notice The token-owner Safe's 2026-12-10 and 2026-12-16 owner additions on a fork at a block before them.
library LibTestSafeOwnerAddition {
    /// @notice As the active chain's Safe, `addOwnerWithThreshold` for each pinned added owner, in the order they were
    /// added, at the Safe's own threshold, when the Safe does not hold it yet. A self-call pranked as the Safe, as the
    /// owners' transaction makes it, without a Safe transaction: the nonce and every approved hash stay as the fork has
    /// them. The newest owner goes first in `getOwners()`, the pinned order.
    function addPinnedOwner(Vm vm) internal {
        addOwner(vm, LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_OWNER_7);
        addOwner(vm, LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_OWNER_8);
    }

    function addOwner(Vm vm, address owner) private {
        Safe safe = Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
        if (safe.isOwner(owner)) return;
        uint256 threshold = safe.getThreshold();
        LibSafeFork.simulateCall(
            vm, safe, address(safe), abi.encodeCall(OwnerManager.addOwnerWithThreshold, (owner, threshold))
        );
    }

    /// @notice The added owners, newest first, then the creation order: `getOwners()` after the additions on a Safe
    /// created from the pinned initializer, as Ethereum's Safe lists them.
    function creationOwnersAfterTheAddition() internal pure returns (address[] memory owners) {
        address[] memory creation = LibSafeInvariants.tokenOwnerSafeCreationOwners();
        owners = new address[](creation.length + 2);
        owners[0] = LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_OWNER_8;
        owners[1] = LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_OWNER_7;
        for (uint256 i = 0; i < creation.length; i++) {
            owners[i + 2] = creation[i];
        }
    }
}
