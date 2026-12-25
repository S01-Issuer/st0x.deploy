// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeBundleScript} from "rain-deploy-0.1.62/src/abstract/SafeBundleScript.sol";
import {SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {StoxSafeBundleScript} from "../src/abstract/StoxSafeBundleScript.sol";
import {IStoxScript, ScriptDeclaration} from "../src/interface/IStoxScript.sol";
import {LibAuthoriserInvariants} from "../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibTimelockInvariants} from "../src/lib/LibTimelockInvariants.sol";
import {LibStoxMigrations} from "../src/lib/LibStoxMigrations.sol";
import {LibTimelockRoleRevoke} from "../src/lib/LibTimelockRoleRevoke.sol";
import {
    REVOKE_EU_MINTER_CONFISCATION_SALT,
    revokeEuMinterConfiscationRoles,
    assertEuMinterRevocationSafety
} from "./20261224-schedule-revoke-eu-minter-confiscation.s.sol";

/// @notice An execution must prove permissionless execution rather than a privileged caller.
/// @param timelock The timelock.
/// @param executor The caller.
error EuConfiscationExecutorHoldsRole(address timelock, address executor);
/// @notice The batch is not ready to execute.
/// @param id The operation id.
/// @param pending Whether the operation is pending.
/// @param done Whether the operation executed.
error EuConfiscationOperationNotReady(bytes32 id, bool pending, bool done);
/// @notice The operation did not reach its done state after execution.
/// @param id The operation id.
error EuConfiscationOperationNotDone(bytes32 id);

/// @return The execute record follows the schedule on every chain.
function executeRevokeEuMinterConfiscationDeclaration() pure returns (ScriptDeclaration memory) {
    return ScriptDeclaration({
        id: LibStoxMigrations.EXECUTE_REVOKE_EU_MINTER_CONFISCATION,
        onto: LibStoxMigrations.SCHEDULE_REVOKE_EU_MINTER_CONFISCATION,
        history: false
    });
}

/// @title ExecuteRevokeEuMinterConfiscation
/// @notice `execute()` broadcasts permissionless execution of the ready batch. After execution or independently
/// completed revocation, `run()` authors only the Safe's migration record, with no pending operation.
contract ExecuteRevokeEuMinterConfiscation is StoxSafeBundleScript, IStoxScript {
    /// @inheritdoc IStoxScript
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return executeRevokeEuMinterConfiscationDeclaration();
    }

    /// @inheritdoc SafeBundleScript
    function bundleName() internal pure override returns (string memory) {
        return "ST0x migration record: execute-revoke-eu-minter-confiscation";
    }

    /// @inheritdoc SafeBundleScript
    function artifactPath() internal view virtual override returns (string memory) {
        return string.concat("out/20261224-execute-revoke-eu-minter-confiscation-", vm.toString(block.chainid), ".json");
    }

    /// @inheritdoc SafeBundleScript
    function safe() internal view override returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
    }

    /// @return The chain's governance timelock.
    function timelock() internal view returns (TimelockController) {
        return TimelockController(payable(LibTimelockInvariants.timelockForChainId(block.chainid)));
    }

    /// @return The exact batch's operation id.
    function revokeId() internal view returns (bytes32) {
        return LibTimelockRoleRevoke.operationId(
            address(timelock()),
            LibAuthoriserInvariants.euAuthoriserForChainId(block.chainid),
            LibAuthoriserInvariants.GRANTEE_EU_MINTER,
            revokeEuMinterConfiscationRoles(),
            REVOKE_EU_MINTER_CONFISCATION_SALT
        );
    }

    /// @inheritdoc SafeBundleScript
    function preflight() internal view override {
        (address chainSafe,) = assertEuMinterRevocationSafety();
        LibStoxMigrations.assertNext(executeRevokeEuMinterConfiscationDeclaration(), chainSafe);
        assertNotPending();
        LibAuthoriserInvariants.assertEuConfiscationRevoked(block.chainid);
    }

    /// @notice An unfinished operation cannot be hidden behind a record-only bundle.
    function assertNotPending() internal view {
        LibTimelockRoleRevoke.assertNotPending(
            address(timelock()),
            LibAuthoriserInvariants.euAuthoriserForChainId(block.chainid),
            LibAuthoriserInvariants.GRANTEE_EU_MINTER,
            revokeEuMinterConfiscationRoles(),
            REVOKE_EU_MINTER_CONFISCATION_SALT
        );
    }

    /// @inheritdoc SafeBundleScript
    function authorBundle() internal view override returns (SafeTx[] memory) {
        return LibStoxMigrations.recordOnlyBundle(executeRevokeEuMinterConfiscationDeclaration());
    }

    /// @inheritdoc SafeBundleScript
    function assertPostState() internal view override {
        assertNotPending();
        LibAuthoriserInvariants.assertEuConfiscationRevoked(block.chainid);
        LibStoxMigrations.assertRecorded(executeRevokeEuMinterConfiscationDeclaration());
    }

    /// @notice Broadcasts the ready operation from a caller with no executor role and verifies its postconditions.
    function execute() external {
        (, address governance) = assertEuMinterRevocationSafety();
        TimelockController controller = TimelockController(payable(governance));
        if (IAccessControl(governance).hasRole(LibTimelockInvariants.TIMELOCK_EXECUTOR_ROLE, msg.sender)) {
            revert EuConfiscationExecutorHoldsRole(governance, msg.sender);
        }
        bytes32 id = revokeId();
        if (!controller.isOperationReady(id)) {
            revert EuConfiscationOperationNotReady(
                id, controller.isOperationPending(id), controller.isOperationDone(id)
            );
        }
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = LibTimelockRoleRevoke.batch(
            LibAuthoriserInvariants.euAuthoriserForChainId(block.chainid),
            LibAuthoriserInvariants.GRANTEE_EU_MINTER,
            revokeEuMinterConfiscationRoles()
        );
        vm.startBroadcast();
        controller.executeBatch(targets, values, payloads, bytes32(0), REVOKE_EU_MINTER_CONFISCATION_SALT);
        vm.stopBroadcast();
        if (!controller.isOperationDone(id)) revert EuConfiscationOperationNotDone(id);
        LibAuthoriserInvariants.assertEuConfiscationRevoked(block.chainid);
    }
}
