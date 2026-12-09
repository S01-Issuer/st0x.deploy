// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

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
import {scheduleZerogOrchestratorRolesDeclaration} from "../../script/20261123-schedule-zerog-orchestrator-roles.s.sol";
import {executeZerogOrchestratorRolesDeclaration} from "../../script/20261123-execute-zerog-orchestrator-roles.s.sol";
import {bindAuthoriserInitialAdminDeclaration} from "../../script/20261130-bind-authoriser-initial-admin.s.sol";
import {fillZerogTokenSlotsDeclaration} from "../../script/20261207-fill-zerog-token-slots.s.sol";
import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {IRecordScriptHooks, RootLineRecordScriptTest} from "../lib/RootLineRecordScriptTest.sol";
import {CreateZerogAntZerostackHarness} from "./CreateZerogAntZerostackHarness.sol";
import {ZerogOrchestratorRolesFixture} from "./ZerogOrchestratorRolesFixture.sol";

/// @title CreateZerogAntZerostackOffZerogRootLineTest
/// @notice Off 0G the bundle is the record alone, right after the 0G token slot fill, and creates nothing. Live 0G
/// stands in for HyperEVM: its Safe and timelock are at HyperEVM's pinned addresses, so under HyperEVM's chain id the
/// script reads them through the shared pins.
contract CreateZerogAntZerostackOffZerogRootLineTest is ZerogOrchestratorRolesFixture, RootLineRecordScriptTest {
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new CreateZerogAntZerostackHarness("off-zerog-root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS;
    }

    function writeRecord(ScriptDeclaration memory declared) internal {
        LibTestRootLine.write(vm, safeAddress(), declared.id, declared.onto);
    }

    function landBeforeOnto() internal override {
        forkZerogAtTheTokenRecord();
        vm.chainId(LibSafeInvariants.HYPEREVM_CHAIN_ID);
        writeRecord(scheduleZerogOrchestratorRolesDeclaration());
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
