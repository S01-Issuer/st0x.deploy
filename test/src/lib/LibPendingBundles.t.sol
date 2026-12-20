// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {MIGRATION_HEAD_GENESIS} from "rain-deploy-0.1.62/src/interface/IMigrationRegistryV5.sol";
import {SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";

import {ScriptDeclaration} from "../../../src/interface/IStoxScript.sol";
import {
    HeadNotDeclared,
    LibPendingBundles,
    PendingHistoryMigration,
    Touched
} from "../../../src/lib/LibPendingBundles.sol";

/// @title LibPendingBundlesTest
/// @notice The pending migrations follow the line from its head, the bundles concatenate in order, and the gas
/// estimate and budget follow their rules.
contract LibPendingBundlesTest is Test {
    function externalPendingAfter(ScriptDeclaration[] memory declared, bytes32 head)
        external
        pure
        returns (uint256[] memory)
    {
        return LibPendingBundles.pendingAfter(declared, head);
    }

    /// A line declared out of order: c onto b, a onto genesis, b onto a.
    function line() internal pure returns (ScriptDeclaration[] memory declared) {
        declared = new ScriptDeclaration[](3);
        declared[0] = ScriptDeclaration({id: "c", onto: "b", history: false});
        declared[1] = ScriptDeclaration({id: "a", onto: MIGRATION_HEAD_GENESIS, history: true});
        declared[2] = ScriptDeclaration({id: "b", onto: "a", history: false});
    }

    /// From genesis, a recorded migration and the last one, the pending migrations are the rest of the line in order.
    function testPendingFollowsTheLineFromItsHead() external pure {
        ScriptDeclaration[] memory declared = line();
        uint256[] memory afterA = LibPendingBundles.pendingAfter(declared, "a");
        assertEq(afterA.length, 2, "b and c");
        assertEq(afterA[0], 2, "b first");
        assertEq(afterA[1], 0, "then c");
        assertEq(LibPendingBundles.pendingAfter(declared, "b").length, 1, "c");
        assertEq(LibPendingBundles.pendingAfter(declared, "c").length, 0, "nothing after the last");
    }

    /// A head nobody declares, and a pending history-only migration, are refused.
    function testPendingRefusesAnUndeclaredHeadAndHistory() external {
        bytes32 undeclared = "z";
        bytes32 history = "a";
        vm.expectRevert(abi.encodeWithSelector(HeadNotDeclared.selector, undeclared));
        this.externalPendingAfter(line(), undeclared);
        vm.expectRevert(abi.encodeWithSelector(PendingHistoryMigration.selector, history));
        this.externalPendingAfter(line(), MIGRATION_HEAD_GENESIS);
    }

    function bundle() internal pure returns (SafeTx[] memory txs) {
        txs = new SafeTx[](3);
        txs[0] = SafeTx({to: address(0xA), value: 0, data: hex"c8b0506e0102", operation: Enum.Operation.Call});
        txs[1] = SafeTx({to: address(0xB), value: 7, data: "", operation: Enum.Operation.Call});
        txs[2] = SafeTx({to: address(0xC), value: 0, data: new bytes(70), operation: Enum.Operation.Call});
    }

    /// The bundles concatenate in order.
    function testConcatKeepsTheOrder() external pure {
        SafeTx[][] memory bundles = new SafeTx[][](3);
        bundles[0] = bundle();
        bundles[1] = new SafeTx[](1);
        bundles[1][0] = SafeTx({to: address(0xE), value: 0, data: "", operation: Enum.Operation.Call});
        bundles[2] = bundle();
        SafeTx[] memory joined = LibPendingBundles.concat(bundles, 1, 3);
        assertEq(joined.length, 4, "one and three");
        assertEq(joined[0].to, address(0xE), "the second bundle first");
        assertEq(joined[3].to, address(0xC), "the third bundle last");
    }

    /// The estimate charges every access cold, every slot an earlier execution left dirty its first write on chain
    /// over a dirty write on the fork, every signature as ECDSA, and the calldata at the greater of its cost and its
    /// EIP-7623 floor.
    function testTheEstimateIsAnUpperBound() external pure {
        assertEq(
            LibPendingBundles.txGasEstimate(
                1_000_000, 1_000, Touched({accounts: 10, slots: 100, slotsSetFromZero: 4, slotsReset: 5}), 3
            ),
            21_000 + 16_000 + 1_000_000 + 25_000 + 210_000 + 4 * 19_900 + 5 * 2_800 + 18_000,
            "execution dominates"
        );
        assertEq(
            LibPendingBundles.txGasEstimate(0, 100_000, Touched(0, 0, 0, 0), 0),
            21_000 + 4_000_000,
            "the floor dominates"
        );
    }

    /// The data limit is half of what the Safe Queue Service takes for a proposal's `data`: 262,146 hex characters,
    /// "0x" and two per byte.
    function testTheDataLimitIsHalfWhatTheQueueServiceTakes() external pure {
        assertEq(LibPendingBundles.TX_DATA_LIMIT, (262_146 - 2) / 2 / 2, "64 KiB");
    }

    /// A custom error is a refusal; empty or short revert data, a reason string, a Panic or a failed cheatcode is not.
    function testOnlyACustomErrorIsARefusal() external pure {
        assertTrue(LibPendingBundles.isCustomError(abi.encodeWithSignature("Refused()")), "a custom error");
        assertTrue(LibPendingBundles.isCustomError(abi.encodeWithSignature("Refused(uint256)", 1)), "with arguments");
        assertFalse(LibPendingBundles.isCustomError(""), "no data");
        assertFalse(LibPendingBundles.isCustomError(hex"123456"), "short of a selector");
        assertFalse(LibPendingBundles.isCustomError(abi.encodeWithSignature("Error(string)", "no")), "a string");
        assertFalse(LibPendingBundles.isCustomError(abi.encodeWithSignature("Panic(uint256)", 0x11)), "a Panic");
        assertFalse(
            LibPendingBundles.isCustomError(abi.encodeWithSignature("CheatcodeError(string)", "no")), "a cheatcode"
        );
    }
}
