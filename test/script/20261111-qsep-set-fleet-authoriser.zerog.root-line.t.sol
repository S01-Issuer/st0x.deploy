// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {QsepSetFleetAuthoriserRecorded} from "../../script/20261111-qsep-set-fleet-authoriser.s.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTokenInvariants} from "../../src/lib/LibTokenInvariants.sol";
import {IRecordScriptHooks} from "../lib/RootLineRecordScriptTest.sol";
import {QsepSetFleetAuthoriserHarness} from "./QsepSetFleetAuthoriserHarness.sol";
import {ZerogRootLineScriptTest} from "./ZerogRootLineScriptTest.sol";

/// @title QsepSetFleetAuthoriserZerogRootLineTest
/// @notice The tQSEP migration on 0G, onto the Safe-owned Base vault handover.
contract QsepSetFleetAuthoriserZerogRootLineTest is ZerogRootLineScriptTest {
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new QsepSetFleetAuthoriserHarness("zerog-root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.HAND_SAFE_OWNED_BASE_VAULTS_TO_TIMELOCK;
    }

    function ownRecordPreflightRefusal() internal pure override returns (bytes memory) {
        return abi.encodeWithSelector(QsepSetFleetAuthoriserRecorded.selector, declaredId());
    }

    /// The state that makes the 0G bundle the record alone.
    function testZerogHasNeitherTheVaultNorTheV3Clone() external view {
        assertEq(LibTokenInvariants.QSEP_RECEIPT_VAULT.code.length, 0, "no tQSEP vault");
        assertEq(LibAuthoriserInvariants.STOX_PROD_AUTHORISER_V3_CLONE.code.length, 0, "no V3 clone");
    }
}
