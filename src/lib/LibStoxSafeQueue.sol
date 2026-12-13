// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibSafeFork} from "rain-deploy-0.1.58/src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.58/src/lib/LibSafeTx.sol";

/// @notice The queue file's arrays differ in length.
error SafeQueueMalformed();

/// @notice A queued transaction is not at the Safe's next nonce.
/// @param expected The Safe's nonce.
/// @param actual The queued transaction's nonce.
error SafeQueueNonceMismatch(uint256 expected, uint256 actual);

/// @notice A queued transaction's `safeTxHash` is not the hash of its fields at its nonce.
/// @param nonce The nonce.
/// @param expected The `safeTxHash` the queue holds.
/// @param actual The hash of the queued fields.
error SafeQueueHashMismatch(uint256 nonce, bytes32 expected, bytes32 actual);

/// @notice One transaction of the Safe queue file.
struct QueuedSafeTx {
    SafeTx txn;
    uint256 nonce;
    bytes32 safeTxHash;
}

/// @title LibStoxSafeQueue
/// @notice The Safe transactions queued ahead of a bundle, read from the queue file the `run-script` dispatcher
/// writes and executed on the fork before the bundle is authored.
library LibStoxSafeQueue {
    /// @notice The queue file the dispatcher names in `SAFE_QUEUE`, or empty.
    /// @param vm The Vm, for the environment.
    /// @return The path.
    function path(Vm vm) internal view returns (string memory) {
        return vm.envOr("SAFE_QUEUE", string(""));
    }

    /// @notice The transactions in the queue file at `queuePath`, in file order; none when the path is empty or no
    /// file is there.
    /// @param vm The Vm, for the file.
    /// @param queuePath The queue file.
    /// @return queue The transactions.
    function read(Vm vm, string memory queuePath) internal view returns (QueuedSafeTx[] memory queue) {
        if (bytes(queuePath).length == 0 || !vm.exists(queuePath)) return queue;
        string memory json = vm.readFile(queuePath);
        address[] memory to = vm.parseJsonAddressArray(json, ".to");
        uint256[] memory value = vm.parseJsonUintArray(json, ".value");
        bytes[] memory data = vm.parseJsonBytesArray(json, ".data");
        uint256[] memory operation = vm.parseJsonUintArray(json, ".operation");
        uint256[] memory nonce = vm.parseJsonUintArray(json, ".nonce");
        bytes32[] memory safeTxHash = vm.parseJsonBytes32Array(json, ".safeTxHash");
        if (
            value.length != to.length || data.length != to.length || operation.length != to.length
                || nonce.length != to.length || safeTxHash.length != to.length
        ) revert SafeQueueMalformed();
        queue = new QueuedSafeTx[](to.length);
        for (uint256 i = 0; i < to.length; i++) {
            queue[i] = QueuedSafeTx({
                txn: SafeTx({
                    to: to[i], value: value[i], data: data[i], operation: Enum.Operation(uint8(operation[i]))
                }),
                nonce: nonce[i],
                safeTxHash: safeTxHash[i]
            });
        }
    }

    /// @notice Requires `queue` to run without gaps from the Safe's live nonce, and each transaction's fields to hash to
    /// its `safeTxHash`.
    /// @param queued The Safe the queue is for.
    /// @param queue The transactions.
    function check(Safe queued, QueuedSafeTx[] memory queue) internal view {
        uint256 liveNonce = queued.nonce();
        for (uint256 i = 0; i < queue.length; i++) {
            uint256 expectedNonce = liveNonce + i;
            if (queue[i].nonce != expectedNonce) revert SafeQueueNonceMismatch(expectedNonce, queue[i].nonce);
            bytes32 actual = LibSafeTx.safeTxHash(queued, queue[i].txn, queue[i].nonce);
            if (actual != queue[i].safeTxHash) {
                revert SafeQueueHashMismatch(queue[i].nonce, queue[i].safeTxHash, actual);
            }
        }
    }

    /// @notice Executes `queue` on the fork through `queued`, in order from the Safe's live nonce, after `check`.
    /// @param vm The Vm, for `prank`.
    /// @param queued The Safe the queue is for.
    /// @param queue The transactions.
    function execute(Vm vm, Safe queued, QueuedSafeTx[] memory queue) internal {
        check(queued, queue);
        for (uint256 i = 0; i < queue.length; i++) {
            LibSafeFork.execute(vm, queued, queue[i].txn);
        }
    }

    /// @notice Executes on the fork, through `queued`, every transaction in the queue file at `SAFE_QUEUE`, if it
    /// exists, in nonce order from the Safe's live nonce, each checked against its `safeTxHash`.
    /// @param vm The Vm, for the queue file and `prank`.
    /// @param queued The Safe the queue is for.
    function applyQueue(Vm vm, Safe queued) internal {
        execute(vm, queued, read(vm, path(vm)));
    }
}
