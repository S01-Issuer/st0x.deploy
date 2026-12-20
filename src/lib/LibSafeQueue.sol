// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibSafeFork} from "rain-deploy-0.1.62/src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";

/// @notice The queue file's arrays differ in length, or an operation is neither a CALL nor a DELEGATECALL.
error SafeQueueMalformed();

/// @notice A queued transaction is not at the Safe's next nonce.
/// @param expected The Safe's nonce.
/// @param actual The queued transaction's nonce.
error SafeQueueNonceMismatch(uint256 expected, uint256 actual);

/// @notice A queued transaction left the Safe at another nonce than the one past it, so the transactions after it
/// would execute at another nonce than the one their `safeTxHash` was checked at.
/// @param expected The nonce past the transaction.
/// @param actual The Safe's nonce after it.
error SafeQueueNonceMoved(uint256 expected, uint256 actual);

/// @notice A queued transaction's `safeTxHash` is not the hash of its fields at its nonce.
/// @param nonce The nonce.
/// @param expected The `safeTxHash` the queue holds.
/// @param actual The hash of the queued fields.
error SafeQueueHashMismatch(uint256 nonce, bytes32 expected, bytes32 actual);

/// @notice A Safe's queue, as parallel arrays in nonce order.
struct SafeQueue {
    SafeTx[] txs;
    uint256[] nonces;
    bytes32[] safeTxHashes;
}

/// @title LibSafeQueue
/// @notice Reads a Safe's queued transactions from a queue file (the format of `rainix-static safe-queue`: parallel
/// arrays `to`, `value`, `data`, `operation`, `nonce`, `safeTxHash`) and executes them on the fork through the Safe.
library LibSafeQueue {
    /// @notice The queue in the file at `path`.
    /// @param vm The Vm, to read and parse the file.
    /// @param path The queue file.
    /// @return queue The queue, in the file's order.
    function read(Vm vm, string memory path) internal view returns (SafeQueue memory queue) {
        string memory json = vm.readFile(path);
        address[] memory to = vm.parseJsonAddressArray(json, ".to");
        uint256[] memory value = vm.parseJsonUintArray(json, ".value");
        bytes[] memory data = vm.parseJsonBytesArray(json, ".data");
        uint256[] memory operation = vm.parseJsonUintArray(json, ".operation");
        queue.nonces = vm.parseJsonUintArray(json, ".nonce");
        queue.safeTxHashes = vm.parseJsonBytes32Array(json, ".safeTxHash");
        if (
            value.length != to.length || data.length != to.length || operation.length != to.length
                || queue.nonces.length != to.length || queue.safeTxHashes.length != to.length
        ) revert SafeQueueMalformed();
        queue.txs = new SafeTx[](to.length);
        for (uint256 i = 0; i < to.length; i++) {
            if (operation[i] > uint256(Enum.Operation.DelegateCall)) revert SafeQueueMalformed();
            queue.txs[i] = SafeTx({to: to[i], value: value[i], data: data[i], operation: Enum.Operation(operation[i])});
        }
    }

    /// @notice Executes through `safe` every queued transaction, in the queue's order from the Safe's nonce, each
    /// checked to be at the Safe's next nonce and against its `safeTxHash` before it executes, and to leave the Safe
    /// at the nonce past it.
    /// @param vm The Vm, to approve and execute on the fork.
    /// @param safe The Safe.
    /// @param queue The queue.
    function replay(Vm vm, Safe safe, SafeQueue memory queue) internal {
        replayLeading(vm, safe, queue, queue.txs.length);
    }

    /// @notice `replay` of the queued transactions before the first one at or above `belowNonce`.
    /// @param vm The Vm, to approve and execute on the fork.
    /// @param safe The Safe.
    /// @param queue The queue.
    /// @param belowNonce The first nonce not executed.
    function replay(Vm vm, Safe safe, SafeQueue memory queue, uint256 belowNonce) internal {
        uint256 count = 0;
        while (count < queue.txs.length && queue.nonces[count] < belowNonce) {
            count++;
        }
        replayLeading(vm, safe, queue, count);
    }

    /// @dev Executes the first `count` queued transactions.
    function replayLeading(Vm vm, Safe safe, SafeQueue memory queue, uint256 count) private {
        uint256 liveNonce = safe.nonce();
        for (uint256 i = 0; i < count; i++) {
            uint256 expectedNonce = liveNonce + i;
            if (queue.nonces[i] != expectedNonce) revert SafeQueueNonceMismatch(expectedNonce, queue.nonces[i]);
            bytes32 actual = LibSafeTx.safeTxHash(safe, queue.txs[i], queue.nonces[i]);
            if (actual != queue.safeTxHashes[i]) {
                revert SafeQueueHashMismatch(queue.nonces[i], queue.safeTxHashes[i], actual);
            }
            LibSafeFork.execute(vm, safe, queue.txs[i]);
            if (safe.nonce() != expectedNonce + 1) revert SafeQueueNonceMoved(expectedNonce + 1, safe.nonce());
        }
    }
}
