// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {console2} from "forge-std-1.17.0/src/console2.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {SafeBundleScript} from "rain-deploy-0.1.43/src/abstract/SafeBundleScript.sol";
import {SafeTx} from "rain-deploy-0.1.43/src/lib/LibSafeTx.sol";

import {StoxSafeBundleScript} from "../src/abstract/StoxSafeBundleScript.sol";
import {LibAuthoriserInvariants} from "../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibTimelockInvariants} from "../src/lib/LibTimelockInvariants.sol";
import {IStoxScript, ScriptDeclaration} from "../src/interface/IStoxScript.sol";
import {LibStoxMigrations} from "../src/lib/LibStoxMigrations.sol";
import {LibTimelockRoleRevoke} from "../src/lib/LibTimelockRoleRevoke.sol";

/// @notice The timelock does not hold the admin role of `role`.
/// @param timelock The timelock.
/// @param adminRole The admin role.
error TimelockLacksAdminRole(address timelock, bytes32 adminRole);

/// @notice After the bundle the service signer holds `DEPOSIT` or `WITHDRAW`
/// and the operation is not pending, or is ready inside its delay.
/// @param id The operation id.
error RevokeNotPendingInsideDelay(bytes32 id);

/// @dev The batch salt; the operation id on every chain depends on it.
bytes32 constant REVOKE_SERVICE_SIGNER_SALT = keccak256("st0x.revoke-service-signer-deposit-withdraw");

/// @notice The roles revoked from the service signer, in batch order.
/// @return The roles.
function revokeServiceSignerRoles() pure returns (bytes32[] memory) {
    bytes32[] memory roles = new bytes32[](2);
    roles[0] = keccak256("DEPOSIT");
    roles[1] = keccak256("WITHDRAW");
    return roles;
}

/// @notice This script's declaration: the Safe's record, after the Safe-owned Base vault handover.
/// @return The declaration.
function scheduleRevokeServiceSignerDeclaration() pure returns (ScriptDeclaration memory) {
    return ScriptDeclaration({
        id: LibStoxMigrations.SCHEDULE_REVOKE_SERVICE_SIGNER,
        onto: LibStoxMigrations.HAND_SAFE_OWNED_BASE_VAULTS_TO_TIMELOCK,
        history: false
    });
}

