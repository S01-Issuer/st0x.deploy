// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {CONFISCATE_SHARES, CONFISCATE_RECEIPT} from "rain-vats-0.2.42/src/abstract/OffchainAssetReceiptVault.sol";
import {
    CONFISCATE_SHARES_ADMIN,
    CONFISCATE_RECEIPT_ADMIN
} from "rain-vats-0.2.42/src/concrete/authorize/OffchainAssetReceiptVaultAuthorizerV1.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {SafeBundleScript} from "rain-deploy-0.1.62/src/abstract/SafeBundleScript.sol";
import {LibSafeFork} from "rain-deploy-0.1.62/src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.62/src/lib/LibSafeTxBuilderJson.sol";
import {StoxSafeBundleScript} from "../src/abstract/StoxSafeBundleScript.sol";
import {LibAuthoriserInvariants} from "../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibTimelockInvariants} from "../src/lib/LibTimelockInvariants.sol";
import {LibStoxMigrations} from "../src/lib/LibStoxMigrations.sol";
import {LibTimelockRoleRevoke} from "../src/lib/LibTimelockRoleRevoke.sol";
import {IStoxScript, ScriptDeclaration} from "../src/interface/IStoxScript.sol";

/// @notice An operating role has the wrong admin role.
/// @param role The operating role.
/// @param expected The required admin.
/// @param actual The observed admin.
error EuConfiscationAdminMismatch(bytes32 role, bytes32 expected, bytes32 actual);
/// @notice A consumed operation cannot revoke a newly granted permission.
/// @param id The operation id.
error EuConfiscationOperationConsumed(bytes32 id);
/// @notice A retained confiscation grant has no pending revocation.
/// @param id The operation id.
error EuConfiscationOperationNotPending(bytes32 id);
/// @notice Recovery requires the schedule record at the root-line head.
/// @param head The observed head.
error EuConfiscationRescheduleNotAtSchedule(bytes32 head);
/// @notice Only an unset operation can be rescheduled after cancellation.
/// @param id The operation id.
error EuConfiscationRescheduleRegistered(bytes32 id);
/// @notice No revocation is needed; use the execute record-only path.
error EuConfiscationNoRetainedGrant();

/// @dev Shared by schedule, execution and operation hashing.
bytes32 constant REVOKE_EU_MINTER_CONFISCATION_SALT = keccak256("st0x.revoke-eu-minter-confiscation");

/// @return roles The two operating confiscation roles in batch order.
function revokeEuMinterConfiscationRoles() pure returns (bytes32[] memory roles) {
    roles = new bytes32[](2);
    roles[0] = CONFISCATE_SHARES;
    roles[1] = CONFISCATE_RECEIPT;
}

/// @return The schedule record appended to the terminal declared migration.
function scheduleRevokeEuMinterConfiscationDeclaration() pure returns (ScriptDeclaration memory) {
    return ScriptDeclaration({
        id: LibStoxMigrations.SCHEDULE_REVOKE_EU_MINTER_CONFISCATION,
        onto: LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER,
        history: false
    });
}

/// @notice Validates the clone, Safe, governance and retained ideal grants.
/// @return chainSafe The validated Safe.
/// @return timelock The chain's governance timelock.
function assertEuMinterRevocationSafety() view returns (address chainSafe, address timelock) {
    chainSafe = LibSafeInvariants.assertActiveChainTokenOwnerSafe(block.chainid);
    timelock = LibTimelockInvariants.timelockForChainId(block.chainid);
    LibTimelockInvariants.assertTimelockState(timelock, chainSafe);
    LibAuthoriserInvariants.assertEuAuthoriserDeployed(block.chainid);
    address target = LibAuthoriserInvariants.euAuthoriserForChainId(block.chainid);
    bytes32[] memory roles = revokeEuMinterConfiscationRoles();
    bytes32[2] memory admins = [CONFISCATE_SHARES_ADMIN, CONFISCATE_RECEIPT_ADMIN];
    for (uint256 i = 0; i < roles.length; i++) {
        bytes32 actual = IAccessControl(target).getRoleAdmin(roles[i]);
        if (actual != admins[i]) revert EuConfiscationAdminMismatch(roles[i], admins[i], actual);
    }
    LibAuthoriserInvariants.assertHeld(
        target,
        LibAuthoriserInvariants.idealEuGrants(
            timelock, LibAuthoriserInvariants.GRANTEE_EU_MINTER, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C
        )
    );
}

