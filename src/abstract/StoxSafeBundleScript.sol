// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {SafeBundleScript} from "rain-deploy-0.1.61/src/abstract/SafeBundleScript.sol";

import {LibSafeQueue, SafeQueue} from "../lib/LibSafeQueue.sol";

/// @title StoxSafeBundleScript
/// @notice `SafeBundleScript` that authors its bundle on top of the Safe transactions queued ahead of it.
abstract contract StoxSafeBundleScript is SafeBundleScript {
    /// @return The Safe the bundle is for.
    function queueSafe() external view returns (address) {
        return address(safe());
    }

    /// @notice Executes on the fork, through the Safe, every transaction in the queue file at `SAFE_QUEUE`, if it
    /// exists, in nonce order from the Safe's live nonce, each checked against its `safeTxHash`
    /// (`LibSafeQueue.replay`). The script's entrypoint then runs on top of the queue.
    function setUp() public virtual {
        string memory path = vm.envOr("SAFE_QUEUE", string(""));
        if (bytes(path).length == 0 || !vm.exists(path)) return;
        SafeQueue memory queue = LibSafeQueue.read(vm, path);
        LibSafeQueue.replay(vm, safe(), queue);
    }
}
