// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibTimelockRoleRevoke} from "../../../src/lib/LibTimelockRoleRevoke.sol";

/// @notice External-call harness so `vm.expectRevert` sees the library's
/// reverts at a lower call depth.
contract LibTimelockRoleRevokeHarness {
    function callAssertNotScheduled(
        address timelock,
        address target,
        address account,
        bytes32[] memory roles,
        bytes32 salt
    ) external view {
        LibTimelockRoleRevoke.assertNotScheduled(timelock, target, account, roles, salt);
    }

    function callBatch(address target, address account, bytes32[] memory roles) external pure {
        LibTimelockRoleRevoke.batch(target, account, roles);
    }

    function callOperationId(address timelock, address target, address account, bytes32[] memory roles, bytes32 salt)
        external
        pure
        returns (bytes32)
    {
        return LibTimelockRoleRevoke.operationId(timelock, target, account, roles, salt);
    }

    function callScheduleCalldata(address target, address account, bytes32[] memory roles, bytes32 salt)
        external
        pure
        returns (bytes memory)
    {
        return LibTimelockRoleRevoke.scheduleCalldata(target, account, roles, salt);
    }

    function callAssertNotPending(
        address timelock,
        address target,
        address account,
        bytes32[] memory roles,
        bytes32 salt
    ) external view {
        LibTimelockRoleRevoke.assertNotPending(timelock, target, account, roles, salt);
    }

    function callAssertRevoked(address target, address account, bytes32[] memory roles) external view {
        LibTimelockRoleRevoke.assertRevoked(target, account, roles);
    }
}
