// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {console2} from "forge-std-1.17.0/src/console2.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
<<<<<<< HEAD
import {SafeBundleScript} from "rain-deploy-0.1.56/src/abstract/SafeBundleScript.sol";
import {SafeTx} from "rain-deploy-0.1.56/src/lib/LibSafeTx.sol";
=======
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {SafeBundleScript} from "rain-deploy-0.1.56/src/abstract/SafeBundleScript.sol";
import {SafeTx} from "rain-deploy-0.1.56/src/lib/LibSafeTx.sol";
>>>>>>> origin/main

import {StoxSafeBundleScript} from "../src/abstract/StoxSafeBundleScript.sol";
import {IStoxScript, ScriptDeclaration} from "../src/interface/IStoxScript.sol";
import {LibAuthoriserInvariants} from "../src/lib/LibAuthoriserInvariants.sol";
import {LibOrchestratorInvariants} from "../src/lib/LibOrchestratorInvariants.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../src/lib/LibTimelockInvariants.sol";
import {LibZerogOrchestratorRoles} from "../src/lib/LibZerogOrchestratorRoles.sol";

/// @notice The broadcasting key holds `EXECUTOR_ROLE`, so an execution would prove nothing about permissionless
/// execution.
/// @param timelock The timelock.
/// @param executor The broadcasting key.
error ZerogOrchestratorRolesExecutorHoldsRole(address timelock, address executor);

/// @notice The batch is not ready.
/// @param id The operation id.
/// @param pending Whether the operation is pending.
/// @param done Whether the operation has executed.
error ZerogOrchestratorRolesNotReady(bytes32 id, bool pending, bool done);

/// @notice The executed operation is not done afterwards.
/// @param id The operation id.
error ZerogOrchestratorRolesNotDone(bytes32 id);

/// @notice This script's declaration on the root line: after the service-signer revoke's execution record.
/// @return The declaration.
function executeZerogOrchestratorRolesDeclaration() pure returns (ScriptDeclaration memory) {
    return ScriptDeclaration({
        id: LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES,
        onto: LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER,
        history: false
    });
}

