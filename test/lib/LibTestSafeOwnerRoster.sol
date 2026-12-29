// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {LibSafeFork} from "rain-deploy-0.1.62/src/lib/LibSafeFork.sol";

import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";

/// @title LibTestSafeOwnerRoster
/// @notice The token-owner Safe's owner changes since a fork block, derived from `LibSafeInvariants.expectedOwners()`
/// and applied on the fork.
library LibTestSafeOwnerRoster {
    /// @dev The Safe owner linked list's head sentinel, the `prevOwner` of the first owner.
    address private constant SENTINEL_OWNERS = address(0x1);

    /// @notice As the active chain's Safe, add each pinned owner it does not hold, then remove each owner that is not
    /// pinned, all at the Safe's own threshold. Self-calls pranked as the Safe, as the owners' transactions make them,
    /// without a Safe transaction: the nonce and every approved hash stay as the fork has them. A Safe puts an added
    /// owner first in `getOwners()`, so the additions go from the last pinned owner to the first, and a removal keeps
    /// the others' order.
    function applyPinnedRoster(Vm vm) internal {
        Safe safe = Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
        address[] memory pinned = LibSafeInvariants.expectedOwners();
        for (uint256 i = pinned.length; i > 0; i--) {
            if (safe.isOwner(pinned[i - 1])) continue;
            LibSafeFork.simulateCall(
                vm,
                safe,
                address(safe),
                abi.encodeCall(OwnerManager.addOwnerWithThreshold, (pinned[i - 1], safe.getThreshold()))
            );
        }
        address[] memory owners = safe.getOwners();
        address prevOwner = SENTINEL_OWNERS;
        for (uint256 i = 0; i < owners.length; i++) {
            if (isPinned(owners[i])) {
                prevOwner = owners[i];
                continue;
            }
            LibSafeFork.simulateCall(
                vm,
                safe,
                address(safe),
                abi.encodeCall(OwnerManager.removeOwner, (prevOwner, owners[i], safe.getThreshold()))
            );
        }
    }

    /// @notice The pinned owners as `applyPinnedRoster` leaves a Safe created from the pinned initializer, as
    /// Ethereum's Safe lists them: the pinned owners outside the creation set in pinned order, then the pinned creation
    /// owners in creation order.
    function pinnedOwnersInCreationOrder() internal pure returns (address[] memory owners) {
        address[] memory pinned = LibSafeInvariants.expectedOwners();
        address[] memory creation = LibSafeInvariants.tokenOwnerSafeCreationOwners();
        owners = new address[](pinned.length);
        uint256 next = 0;
        for (uint256 i = 0; i < pinned.length; i++) {
            if (!contains(creation, pinned[i])) owners[next++] = pinned[i];
        }
        for (uint256 i = 0; i < creation.length; i++) {
            if (contains(pinned, creation[i])) owners[next++] = creation[i];
        }
        require(next == owners.length, "pinned owners in creation order");
    }

    /// @notice The eight owners before the removal, in the order a Safe created from the pinned initializer lists
    /// them: the added owners newest first, then the creation owners in creation order.
    function eightOwnersBeforeTheRemoval() internal pure returns (address[] memory owners) {
        address[] memory creation = LibSafeInvariants.tokenOwnerSafeCreationOwners();
        owners = new address[](creation.length + 2);
        owners[0] = LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_OWNER_8;
        owners[1] = LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_OWNER_7;
        for (uint256 i = 0; i < creation.length; i++) {
            owners[i + 2] = creation[i];
        }
    }

    function isPinned(address owner) private pure returns (bool) {
        return contains(LibSafeInvariants.expectedOwners(), owner);
    }

    function contains(address[] memory owners, address owner) private pure returns (bool) {
        for (uint256 i = 0; i < owners.length; i++) {
            if (owners[i] == owner) return true;
        }
        return false;
    }
}