/// @title ScheduleRevokeServiceSignerDepositWithdraw
/// @notice Authors the per-chain Safe bundle that SCHEDULES the timelock batch
/// revoking `DEPOSIT` and `WITHDRAW` from the service signer on the chain's
/// authoriser, then writes the Safe's root-line record. The timelock holds
/// `DEPOSIT_ADMIN` and `WITHDRAW_ADMIN`, so it is the only route. The schedule
/// is included only while the service signer holds `DEPOSIT` or `WITHDRAW` and
/// the batch is not registered on the timelock; otherwise the bundle is the
/// record alone.
///
/// @dev Dispatch via `Actions → run-script` with
/// `script = 20261109-schedule-revoke-service-signer-deposit-withdraw` per chain.
contract ScheduleRevokeServiceSignerDepositWithdraw is StoxSafeBundleScript, IStoxScript {
    /// @inheritdoc IStoxScript
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return scheduleRevokeServiceSignerDeclaration();
    }

    /// @inheritdoc SafeBundleScript
    function bundleName() internal pure override returns (string memory) {
        return "ST0x RBAC: schedule revoking DEPOSIT and WITHDRAW from the service signer";
    }

    /// @inheritdoc SafeBundleScript
    function artifactPath() internal view virtual override returns (string memory) {
        return string.concat(
            "out/20261109-schedule-revoke-service-signer-deposit-withdraw-", vm.toString(block.chainid), ".json"
        );
    }

    /// @inheritdoc SafeBundleScript
    function safe() internal view override returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
    }

    /// @notice The chain's governance timelock.
    /// @return The timelock.
    function timelock() internal view returns (address) {
        return LibTimelockInvariants.timelockForChainId(block.chainid);
    }

    /// @notice The revoke batch's operation id on the chain's timelock.
    /// @return The operation id.
    function revokeId() internal view returns (bytes32) {
        return LibTimelockRoleRevoke.operationId(
            timelock(),
            LibAuthoriserInvariants.authoriserForChainId(block.chainid),
            LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C,
            revokeServiceSignerRoles(),
            REVOKE_SERVICE_SIGNER_SALT
        );
    }

    /// @notice Whether the service signer holds `DEPOSIT` or `WITHDRAW` on the
    /// chain's authoriser.
    /// @return True if either role is held.
    function signerHoldsRole() internal view returns (bool) {
        IAccessControl access = IAccessControl(LibAuthoriserInvariants.authoriserForChainId(block.chainid));
        bytes32[] memory roles = revokeServiceSignerRoles();
        for (uint256 i = 0; i < roles.length; i++) {
            if (access.hasRole(roles[i], LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C)) return true;
        }
        return false;
    }

    /// @notice Whether the bundle schedules the batch.
    /// @return True while the service signer holds either role and the batch
    /// is not registered.
    function schedules() internal view returns (bool) {
        return signerHoldsRole() && !TimelockController(payable(timelock())).isOperation(revokeId());
    }

    /// @inheritdoc SafeBundleScript
    function preflight() internal view override {
        address chainSafe = LibSafeInvariants.assertActiveChainTokenOwnerSafe(block.chainid);
        LibTimelockInvariants.assertTimelockState(timelock(), chainSafe);
        LibStoxMigrations.assertNext(scheduleRevokeServiceSignerDeclaration(), chainSafe);
        IAccessControl access = IAccessControl(LibAuthoriserInvariants.activeChainAuthoriser());

        if (!access.hasRole(keccak256("DEPOSIT_ADMIN"), timelock())) {
            revert TimelockLacksAdminRole(timelock(), keccak256("DEPOSIT_ADMIN"));
        }
        if (!access.hasRole(keccak256("WITHDRAW_ADMIN"), timelock())) {
            revert TimelockLacksAdminRole(timelock(), keccak256("WITHDRAW_ADMIN"));
        }
    }

    /// @inheritdoc SafeBundleScript
    /// @dev The schedule while `schedules()`, then the record.
    function authorBundle() internal view override returns (SafeTx[] memory) {
        bool schedule = schedules();
        SafeTx[] memory txs = new SafeTx[]((schedule ? 1 : 0) + 1);
        uint256 i = 0;
        if (schedule) {
            txs[i++] = SafeTx({
                to: timelock(),
                value: 0,
                data: LibTimelockRoleRevoke.scheduleCalldata(
                    LibAuthoriserInvariants.authoriserForChainId(block.chainid),
                    LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C,
                    revokeServiceSignerRoles(),
                    REVOKE_SERVICE_SIGNER_SALT
                ),
                operation: Enum.Operation.Call
            });
        }
        txs[i] = LibStoxMigrations.recordTx(scheduleRevokeServiceSignerDeclaration());
        return txs;
    }

    /// @inheritdoc SafeBundleScript
    /// @dev While the service signer holds `DEPOSIT` or `WITHDRAW`, the batch
    /// is pending inside its delay.
    function assertPostState() internal view override {
        if (signerHoldsRole()) {
            TimelockController controller = TimelockController(payable(timelock()));
            bytes32 id = revokeId();
            if (!controller.isOperationPending(id) || controller.isOperationReady(id)) {
                revert RevokeNotPendingInsideDelay(id);
            }
        }
        LibStoxMigrations.assertRecorded(scheduleRevokeServiceSignerDeclaration());
    }

    /// @inheritdoc SafeBundleScript
    /// @dev Proves execution only while the batch is pending.
    function assertReversible() internal override {
        if (!TimelockController(payable(timelock())).isOperationPending(revokeId())) return;
        uint256 postBundle = vm.snapshotState();
        proveExecution();
        vm.revertToState(postBundle);
    }

    /// @notice After the delay, executes the batch as an address with no role
    /// and checks the authoriser's grants.
    function proveExecution() internal {
        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        address authoriser = LibAuthoriserInvariants.authoriserForChainId(block.chainid);
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = LibTimelockRoleRevoke.batch(
            authoriser, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C, revokeServiceSignerRoles()
        );
        vm.prank(address(0xdead));
        TimelockController(payable(timelock()))
            .executeBatch(targets, values, payloads, bytes32(0), REVOKE_SERVICE_SIGNER_SALT);

        LibTimelockRoleRevoke.assertRevoked(
            authoriser, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C, revokeServiceSignerRoles()
        );
        LibAuthoriserInvariants.assertExpectedGrants(authoriser, address(safe()), timelock());
        console2.log("Execution proven: service signer DEPOSIT and WITHDRAW revoked by a roleless executor");
    }
}
