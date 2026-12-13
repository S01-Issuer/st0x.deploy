// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeBundleScript} from "rain-deploy-0.1.58/src/abstract/SafeBundleScript.sol";

import {LibStoxSafeQueue} from "../lib/LibStoxSafeQueue.sol";

/// @title StoxSafeBundleScript
/// @notice `SafeBundleScript` that authors its bundle on top of the Safe transactions queued ahead of it.
abstract contract StoxSafeBundleScript is SafeBundleScript {
    /// @return The Safe the bundle is for.
    function queueSafe() external view returns (address) {
        return address(safe());
    }

    /// @notice Executes on the fork, through the Safe, every transaction in the queue file at `SAFE_QUEUE`, if it
    /// exists, in nonce order from the Safe's live nonce, each checked against its `safeTxHash`. The script's
    /// entrypoint then runs on top of the queue.
    function setUp() public virtual {
        LibStoxSafeQueue.applyQueue(vm, safe());
    }
}
