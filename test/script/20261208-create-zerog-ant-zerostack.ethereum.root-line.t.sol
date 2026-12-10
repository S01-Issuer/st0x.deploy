// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibRainDeploy} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {SafeTx} from "rain-deploy-0.1.56/src/lib/LibSafeTx.sol";

import {
    executeRevokeServiceSignerDeclaration
} from "../../script/20261109-execute-revoke-service-signer-deposit-withdraw.s.sol";
import {
    scheduleRevokeServiceSignerDeclaration
} from "../../script/20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol";
import {bindBeaconInitialOwnerDeclaration} from "../../script/20261022-bind-beacon-initial-owner.s.sol";
import {orchestratorAdminToTimelockDeclaration} from "../../script/20261006-orchestrator-admin-to-timelock.s.sol";
import {
    handSafeOwnedBaseVaultsToTimelockDeclaration
} from "../../script/20261103-hand-safe-owned-base-vaults-to-timelock.s.sol";
import {qsepSetFleetAuthoriserDeclaration} from "../../script/20261111-qsep-set-fleet-authoriser.s.sol";
import {bindOrchestratorConfigDeclaration} from "../../script/20261113-bind-orchestrator-config.s.sol";
import {executeZerogOrchestratorRolesDeclaration} from "../../script/20261123-execute-zerog-orchestrator-roles.s.sol";
import {bindAuthoriserInitialAdminDeclaration} from "../../script/20261130-bind-authoriser-initial-admin.s.sol";
import {fillZerogTokenSlotsDeclaration} from "../../script/20261207-fill-zerog-token-slots.s.sol";
import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {LibTestSafeOwnerAddition} from "../lib/LibTestSafeOwnerAddition.sol";
import {IRecordScriptHooks, RootLineRecordScriptTest} from "../lib/RootLineRecordScriptTest.sol";
import {CreateZerogAntZerostackHarness} from "./CreateZerogAntZerostackHarness.sol";

/// @title CreateZerogAntZerostackEthereumRootLineTest
/// @notice On Ethereum the bundle is the record alone, onto the 0G token slot fill, and creates nothing. Live
/// Ethereum's line stops at the 0G orchestrator roles schedule; the Safe writes the records after it.
contract CreateZerogAntZerostackEthereumRootLineTest is RootLineRecordScriptTest {
    /// @notice A recent Ethereum block, its line at the 0G orchestrator roles schedule and its deployers at 67 tokens.
    uint256 internal constant ETHEREUM_BLOCK = 26586000;

    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new CreateZerogAntZerostackHarness("ethereum-root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS;
    }

    function writeRecord(ScriptDeclaration memory declaration) internal {
        LibTestRootLine.write(vm, safeAddress(), declaration.id, declaration.onto);
    }

    function landBeforeOnto() internal override {
        vm.createSelectFork(LibRainDeploy.ETHEREUM, ETHEREUM_BLOCK);
        assertEq(block.chainid, LibSafeInvariants.ETHEREUM_CHAIN_ID, "on Ethereum");
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES, "live Ethereum head");
        LibTestSafeOwnerAddition.addPinnedOwner(vm);
        writeRecord(scheduleRevokeServiceSignerDeclaration());
        writeRecord(executeRevokeServiceSignerDeclaration());
        writeRecord(executeZerogOrchestratorRolesDeclaration());
        writeRecord(bindBeaconInitialOwnerDeclaration());
        writeRecord(orchestratorAdminToTimelockDeclaration());
        writeRecord(handSafeOwnedBaseVaultsToTimelockDeclaration());
        writeRecord(qsepSetFleetAuthoriserDeclaration());
        writeRecord(bindOrchestratorConfigDeclaration());
        writeRecord(bindAuthoriserInitialAdminDeclaration());
    }

    function landOnto() internal override {
        writeRecord(fillZerogTokenSlotsDeclaration());
    }

    function testBundleIsTheRecordAlone() external view {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 1, "bundle length");
    }

    function testLandedRecordCreatesNothing() external {
        uint256 vaultNonce = vm.getNonce(LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1);
        uint256 wrapperNonce = vm.getNonce(LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1);
        assertEq(vaultNonce, 3 + 2 * 67, "Ethereum's vault deployer at 67 tokens");
        assertEq(wrapperNonce, 1 + 67, "Ethereum's wrapper deployer at 67 tokens");
        sScript.callPreflight();
        executeBundle();
        sScript.callAssertPostState();
        assertEq(
            vm.getNonce(LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1),
            vaultNonce,
            "vault deployer"
        );
        assertEq(
            vm.getNonce(LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1),
            wrapperNonce,
            "wrapper deployer"
        );
    }
}