/// @title ScheduleRevokeEuMinterConfiscation
/// @notice Schedules the EU minter's two confiscation revocations and records the schedule on every chain.
/// Matching pending or ready operations are reused; absent grants require only the record.
/// `reschedule()` authors one direct Safe call after cancellation, without another migration record.
contract ScheduleRevokeEuMinterConfiscation is StoxSafeBundleScript, IStoxScript {
    /// @inheritdoc IStoxScript
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return scheduleRevokeEuMinterConfiscationDeclaration();
    }

    /// @inheritdoc SafeBundleScript
    function bundleName() internal pure override returns (string memory) {
        return "ST0x RBAC: schedule EU minter confiscation revocation";
    }

    /// @inheritdoc SafeBundleScript
    function artifactPath() internal view virtual override returns (string memory) {
        return
            string.concat("out/20261224-schedule-revoke-eu-minter-confiscation-", vm.toString(block.chainid), ".json");
    }

    /// @inheritdoc SafeBundleScript
    function safe() internal view override returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
    }

    /// @return The chain's governance timelock.
    function timelock() internal view returns (TimelockController) {
        return TimelockController(payable(LibTimelockInvariants.timelockForChainId(block.chainid)));
    }

    /// @return The exact batch's operation id on the chain.
    function revokeId() internal view returns (bytes32) {
        return LibTimelockRoleRevoke.operationId(
            address(timelock()),
            LibAuthoriserInvariants.euAuthoriserForChainId(block.chainid),
            LibAuthoriserInvariants.GRANTEE_EU_MINTER,
            revokeEuMinterConfiscationRoles(),
            REVOKE_EU_MINTER_CONFISCATION_SALT
        );
    }

    /// @return True while the minter retains either operating grant.
    function minterHoldsRole() internal view returns (bool) {
        IAccessControl access = IAccessControl(LibAuthoriserInvariants.euAuthoriserForChainId(block.chainid));
        bytes32[] memory roles = revokeEuMinterConfiscationRoles();
        for (uint256 i = 0; i < roles.length; i++) {
            if (access.hasRole(roles[i], LibAuthoriserInvariants.GRANTEE_EU_MINTER)) return true;
        }
        return false;
    }

    /// @inheritdoc SafeBundleScript
    function preflight() internal view override {
        (address chainSafe,) = assertEuMinterRevocationSafety();
        LibStoxMigrations.assertNext(scheduleRevokeEuMinterConfiscationDeclaration(), chainSafe);
        if (minterHoldsRole() && timelock().isOperationDone(revokeId())) {
            revert EuConfiscationOperationConsumed(revokeId());
        }
    }

    /// @return The exact `scheduleBatch` Safe call.
    function scheduleTx() internal view returns (SafeTx memory) {
        return SafeTx({
            to: address(timelock()),
            value: 0,
            data: LibTimelockRoleRevoke.scheduleCalldata(
                LibAuthoriserInvariants.euAuthoriserForChainId(block.chainid),
                LibAuthoriserInvariants.GRANTEE_EU_MINTER,
                revokeEuMinterConfiscationRoles(),
                REVOKE_EU_MINTER_CONFISCATION_SALT
            ),
            operation: Enum.Operation.Call
        });
    }

    /// @inheritdoc SafeBundleScript
    function authorBundle() internal view override returns (SafeTx[] memory txs) {
        bool schedules = minterHoldsRole() && !timelock().isOperation(revokeId());
        txs = new SafeTx[](schedules ? 2 : 1);
        if (schedules) txs[0] = scheduleTx();
        txs[txs.length - 1] = LibStoxMigrations.recordTx(scheduleRevokeEuMinterConfiscationDeclaration());
    }

    /// @inheritdoc SafeBundleScript
    function assertPostState() internal view override {
        if (minterHoldsRole()) {
            if (!timelock().isOperationPending(revokeId())) revert EuConfiscationOperationNotPending(revokeId());
        } else {
            LibAuthoriserInvariants.assertEuConfiscationRevoked(block.chainid);
        }
        LibStoxMigrations.assertRecorded(scheduleRevokeEuMinterConfiscationDeclaration());
    }

    /// @inheritdoc SafeBundleScript
    function assertReversible() internal override {
        if (!timelock().isOperationPending(revokeId())) return;
        uint256 snapshot = vm.snapshotState();
        uint256 readyAt = timelock().getTimestamp(revokeId());
        // forge-lint: disable-next-line(block-timestamp)
        if (block.timestamp < readyAt) vm.warp(readyAt);
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = LibTimelockRoleRevoke.batch(
            LibAuthoriserInvariants.euAuthoriserForChainId(block.chainid),
            LibAuthoriserInvariants.GRANTEE_EU_MINTER,
            revokeEuMinterConfiscationRoles()
        );
        TimelockController controller = timelock();
        vm.prank(address(0xdead));
        controller.executeBatch(targets, values, payloads, bytes32(0), REVOKE_EU_MINTER_CONFISCATION_SALT);
        LibAuthoriserInvariants.assertEuConfiscationRevoked(block.chainid);
        vm.revertToState(snapshot);
    }

    /// @return The recovery artifact's path.
    function rescheduleArtifactPath() internal view virtual returns (string memory) {
        return
            string.concat("out/20261224-reschedule-revoke-eu-minter-confiscation-", vm.toString(block.chainid), ".json");
    }

    /// @notice Recovery is only for a cancelled batch whose schedule record still heads the line.
    function reschedulePreflight() internal view {
        bytes32 head = LibStoxMigrations.head();
        if (
            head != LibStoxMigrations.SCHEDULE_REVOKE_EU_MINTER_CONFISCATION
                || LibStoxMigrations.applied(LibStoxMigrations.EXECUTE_REVOKE_EU_MINTER_CONFISCATION) != 0
        ) revert EuConfiscationRescheduleNotAtSchedule(head);
        assertEuMinterRevocationSafety();
        if (timelock().isOperation(revokeId())) revert EuConfiscationRescheduleRegistered(revokeId());
        if (!minterHoldsRole()) revert EuConfiscationNoRetainedGrant();
    }

    /// @notice Authors the original schedule alone at the current Safe nonce, proves its fresh delay and execution.
    /// @return safeTxHash The direct-call Safe transaction hash.
    function reschedule() external returns (bytes32 safeTxHash) {
        string memory path = rescheduleArtifactPath();
        if (vm.exists(path)) vm.removeFile(path);
        reschedulePreflight();
        SafeTx[] memory txs = new SafeTx[](1);
        txs[0] = scheduleTx();
        Safe chainSafe = safe();
        uint256 nonce = chainSafe.nonce();
        safeTxHash = LibSafeTx.safeTxHash(chainSafe, txs[0], nonce);
        LibSafeFork.execute(vm, chainSafe, txs[0]);
        if (!timelock().isOperationPending(revokeId()) || timelock().isOperationReady(revokeId())) {
            revert EuConfiscationOperationNotPending(revokeId());
        }
        if (LibStoxMigrations.head() != LibStoxMigrations.SCHEDULE_REVOKE_EU_MINTER_CONFISCATION) {
            revert EuConfiscationRescheduleNotAtSchedule(LibStoxMigrations.head());
        }
        assertReversible();
        string memory json = LibSafeTxBuilderJson.toJson(
            vm, address(chainSafe), block.chainid, "ST0x RBAC: reschedule EU minter confiscation revocation", txs
        );
        vm.writeFile(path, json);
        console2.log("==== TX BUILDER JSON BEGIN ====");
        console2.log(json);
        console2.log("==== TX BUILDER JSON END ====");
        logDirectCall(chainSafe, txs[0], nonce, safeTxHash);
        console2.log("Artifact:", path);
    }

    /// @notice Checks the recovery artifact's Safe, chain and exact single call against live state.
    /// @param jsonPath The recovery artifact.
    /// @return safeTxHash The direct-call hash at the current Safe nonce.
    function verifyReschedule(string calldata jsonPath) external view returns (bytes32 safeTxHash) {
        reschedulePreflight();
        SafeTx[] memory expected = new SafeTx[](1);
        expected[0] = scheduleTx();
        Safe chainSafe = safe();
        LibSafeTxBuilderJson.requireMatches(vm, vm.readFile(jsonPath), address(chainSafe), expected);
        uint256 nonce = chainSafe.nonce();
        safeTxHash = LibSafeTx.safeTxHash(chainSafe, expected[0], nonce);
        logDirectCall(chainSafe, expected[0], nonce, safeTxHash);
    }

    /// @param chainSafe The Safe.
    /// @param txn The direct call.
    /// @param nonce The consumed nonce.
    /// @param safeTxHash The direct-call hash.
    function logDirectCall(Safe chainSafe, SafeTx memory txn, uint256 nonce, bytes32 safeTxHash) internal view {
        console2.log("Safe:", address(chainSafe));
        console2.log("Nonce:", nonce);
        console2.log("To:", txn.to);
        console2.log("Value:", txn.value);
        console2.log("Operation: 0 (Call); safeTxGas, baseGas, gasPrice 0; gasToken, refundReceiver address(0)");
        console2.log("Data:", vm.toString(txn.data));
        console2.log("Data keccak256:", vm.toString(keccak256(txn.data)));
        console2.log("Operation id:", vm.toString(revokeId()));
        console2.log("Direct-call SafeTxHash:", vm.toString(safeTxHash));
    }
}
