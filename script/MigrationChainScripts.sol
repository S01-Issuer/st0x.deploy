// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {ScriptDeclaration} from "../src/interface/IStoxScript.sol";
import {ChainedBackfillMigrationRegistryV5} from "./ChainedBackfillMigrationRegistryV5.sol";
import {ChainedBindAuthoriserInitialAdmin} from "./ChainedBindAuthoriserInitialAdmin.sol";
import {ChainedBindBeaconInitialOwner} from "./ChainedBindBeaconInitialOwner.sol";
import {ChainedBindOrchestratorConfig} from "./ChainedBindOrchestratorConfig.sol";
import {ChainedCreateZerogAntZerostack} from "./ChainedCreateZerogAntZerostack.sol";
import {ChainedCreateZerogTokens} from "./ChainedCreateZerogTokens.sol";
import {ChainedExecuteRevokeServiceSignerDepositWithdraw} from "./ChainedExecuteRevokeServiceSignerDepositWithdraw.sol";
import {ChainedExecuteZerogOrchestratorRoles} from "./ChainedExecuteZerogOrchestratorRoles.sol";
import {ChainedFillZerogTokenSlots} from "./ChainedFillZerogTokenSlots.sol";
import {ChainedHandSafeOwnedBaseVaultsToTimelock} from "./ChainedHandSafeOwnedBaseVaultsToTimelock.sol";
import {ChainedOrchestratorAdminToTimelock} from "./ChainedOrchestratorAdminToTimelock.sol";
import {ChainedQsepSetFleetAuthoriser} from "./ChainedQsepSetFleetAuthoriser.sol";
import {
    ChainedScheduleRevokeServiceSignerDepositWithdraw
} from "./ChainedScheduleRevokeServiceSignerDepositWithdraw.sol";
import {ChainedScheduleZerogOrchestratorRoles} from "./ChainedScheduleZerogOrchestratorRoles.sol";

/// @notice A Safe bundle script as `script/20261213-author-migration-chain.s.sol` drives it: the script's own
/// `run()` and `verify(string)`, with the artifact written where the chain says.
interface IChainedScript {
    /// @param chainId The chain id.
    /// @return The script's declaration on `chainId`.
    function declaration(uint256 chainId) external pure returns (ScriptDeclaration memory);

    /// @notice Sets where the next `run()` writes its Safe Transaction Builder JSON.
    /// @param path The path.
    function setChainArtifactPath(string calldata path) external;

    /// @return The bundle's `safeTxHash` at the Safe's nonce before execution.
    function run() external returns (bytes32);

    /// @param jsonPath The artifact to check.
    /// @return The bundle's `safeTxHash` at the Safe's nonce.
    function verify(string calldata jsonPath) external view returns (bytes32);
}

/// @title LibMigrationChainScripts
/// @notice The Safe bundle scripts the migration chain can author, each a script that writes a Safe Transaction
/// Builder JSON from `run() returns (bytes32)` and checks one with `verify(string) returns (bytes32)`. The chain
/// orders them by their declarations, so this list's order does not matter. `MigrationChainScriptsTest` requires
/// every `run-script` choice of that shape to be here.
library LibMigrationChainScripts {
    /// @return names Each script's file name under `script/`, without `.s.sol`.
    /// @return contractIds Each script's chained contract, as `vm.deployCode` takes it.
    function scripts() internal pure returns (string[] memory names, string[] memory contractIds) {
        names = new string[](14);
        contractIds = new string[](14);
        names[0] = "20261030-backfill-migration-registry-v5";
        contractIds[0] = contractId(type(ChainedBackfillMigrationRegistryV5).name);
        names[1] = "20261119-create-zerog-tokens";
        contractIds[1] = contractId(type(ChainedCreateZerogTokens).name);
        names[2] = "20261123-schedule-zerog-orchestrator-roles";
        contractIds[2] = contractId(type(ChainedScheduleZerogOrchestratorRoles).name);
        names[3] = "20261111-qsep-set-fleet-authoriser";
        contractIds[3] = contractId(type(ChainedQsepSetFleetAuthoriser).name);
        names[4] = "20261123-execute-zerog-orchestrator-roles";
        contractIds[4] = contractId(type(ChainedExecuteZerogOrchestratorRoles).name);
        names[5] = "20261022-bind-beacon-initial-owner";
        contractIds[5] = contractId(type(ChainedBindBeaconInitialOwner).name);
        names[6] = "20261006-orchestrator-admin-to-timelock";
        contractIds[6] = contractId(type(ChainedOrchestratorAdminToTimelock).name);
        names[7] = "20261103-hand-safe-owned-base-vaults-to-timelock";
        contractIds[7] = contractId(type(ChainedHandSafeOwnedBaseVaultsToTimelock).name);
        names[8] = "20261113-bind-orchestrator-config";
        contractIds[8] = contractId(type(ChainedBindOrchestratorConfig).name);
        names[9] = "20261130-bind-authoriser-initial-admin";
        contractIds[9] = contractId(type(ChainedBindAuthoriserInitialAdmin).name);
        names[10] = "20261207-fill-zerog-token-slots";
        contractIds[10] = contractId(type(ChainedFillZerogTokenSlots).name);
        names[11] = "20261208-create-zerog-ant-zerostack";
        contractIds[11] = contractId(type(ChainedCreateZerogAntZerostack).name);
        names[12] = "20261109-schedule-revoke-service-signer-deposit-withdraw";
        contractIds[12] = contractId(type(ChainedScheduleRevokeServiceSignerDepositWithdraw).name);
        names[13] = "20261109-execute-revoke-service-signer-deposit-withdraw";
        contractIds[13] = contractId(type(ChainedExecuteRevokeServiceSignerDepositWithdraw).name);
    }

    /// @return The contract id of the chained contract `name`, declared alone in `script/<name>.sol`.
    function contractId(string memory name) private pure returns (string memory) {
        return string.concat(name, ".sol:", name);
    }
}
