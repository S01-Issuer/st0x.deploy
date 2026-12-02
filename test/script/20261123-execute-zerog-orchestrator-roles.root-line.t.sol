// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {SafeTx} from "rain-deploy-0.1.43/src/lib/LibSafeTx.sol";

import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {IRecordScriptHooks, RootLineRecordScriptTest} from "../lib/RootLineRecordScriptTest.sol";
import {ExecuteZerogOrchestratorRolesHarness} from "./ExecuteZerogOrchestratorRolesHarness.sol";
import {ZerogRootLineFixture} from "./ZerogRootLineFixture.sol";

/// @title ExecuteZerogOrchestratorRolesRootLineTest
/// @notice The execution's record on live 0G, onto the service-signer revoke's execution record, once the batch has
/// executed.
contract ExecuteZerogOrchestratorRolesRootLineTest is ZerogRootLineFixture, RootLineRecordScriptTest {
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new ExecuteZerogOrchestratorRolesHarness("root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER;
    }

    /// @dev The schedule as the signers land it, then the revoke's schedule record alone.
    function landBeforeOnto() internal override {
        forkZerogAtTheTokenRecord();
        landZerogLineBefore(LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER);
    }

    /// @dev The revoke's execution record alone, then the batch executed after the delay.
    function landOnto() internal override {
        landZerogLineThrough(LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER);
        executeAfterTheDelay();
    }

    function testBundleIsTheRecordAlone() external view {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 1, "bundle length");
    }
}
