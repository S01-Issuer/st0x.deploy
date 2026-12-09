// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {LibSafe} from "rain-deploy-0.1.56/src/lib/LibSafe.sol";
import {SafeTx} from "rain-deploy-0.1.56/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.56/src/lib/LibSafeTxBuilderJson.sol";

import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {RootLineRecordScriptTest} from "../lib/RootLineRecordScriptTest.sol";
import {ZerogRootLineFixture} from "./ZerogRootLineFixture.sol";

/// @dev The script's own entry point and where it writes its artifact.
interface IRunnableRecordScript {
    function run() external returns (bytes32);

    function callArtifactPath() external view returns (string memory);
}

/// @title ZerogRootLineScriptTest
/// @notice `RootLineRecordScriptTest` on 0G on `ZerogRootLineFixture`: before the onto, the line walked to the
/// migration before it; the onto landed as the fixture lands it. The bundle is what live 0G lacks, then the record.
abstract contract ZerogRootLineScriptTest is ZerogRootLineFixture, RootLineRecordScriptTest {
    function landBeforeOnto() internal virtual override {
        forkZerogAtTheTokenRecord();
        landZerogLineBefore(declaredOnto());
    }

    function landOnto() internal virtual override {
        landZerogLineThrough(declaredOnto());
    }

    /// @dev The bundle the script authors on live 0G at the onto: the record alone unless the suite says what else
    /// 0G lacks.
    function expectedZerogBundle() internal view virtual returns (SafeTx[] memory) {
        SafeTx[] memory txs = new SafeTx[](1);
        txs[0] = LibStoxMigrations.recordTx(declared());
        return txs;
    }

    function assertExpectedZerogBundle(SafeTx[] memory txs, SafeTx[] memory expected) internal pure {
        assertEq(txs.length, expected.length, "bundle length");
        for (uint256 i = 0; i < expected.length; i++) {
            assertEq(txs[i].to, expected[i].to, "to");
            assertEq(txs[i].value, expected[i].value, "value");
            assertEq(txs[i].data, expected[i].data, "data");
            assertEq(uint8(txs[i].operation), uint8(expected[i].operation), "operation");
        }
    }

    function testZerogBundleIsWhatZerogLacksThenTheRecord() external view {
        assertEq(block.chainid, LibSafeInvariants.ZEROG_CHAIN_ID, "on 0G");
        assertExpectedZerogBundle(sScript.callAuthorBundle(), expectedZerogBundle());
    }

    /// `run()`, as `run-script` dispatches it on 0G: the bundle through the Safe, the post-state, the reversibility
    /// proof, and the bundle as the artifact.
    function testZerogRunWritesItsBundle() external {
        SafeTx[] memory expected = expectedZerogBundle();
        IRunnableRecordScript script = IRunnableRecordScript(address(sScript));
        script.run();
        assertEq(LibStoxMigrations.head(), declaredId(), "recorded");
        (,, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(script.callArtifactPath()));
        assertExpectedZerogBundle(txs, expected);
    }

    /// The script refuses a 0G Safe off the policy threshold.
    function testZerogPreflightRefusesASafeOffPolicy() external {
        vm.mockCall(safeAddress(), abi.encodeCall(OwnerManager.getThreshold, ()), abi.encode(uint256(1)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeThresholdMismatch.selector,
                safeAddress(),
                LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD,
                1
            )
        );
        sScript.callPreflight();
    }
}
