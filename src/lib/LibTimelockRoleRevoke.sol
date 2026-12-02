// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";

import {LibTimelockInvariants} from "./LibTimelockInvariants.sol";

/// @notice `account` still holds `role` after the revoke executed.
/// @param account The account.
/// @param role The role.
error AccountStillHoldsRole(address account, bytes32 role);

/// @notice The revoke batch is already registered on the timelock.
/// @param id The operation id.
error RevokeAlreadyScheduled(bytes32 id);

/// @notice An empty role set, whose batch would make no call.
error NoRolesToRevoke();

/// @notice The revoke batch is pending or ready on the timelock.
/// @param id The operation id.
error RevokePending(bytes32 id);

/// @title LibTimelockRoleRevoke
/// @notice The timelock batch revoking `roles` from `account` on an
/// AccessControl `target`.
library LibTimelockRoleRevoke {
    /// @notice Reverts `NoRolesToRevoke` on an empty `roles`.
    /// @param target The AccessControl contract.
    /// @param account The account losing the roles.
    /// @param roles The roles revoked, in batch order.
    /// @return targets `target`, once per role.
    /// @return values Zero, once per role.
    /// @return payloads One `revokeRole` call per role.
    function batch(address target, address account, bytes32[] memory roles)
        internal
        pure
        returns (address[] memory targets, uint256[] memory values, bytes[] memory payloads)
    {
        if (roles.length == 0) revert NoRolesToRevoke();
        targets = new address[](roles.length);
        values = new uint256[](roles.length);
        payloads = new bytes[](roles.length);
        for (uint256 i = 0; i < roles.length; i++) {
            targets[i] = target;
            payloads[i] = abi.encodeCall(IAccessControl.revokeRole, (roles[i], account));
        }
    }

    /// @param timelock The timelock.
    /// @param target The AccessControl contract.
    /// @param account The account losing the roles.
    /// @param roles The roles revoked, in batch order.
    /// @param salt The batch salt.
    /// @return The batch's operation id.
    function operationId(address timelock, address target, address account, bytes32[] memory roles, bytes32 salt)
        internal
        pure
        returns (bytes32)
    {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = batch(target, account, roles);
        return TimelockController(payable(timelock)).hashOperationBatch(targets, values, payloads, bytes32(0), salt);
    }

    /// @param target The AccessControl contract.
    /// @param account The account losing the roles.
    /// @param roles The roles revoked, in batch order.
    /// @param salt The batch salt.
    /// @return The `scheduleBatch` calldata.
    function scheduleCalldata(address target, address account, bytes32[] memory roles, bytes32 salt)
        internal
        pure
        returns (bytes memory)
    {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = batch(target, account, roles);
        return abi.encodeCall(
            TimelockController.scheduleBatch,
            (targets, values, payloads, bytes32(0), salt, LibTimelockInvariants.TIMELOCK_MIN_DELAY)
        );
    }

    /// @notice Reverts if the batch is already registered on the timelock.
    /// @param timelock The timelock.
    /// @param target The AccessControl contract.
    /// @param account The account losing the roles.
    /// @param roles The roles revoked, in batch order.
    /// @param salt The batch salt.
    function assertNotScheduled(address timelock, address target, address account, bytes32[] memory roles, bytes32 salt)
        internal
        view
    {
        bytes32 id = operationId(timelock, target, account, roles, salt);
        if (TimelockController(payable(timelock)).isOperation(id)) revert RevokeAlreadyScheduled(id);
    }

    /// @notice Reverts if the batch is pending or ready on the timelock. An
    /// unregistered or done batch passes.
    /// @param timelock The timelock.
    /// @param target The AccessControl contract.
    /// @param account The account losing the roles.
    /// @param roles The roles revoked, in batch order.
    /// @param salt The batch salt.
    function assertNotPending(address timelock, address target, address account, bytes32[] memory roles, bytes32 salt)
        internal
        view
    {
        bytes32 id = operationId(timelock, target, account, roles, salt);
        if (TimelockController(payable(timelock)).isOperationPending(id)) revert RevokePending(id);
    }

    /// @notice Reverts unless `account` holds none of `roles` on `target`, and
    /// `NoRolesToRevoke` on an empty `roles`.
    /// @param target The AccessControl contract.
    /// @param account The account.
    /// @param roles The roles.
    function assertRevoked(address target, address account, bytes32[] memory roles) internal view {
        if (roles.length == 0) revert NoRolesToRevoke();
        for (uint256 i = 0; i < roles.length; i++) {
            if (IAccessControl(target).hasRole(roles[i], account)) revert AccountStillHoldsRole(account, roles[i]);
        }
    }
}
