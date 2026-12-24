// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibSafeFork} from "rain-deploy-0.1.62/src/lib/LibSafeFork.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {IRecordScriptHooks, RootLineRecordScriptTest} from "../lib/RootLineRecordScriptTest.sol";
import {RevokeEuMinterConfiscationFixture} from "./RevokeEuMinterConfiscationFixture.sol";

contract ExecuteRevokeEuMinterConfiscationRootLineTest is RevokeEuMinterConfiscationFixture, RootLineRecordScriptTest {
    function setUp() public override(RevokeEuMinterConfiscationFixture, RootLineRecordScriptTest) {
        RootLineRecordScriptTest.setUp();
    }

    function newScript() internal view override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(executor));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.EXECUTE_REVOKE_EU_MINTER_CONFISCATION;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.SCHEDULE_REVOKE_EU_MINTER_CONFISCATION;
    }

    function landBeforeOnto() internal override {
        prepareChain(LibSafeInvariants.BASE_CHAIN_ID);
        revokeOutsideBatch(SHARES);
        revokeOutsideBatch(RECEIPT);
    }

    function landOnto() internal override {
        LibSafeFork.executeBundle(vm, chainSafe, schedule.callAuthorBundle());
    }
}
