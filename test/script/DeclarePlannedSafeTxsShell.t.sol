// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test, Vm} from "forge-std-1.17.0/src/Test.sol";
import {LibSafe} from "rain-deploy-0.1.61/src/lib/LibSafe.sol";

import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";

/// @title DeclarePlannedSafeTxsShellTest
/// @notice `script/declare-planned-safe-txs.sh` adds every summary's transactions to the declaration file in its
/// canonical form, in chain and nonce order, names a declaration it replaces at the same chain and nonce, and declares
/// nothing for a summary that is malformed or sends value, or a file that does not exist.
contract DeclarePlannedSafeTxsShellTest is Test {
    string internal constant ROOT = "out/test-declare-shell/";
    string internal constant EMPTY = '{"version":1,"transactions":[]}';
    string internal constant HASH_8 = "0xAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA";
    string internal constant HASH_9 = "0xBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB";
    string internal constant OTHER = "0x1111111111111111111111111111111111111111111111111111111111111111";

    /// Each test's own directory: forge runs the tests of a contract in parallel.
    string internal sDir;
    string internal sFile;
    string internal sSummary;

    function use(string memory name) internal {
        sDir = string.concat(ROOT, name, "/");
        if (vm.exists(sDir)) vm.removeDir(sDir, true);
        vm.createDir(sDir, true);
        sFile = string.concat(sDir, "planned-safe-txs.json");
        sSummary = string.concat(sDir, "summary.json");
    }

    function safe() internal pure returns (string memory) {
        return vm.toString(LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_ZEROG);
    }

    function multiSend() internal pure returns (string memory) {
        return vm.toString(LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY);
    }

    /// The 0G Safe's transactions at nonces 8 (a call to itself) and 9 (a MultiSendCallOnly delegate call), with
    /// addresses in lower case and hashes and data in upper case, as a summary may hold them.
    function summary(string memory values, string memory operations) internal {
        vm.writeFile(
            sSummary,
            string.concat(
                '{"chainId":16661,"safe":"',
                vm.toLowercase(safe()),
                '","partNonces":[8,9],"partTo":["',
                vm.toLowercase(safe()),
                '","',
                vm.toLowercase(multiSend()),
                '"],"partValue":',
                values,
                ',"partData":["0xABCD","0x8D80FF0A"],"partOperation":',
                operations,
                ',"partSafeTxHashes":["',
                HASH_8,
                '","',
                HASH_9,
                '"]}'
            )
        );
    }

    function summary(string memory values) internal {
        summary(values, "[0,1]");
    }

    /// A one-transaction summary of chain `chainId` at nonce 4, numbers as strings.
    function summaryAt(string memory path, uint256 chainId) internal {
        vm.writeFile(
            path,
            string.concat(
                '{"chainId":"',
                vm.toString(chainId),
                '","safe":"',
                vm.toLowercase(safe()),
                '","partNonces":["4"],"partTo":["',
                vm.toLowercase(safe()),
                '"],"partValue":["0"],"partData":["0x"],"partOperation":["0"],"partSafeTxHashes":["',
                HASH_8,
                '"]}'
            )
        );
    }

    /// A declared entry of the 0G Safe calling itself with no data.
    function entry(uint256 chainId, uint256 nonce, string memory hash) internal pure returns (string memory) {
        return string.concat(
            '{"chainId":',
            vm.toString(chainId),
            ',"safe":"',
            safe(),
            '","nonce":',
            vm.toString(nonce),
            ',"to":"',
            safe(),
            '","value":"0","data":"0x","operation":0,"safeTxHash":"',
            hash,
            '"}'
        );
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

    function declare() internal returns (Vm.FfiResult memory) {
        string[] memory args = new string[](2);
        args[0] = sFile;
        args[1] = sSummary;
        return run(args);
    }

    function at(uint256 i, string memory key) internal pure returns (string memory) {
        return string.concat(".transactions[", vm.toString(i), "]", key);
    }

    function assertRefused(Vm.FfiResult memory result, string memory message, string memory before) internal view {
        assertEq(result.exitCode, 1, message);
        assertTrue(vm.contains(string(result.stderr), message), string(result.stderr));
        assertEq(vm.readFile(sFile), before);
    }

    function testDeclaresEachTransactionInCanonicalForm() external {
        use("testDeclaresEachTransactionInCanonicalForm");
        // The entry on another chain stays; the one at chain 16661, nonce 8 is replaced and named.
        vm.writeFile(
            sFile, string.concat('{"version":1,"transactions":[', entry(1, 3, OTHER), ",", entry(16661, 8, OTHER), "]}")
        );
        summary("[0,0]");
        Vm.FfiResult memory result = declare();
        assertEq(result.exitCode, 0);
        assertEq(string(result.stdout), string.concat("replaced 16661 8 ", OTHER));

        string memory json = vm.readFile(sFile);
        assertEq(vm.parseJsonUint(json, ".version"), 1);
        assertFalse(vm.keyExistsJson(json, at(3, "")), "three entries");
        assertEq(vm.parseJsonUint(json, at(0, ".chainId")), 1, "the other chain's entry stays first");
        assertEq(vm.parseJsonString(json, at(0, ".safeTxHash")), OTHER);
        for (uint256 i = 1; i < 3; i++) {
            assertEq(vm.parseJsonUint(json, at(i, ".chainId")), 16661);
            assertEq(vm.parseJsonUint(json, at(i, ".nonce")), 7 + i);
            assertEq(vm.parseJsonString(json, at(i, ".safe")), safe());
            assertEq(vm.parseJsonUint(json, at(i, ".operation")), i - 1);
        }
        assertEq(vm.parseJsonString(json, at(1, ".to")), safe());
        assertEq(vm.parseJsonString(json, at(2, ".to")), multiSend());
        assertEq(vm.parseJsonString(json, at(1, ".data")), "0xabcd");
        assertEq(vm.parseJsonString(json, at(2, ".data")), "0x8d80ff0a");
        assertEq(vm.parseJsonString(json, at(1, ".safeTxHash")), vm.toLowercase(HASH_8));
        assertEq(vm.parseJsonString(json, at(2, ".safeTxHash")), vm.toLowercase(HASH_9));
    }

    /// `vm.parseJson*` reads a number and a numeric string alike, so the text is checked.
    function testWritesValueAsAStringAndNumbersAsNumbers() external {
        use("testWritesValueAsAStringAndNumbersAsNumbers");
        vm.writeFile(sFile, EMPTY);
        summary('["0","0"]', '["0","1"]');
        assertEq(declare().exitCode, 0);
        string memory json = vm.readFile(sFile);
        assertTrue(vm.contains(json, '"value": "0"'), json);
        assertFalse(vm.contains(json, '"value": 0'), json);
        assertTrue(vm.contains(json, '"operation": 1'), json);
        assertFalse(vm.contains(json, '"operation": "'), json);
        assertTrue(vm.contains(json, '"nonce": 9'), json);
    }

    function testDeclaringTwiceChangesNothing() external {
        use("testDeclaringTwiceChangesNothing");
        vm.writeFile(sFile, EMPTY);
        summary("[0,0]");
        assertEq(declare().exitCode, 0);
        string memory once = vm.readFile(sFile);
        Vm.FfiResult memory again = declare();
        assertEq(again.exitCode, 0);
        assertEq(string(again.stdout), "", "the same hash replaces nothing");
        assertEq(vm.readFile(sFile), once);
    }

    function testDeclaresEverySummaryAndKeepsChainAndNonceOrder() external {
        use("testDeclaresEverySummaryAndKeepsChainAndNonceOrder");
        // Nonce 8 on chain 1 stays beside nonce 8 on chain 16661, chain 999999 sorts after both, and the declared
        // nonce 10 on chain 16661 sorts after the new nonces 8 and 9.
        vm.writeFile(
            sFile,
            string.concat(
                '{"version":1,"transactions":[',
                entry(999999, 1, OTHER),
                ",",
                entry(16661, 10, OTHER),
                ",",
                entry(1, 8, OTHER),
                "]}"
            )
        );
        summary("[0,0]");
        string memory second = string.concat(sDir, "second.json");
        summaryAt(second, 8453);
        string[] memory args = new string[](3);
        args[0] = sFile;
        args[1] = sSummary;
        args[2] = second;
        assertEq(run(args).exitCode, 0);
        string memory json = vm.readFile(sFile);
        uint256[6] memory chains = [uint256(1), 8453, 16661, 16661, 16661, 999999];
        uint256[6] memory nonces = [uint256(8), 4, 8, 9, 10, 1];
        for (uint256 k = 0; k < 6; k++) {
            assertEq(vm.parseJsonUint(json, at(k, ".chainId")), chains[k]);
            assertEq(vm.parseJsonUint(json, at(k, ".nonce")), nonces[k]);
        }
        assertFalse(vm.keyExistsJson(json, at(6, "")));
        assertEq(vm.parseJsonString(json, at(0, ".safeTxHash")), OTHER);
        assertTrue(vm.contains(json, '"chainId": 8453'));
        assertTrue(vm.contains(json, '"nonce": 4'));
    }

    function testASecondSummaryThatFailsDeclaresNothing() external {
        use("testASecondSummaryThatFailsDeclaresNothing");
        vm.writeFile(sFile, EMPTY);
        summary("[0,0]");
        string memory bad = string.concat(sDir, "bad.json");
        vm.writeFile(bad, string.concat('{"chainId":1,"safe":"', safe(), '","partValue":[]}'));
        string[] memory args = new string[](3);
        args[0] = sFile;
        args[1] = sSummary;
        args[2] = bad;
        assertRefused(run(args), "no partNonces array", EMPTY);
    }

    function testRefusesAPartValueThatIsNotOneZeroPerTransaction() external {
        use("testRefusesAPartValueThatIsNotOneZeroPerTransaction");
        vm.writeFile(sFile, EMPTY);
        string[7] memory values = ["[]", '["0"]', '["0","0","0"]', '{"a":0,"b":0}', '"0"', "[0,1]", '["0","7"]'];
        for (uint256 k = 0; k < values.length; k++) {
            summary(values[k]);
            assertRefused(declare(), "not a zero value", EMPTY);
        }
    }

    function testUsage() external {
        use("testUsage");
        vm.writeFile(sFile, EMPTY);
        string[] memory args = new string[](1);
        args[0] = sFile;
        Vm.FfiResult memory result = run(args);
        assertEq(result.exitCode, 2);
        assertTrue(vm.contains(string(result.stderr), "usage"));
    }

    function testAMissingFileDeclaresNothing() external {
        use("testAMissingFileDeclaresNothing");
        summary("[0,0]");
        Vm.FfiResult memory result = declare();
        assertEq(result.exitCode, 1);
        assertTrue(vm.contains(string(result.stderr), "does not exist"));
        assertFalse(vm.exists(sFile));
    }

    function testLeavesNoTemporaryFiles() external {
        use("testLeavesNoTemporaryFiles");
        string memory tmp = string.concat(sDir, "tmp");
        vm.createDir(tmp, true);
        vm.writeFile(sFile, EMPTY);
        string[2] memory values = ["[0,0]", "[0,1]"];
        for (uint256 k = 0; k < values.length; k++) {
            summary(values[k]);
            string[] memory command = new string[](6);
            command[0] = "env";
            command[1] = string.concat("TMPDIR=", vm.projectRoot(), "/", tmp);
            command[2] = "bash";
            command[3] = "script/declare-planned-safe-txs.sh";
            command[4] = sFile;
            command[5] = sSummary;
            vm.tryFfi(command);
            assertEq(vm.readDir(tmp).length, 0, values[k]);
        }
    }
}
