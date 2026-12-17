// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test, Vm} from "forge-std-1.17.0/src/Test.sol";

/// @title DeclarePlannedSafeTxsShellTest
/// @notice `script/declare-planned-safe-txs.sh` adds a summary's transactions to the declaration file in its canonical
/// form, replaces a declaration at the same chain and nonce, keeps the others, and declares nothing for a summary
/// that sends value or a file that does not exist.
contract DeclarePlannedSafeTxsShellTest is Test {
    string internal constant ROOT = "out/test-declare-shell/";

    /// The 0G token-owner Safe and MultiSendCallOnly v1.4.1, written in lower case as a summary may hold them.
    string internal constant SAFE = "0x3840aedaec8e82f79d8f6a8f6adca271e13e0329";
    string internal constant MULTI_SEND = "0x9641d764fc13c8b624c04430c7356c1c7c8102e2";
    string internal constant HASH_8 = "0xAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA";
    string internal constant HASH_9 = "0xBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB";

    /// Each test's own directory: forge runs the tests of a contract in parallel.
    string internal sDir;
    string internal sFile;
    string internal sSummary;

    function use(string memory name) internal {
        sDir = string.concat(ROOT, name, "/");
        vm.createDir(sDir, true);
        sFile = string.concat(sDir, "planned-safe-txs.json");
        sSummary = string.concat(sDir, "summary.json");
    }

    function summary(string memory values) internal {
        vm.writeFile(
            sSummary,
            string.concat(
                '{"chainId":16661,"safe":"',
                SAFE,
                '","partNonces":[8,9],"partTo":["',
                SAFE,
                '","',
                MULTI_SEND,
                '"],"partValue":',
                values,
                ',"partData":["0xABCD","0x8D80FF0A"],"partOperation":[0,1],"partSafeTxHashes":["',
                HASH_8,
                '","',
                HASH_9,
                '"]}'
            )
        );
    }

    function declare() internal returns (Vm.FfiResult memory) {
        string[] memory command = new string[](4);
        command[0] = "bash";
        command[1] = "script/declare-planned-safe-txs.sh";
        command[2] = sFile;
        command[3] = sSummary;
        return vm.tryFfi(command);
    }

    function at(uint256 i, string memory key) internal pure returns (string memory) {
        return string.concat(".transactions[", vm.toString(i), "]", key);
    }

    function testDeclaresEachTransactionInCanonicalForm() external {
        use("testDeclaresEachTransactionInCanonicalForm");
        // An entry on another chain stays; the one at chain 16661, nonce 8 is replaced.
        vm.writeFile(
            sFile,
            string.concat(
                '{"version":1,"transactions":[',
                '{"chainId":1,"safe":"0x3840aeDaEc8e82f79d8F6a8F6ADCa271E13E0329","nonce":3,"to":"0x3840aeDaEc8e82f79d8F6a8F6ADCa271E13E0329","value":"0","data":"0x","operation":0,"safeTxHash":"0x1111111111111111111111111111111111111111111111111111111111111111"},',
                '{"chainId":16661,"safe":"0x3840aeDaEc8e82f79d8F6a8F6ADCa271E13E0329","nonce":8,"to":"0x3840aeDaEc8e82f79d8F6a8F6ADCa271E13E0329","value":"0","data":"0x","operation":0,"safeTxHash":"0x2222222222222222222222222222222222222222222222222222222222222222"}',
                "]}"
            )
        );
        summary("[0,0]");
        assertEq(declare().exitCode, 0);

        string memory json = vm.readFile(sFile);
        assertEq(vm.parseJsonUint(json, ".version"), 1);
        assertFalse(vm.keyExistsJson(json, at(3, "")), "three entries");
        assertEq(vm.parseJsonUint(json, at(0, ".chainId")), 1, "the other chain's entry stays first");
        assertEq(
            vm.parseJsonString(json, at(0, ".safeTxHash")),
            "0x1111111111111111111111111111111111111111111111111111111111111111"
        );
        for (uint256 i = 1; i < 3; i++) {
            assertEq(vm.parseJsonUint(json, at(i, ".chainId")), 16661);
            assertEq(vm.parseJsonUint(json, at(i, ".nonce")), 7 + i);
            assertEq(vm.parseJsonString(json, at(i, ".safe")), "0x3840aeDaEc8e82f79d8F6a8F6ADCa271E13E0329");
            assertEq(vm.parseJsonString(json, at(i, ".value")), "0");
            assertEq(vm.parseJsonUint(json, at(i, ".operation")), i - 1);
        }
        assertEq(vm.parseJsonString(json, at(1, ".to")), "0x3840aeDaEc8e82f79d8F6a8F6ADCa271E13E0329");
        assertEq(vm.parseJsonString(json, at(2, ".to")), "0x9641d764fc13c8B624c04430C7356C1C7C8102e2");
        assertEq(vm.parseJsonString(json, at(1, ".data")), "0xabcd");
        assertEq(vm.parseJsonString(json, at(2, ".data")), "0x8d80ff0a");
        assertEq(vm.parseJsonString(json, at(1, ".safeTxHash")), vm.toLowercase(HASH_8));
        assertEq(vm.parseJsonString(json, at(2, ".safeTxHash")), vm.toLowercase(HASH_9));
        // Numbers stay JSON numbers and `value` a string.
        assertTrue(vm.contains(json, '"nonce": 9'));
        assertTrue(vm.contains(json, '"value": "0"'));
    }

    function testDeclaringTwiceChangesNothing() external {
        use("testDeclaringTwiceChangesNothing");
        vm.writeFile(sFile, '{"version":1,"transactions":[]}');
        summary("[0,0]");
        assertEq(declare().exitCode, 0);
        string memory once = vm.readFile(sFile);
        assertEq(declare().exitCode, 0);
        assertEq(vm.readFile(sFile), once);
    }

    function testATransactionWithValueDeclaresNothing() external {
        use("testATransactionWithValueDeclaresNothing");
        vm.writeFile(sFile, '{"version":1,"transactions":[]}');
        summary("[0,1]");
        Vm.FfiResult memory result = declare();
        assertEq(result.exitCode, 1);
        assertTrue(vm.contains(string(result.stderr), "not a zero value"));
        assertEq(vm.readFile(sFile), '{"version":1,"transactions":[]}');
    }

    function testAMissingFileDeclaresNothing() external {
        use("testAMissingFileDeclaresNothing");
        if (vm.exists(sFile)) vm.removeFile(sFile);
        summary("[0,0]");
        Vm.FfiResult memory result = declare();
        assertEq(result.exitCode, 1);
        assertTrue(vm.contains(string(result.stderr), "does not exist"));
        assertFalse(vm.exists(sFile));
    }

    function run(string[] memory args) internal returns (Vm.FfiResult memory) {
        string[] memory command = new string[](2 + args.length);
        command[0] = "bash";
        command[1] = "script/declare-planned-safe-txs.sh";
        for (uint256 k = 0; k < args.length; k++) {
            command[2 + k] = args[k];
        }
        return vm.tryFfi(command);
    }

    function testDeclaresEverySummaryAndKeepsChainAndNonceOrder() external {
        use("testDeclaresEverySummaryAndKeepsChainAndNonceOrder");
        // Nonce 8 on chain 1 stays beside nonce 8 on chain 16661, and chain 999999 sorts after both.
        vm.writeFile(
            sFile,
            string.concat(
                '{"version":1,"transactions":[',
                '{"chainId":999999,"safe":"0x3840aeDaEc8e82f79d8F6a8F6ADCa271E13E0329","nonce":1,"to":"0x3840aeDaEc8e82f79d8F6a8F6ADCa271E13E0329","value":"0","data":"0x","operation":0,"safeTxHash":"0x3333333333333333333333333333333333333333333333333333333333333333"},',
                '{"chainId":1,"safe":"0x3840aeDaEc8e82f79d8F6a8F6ADCa271E13E0329","nonce":8,"to":"0x3840aeDaEc8e82f79d8F6a8F6ADCa271E13E0329","value":"0","data":"0x","operation":0,"safeTxHash":"0x1111111111111111111111111111111111111111111111111111111111111111"}',
                "]}"
            )
        );
        summary("[0,0]");
        string memory second = string.concat(sDir, "second.json");
        vm.writeFile(
            second,
            string.concat(
                '{"chainId":"8453","safe":"',
                SAFE,
                '","partNonces":["4"],"partTo":["',
                SAFE,
                '"],"partValue":["0"],"partData":["0x"],"partOperation":[0],"partSafeTxHashes":["',
                HASH_8,
                '"]}'
            )
        );
        string[] memory args = new string[](3);
        args[0] = sFile;
        args[1] = sSummary;
        args[2] = second;
        assertEq(run(args).exitCode, 0);
        string memory json = vm.readFile(sFile);
        uint256[5] memory chains = [uint256(1), 8453, 16661, 16661, 999999];
        uint256[5] memory nonces = [uint256(8), 4, 8, 9, 1];
        for (uint256 k = 0; k < 5; k++) {
            assertEq(vm.parseJsonUint(json, at(k, ".chainId")), chains[k]);
            assertEq(vm.parseJsonUint(json, at(k, ".nonce")), nonces[k]);
        }
        assertFalse(vm.keyExistsJson(json, at(5, "")));
        assertEq(
            vm.parseJsonString(json, at(0, ".safeTxHash")),
            "0x1111111111111111111111111111111111111111111111111111111111111111"
        );
        // The new entries carry `value` as the string "0", and the summary's string numbers as JSON numbers.
        assertTrue(vm.contains(json, '"chainId": 8453'));
        assertTrue(vm.contains(json, '"nonce": 4'));
        for (uint256 k = 1; k < 4; k++) {
            assertEq(vm.parseJsonString(json, at(k, ".value")), "0");
        }
    }

    function testASecondSummaryThatFailsDeclaresNothing() external {
        use("testASecondSummaryThatFailsDeclaresNothing");
        vm.writeFile(sFile, '{"version":1,"transactions":[]}');
        summary("[0,0]");
        string memory bad = string.concat(sDir, "bad.json");
        vm.writeFile(bad, '{"chainId":1,"safe":"0x3840aedaec8e82f79d8f6a8f6adca271e13e0329","partValue":[]}');
        string[] memory args = new string[](3);
        args[0] = sFile;
        args[1] = sSummary;
        args[2] = bad;
        assertTrue(run(args).exitCode != 0);
        assertEq(vm.readFile(sFile), '{"version":1,"transactions":[]}');
    }

    function testRefusesMalformedInput() external {
        use("testRefusesMalformedInput");
        vm.writeFile(sFile, '{"version":1,"transactions":[]}');
        string[] memory one = new string[](1);
        one[0] = sFile;
        Vm.FfiResult memory result = run(one);
        assertEq(result.exitCode, 2);
        assertTrue(vm.contains(string(result.stderr), "usage"));

        // partValue not one value per transaction, and a non-zero string value.
        string[2] memory values = ['"0"', '["0","7"]'];
        for (uint256 k = 0; k < values.length; k++) {
            summary(values[k]);
            string[] memory args = new string[](2);
            args[0] = sFile;
            args[1] = sSummary;
            assertTrue(run(args).exitCode != 0, values[k]);
            assertEq(vm.readFile(sFile), '{"version":1,"transactions":[]}');
        }
    }
}