/// @title ExecuteZerogOrchestratorRoles
/// @notice `execute()` executes the 0G orchestrator roles batch from the CI deploy key, which holds no role. The
/// batch is rebuilt by `LibZerogOrchestratorRoles`, the library the schedule script uses.
///
/// `run()` authors the Safe bundle that writes this script's record on the root line, preceded by the batch execution
/// while the batch is ready. A batch still waiting is refused; otherwise the bundle is record-only and is refused
/// unless every grant already holds.
///
/// @dev Dispatch `execute()` via `Actions → manual-broadcast` with
/// `script = 20261123-execute-zerog-orchestrator-roles`, `sig = execute()`, and `run()` via `Actions → run-script`
/// with the same `script` per chain.
contract ExecuteZerogOrchestratorRoles is StoxSafeBundleScript, IStoxScript {
    /// @inheritdoc IStoxScript
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return executeZerogOrchestratorRolesDeclaration();
    }

    /// @notice Execute the batch.
    function execute() external {
        address safeAddress = LibSafeInvariants.assertActiveChainTokenOwnerSafe(block.chainid);
        address chainTimelock = LibTimelockInvariants.timelockForChainId(block.chainid);
        LibTimelockInvariants.assertTimelockState(chainTimelock, safeAddress);
        if (IAccessControl(chainTimelock).hasRole(LibTimelockInvariants.TIMELOCK_EXECUTOR_ROLE, msg.sender)) {
            revert ZerogOrchestratorRolesExecutorHoldsRole(chainTimelock, msg.sender);
        }

        TimelockController controller = TimelockController(payable(chainTimelock));
        bytes32 id = LibZerogOrchestratorRoles.operationId(chainTimelock);
        if (!controller.isOperationReady(id)) {
            revert ZerogOrchestratorRolesNotReady(id, controller.isOperationPending(id), controller.isOperationDone(id));
        }

        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = LibZerogOrchestratorRoles.batch();
        console2.log("Executing the 0G orchestrator roles batch:", vm.toString(id));
        vm.startBroadcast();
        controller.executeBatch(targets, values, payloads, bytes32(0), LibZerogOrchestratorRoles.SALT);
        vm.stopBroadcast();
        if (!controller.isOperationDone(id)) revert ZerogOrchestratorRolesNotDone(id);
        LibZerogOrchestratorRoles.assertGranted();
    }

    /// @inheritdoc SafeBundleScript
    function bundleName() internal pure override returns (string memory) {
        return "ST0x migration record: execute-zerog-orchestrator-roles";
    }

    /// @inheritdoc SafeBundleScript
    function artifactPath() internal view virtual override returns (string memory) {
        return
            string.concat("out/20261123-execute-zerog-orchestrator-roles-record-", vm.toString(block.chainid), ".json");
    }

    /// @inheritdoc SafeBundleScript
    function safe() internal view override returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
    }

    /// @notice The chain's timelock and the batch's operation id on it.
    /// @return The timelock.
    /// @return The operation id.
    function operation() internal view returns (TimelockController, bytes32) {
        address chainTimelock = LibTimelockInvariants.timelockForChainId(block.chainid);
        return (TimelockController(payable(chainTimelock)), LibZerogOrchestratorRoles.operationId(chainTimelock));
    }

    /// @inheritdoc SafeBundleScript
    /// @dev The batch is ready, or no batch is waiting and every grant already holds.
    function preflight() internal view override {
        LibStoxMigrations.assertNext(executeZerogOrchestratorRolesDeclaration(), address(safe()));
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe());
        (TimelockController controller, bytes32 id) = operation();
        if (controller.isOperationReady(id)) return;
        if (controller.isOperationPending(id)) revert ZerogOrchestratorRolesNotReady(id, true, false);
        LibZerogOrchestratorRoles.assertGranted();
    }

    /// @inheritdoc SafeBundleScript
    /// @dev The batch execution while the batch is ready, then the record.
    function authorBundle() internal view override returns (SafeTx[] memory) {
        (TimelockController controller, bytes32 id) = operation();
        bool execute_ = controller.isOperationReady(id);
        SafeTx[] memory txs = new SafeTx[]((execute_ ? 1 : 0) + 1);
        uint256 i = 0;
        if (execute_) {
            (address[] memory targets, uint256[] memory values, bytes[] memory payloads) =
                LibZerogOrchestratorRoles.batch();
            txs[i++] = SafeTx({
                to: address(controller),
                value: 0,
                data: abi.encodeCall(
                    TimelockController.executeBatch,
                    (targets, values, payloads, bytes32(0), LibZerogOrchestratorRoles.SALT)
                ),
                operation: Enum.Operation.Call
            });
        }
        txs[i] = LibStoxMigrations.recordTx(executeZerogOrchestratorRolesDeclaration());
        return txs;
    }

    /// @inheritdoc SafeBundleScript
    /// @dev Every grant holds; a registered batch is done, and the orchestrator and the US authoriser hold every pair
    /// `LibIdealRoles` expects of them.
    function assertPostState() internal view override {
        LibZerogOrchestratorRoles.assertGranted();
        (TimelockController controller, bytes32 id) = operation();
        if (controller.isOperation(id)) {
            if (!controller.isOperationDone(id)) revert ZerogOrchestratorRolesNotDone(id);
            address chainSafe = address(safe());
            LibAuthoriserInvariants.assertExpectedGrants(
                LibAuthoriserInvariants.activeChainAuthoriser(), chainSafe, address(controller)
            );
            LibOrchestratorInvariants.assertExpectedGrants(chainSafe, address(controller));
        }
        LibStoxMigrations.assertRecorded(executeZerogOrchestratorRolesDeclaration());
    }
}
