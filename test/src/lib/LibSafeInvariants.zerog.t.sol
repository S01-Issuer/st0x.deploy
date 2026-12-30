// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {LibSafe} from "rain-deploy-0.1.62/src/lib/LibSafe.sol";
import {LibSafeFork} from "rain-deploy-0.1.62/src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";

import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibTestSafeOwnerRoster} from "../../lib/LibTestSafeOwnerRoster.sol";

/// @title LibSafeInvariantsZerogTest
/// @notice The live 0G Safe at its pin, read at its creation block, with
/// the seventh owner's addition queued and either side of the retired owners'
/// removal.
contract LibSafeInvariantsZerogTest is Test {
    /// @notice The block of the 0G Safe's creation, tx
    /// 0x985b5995fb274742918b064dfc18795aa95a692cca6998368752d502c6ac1a1e.
    uint256 internal constant ZEROG_SAFE_CREATION_BLOCK = 50760244;

    /// @notice A 0G block with the owner addition queued at the Safe's nonce
    /// and not executed.
    uint256 internal constant ZEROG_OWNER_ADDITION_QUEUED_BLOCK = 52853000;

    /// @notice The Safe's nonce at `ZEROG_OWNER_ADDITION_QUEUED_BLOCK`, the
    /// owner addition's nonce in the queue.
    uint256 internal constant ZEROG_OWNER_ADDITION_NONCE = 7;

    /// @notice The `safeTxHash` the Safe Transaction Service holds for the
    /// queued owner addition.
    bytes32 internal constant ZEROG_OWNER_ADDITION_SAFE_TX_HASH =
        0x2b0d8e7ed0d9ac0c7a38b9502bd6e6f0ac63268cb04dcf16fea473c02ccbe5d7;

    /// @notice The block of the three retired owners' removal on 0G, tx
    /// 0x46f5af138ecc821505f50be02155af197f4eb0c89996acf660267b6fbed6017d.
    uint256 internal constant ZEROG_OWNER_REMOVAL_BLOCK = 54196797;

    /// @dev External so a test can expect the policy assertion to revert.
    function assertPolicy(Safe safe) external view {
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe);
    }

    /// @notice The 0G pin holds the creation the pin derives: a locked-down
    /// v1.4.1 Safe on the L2 singleton with the compatibility fallback
    /// handler, Ethereum's six owners in its creation order, no transaction
    /// yet, and the creation threshold of 1. The policy wants five owners
    /// at 3, so every 0G pre-flight refuses this Safe, first on its owners.
    function testZerogSafeIsTheDerivedCreation() external {
        vm.createSelectFork(LibStoxDeployNetworks.ZEROG, ZEROG_SAFE_CREATION_BLOCK);
        Safe safe = Safe(payable(LibSafeInvariants.safeForChainId(LibSafeInvariants.ZEROG_CHAIN_ID)));

        LibSafe.assertLockedDown(safe);
        assertEq(LibSafe.readStorageAddress(safe, bytes32(0)), LibSafe.SAFE_V1_4_1_L2_SINGLETON, "L2 singleton");
        LibSafe.assertOwnersInOrder(safe, LibSafeInvariants.tokenOwnerSafeCreationOwners());
        LibSafe.assertThreshold(safe, LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_CREATION_THRESHOLD);
        assertEq(safe.nonce(), 0, "no transaction yet");

        vm.expectRevert(
            abi.encodeWithSelector(LibSafe.SafeOwnerCountMismatch.selector, address(safe), uint256(5), uint256(6))
        );
        this.assertPolicy(safe);
    }

    /// @notice The live 0G Safe is refused before the queued owner addition
    /// and passes the policy once it is replayed, as `run-script` replays the
    /// queue, and the rest of the pinned roster is applied: the queued
    /// transaction is the seventh pinned owner added at threshold 3.
    function testZerogSafeMeetsThePolicyOnceTheQueuedOwnerAdditionRuns() external {
        vm.createSelectFork(LibStoxDeployNetworks.ZEROG, ZEROG_OWNER_ADDITION_QUEUED_BLOCK);
        Safe safe = Safe(payable(LibSafeInvariants.safeForChainId(LibSafeInvariants.ZEROG_CHAIN_ID)));
        assertEq(safe.nonce(), ZEROG_OWNER_ADDITION_NONCE, "queued at the live nonce");

        vm.expectRevert(
            abi.encodeWithSelector(LibSafe.SafeOwnerCountMismatch.selector, address(safe), uint256(5), uint256(6))
        );
        this.assertPolicy(safe);

        SafeTx memory addition = SafeTx({
            to: address(safe),
            value: 0,
            data: abi.encodeCall(
                OwnerManager.addOwnerWithThreshold,
                (LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_OWNER_7, LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD)
            ),
            operation: Enum.Operation.Call
        });
        assertEq(
            LibSafeTx.safeTxHash(safe, addition, ZEROG_OWNER_ADDITION_NONCE),
            ZEROG_OWNER_ADDITION_SAFE_TX_HASH,
            "the queued transaction"
        );
        LibSafeFork.execute(vm, safe, addition);
        LibTestSafeOwnerRoster.applyPinnedRoster(vm);

        LibSafeInvariants.assertTokenOwnerSafePolicy(safe);
        LibSafe.assertOwnersInOrder(safe, LibTestSafeOwnerRoster.pinnedOwnersInCreationOrder());
    }

    /// @notice After the removal the live 0G Safe meets the policy: the five
    /// pinned owners at threshold 3.
    function testZerogSafeMeetsThePolicyAfterTheOwnerRemoval() external {
        vm.createSelectFork(LibStoxDeployNetworks.ZEROG, ZEROG_OWNER_REMOVAL_BLOCK);
        LibSafeInvariants.assertTokenOwnerSafePolicy(
            Safe(payable(LibSafeInvariants.safeForChainId(LibSafeInvariants.ZEROG_CHAIN_ID)))
        );
    }

    /// @notice One block before, with the eight owners, the policy refuses
    /// the 0G Safe on its owner count.
    function testZerogSafeIsRefusedBeforeTheOwnerRemoval() external {
        vm.createSelectFork(LibStoxDeployNetworks.ZEROG, ZEROG_OWNER_REMOVAL_BLOCK - 1);
        Safe safe = Safe(payable(LibSafeInvariants.safeForChainId(LibSafeInvariants.ZEROG_CHAIN_ID)));
        vm.expectRevert(
            abi.encodeWithSelector(LibSafe.SafeOwnerCountMismatch.selector, address(safe), uint256(5), uint256(8))
        );
        this.assertPolicy(safe);
    }
}
