// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test, Vm} from "forge-std-1.17.0/src/Test.sol";

import {ZerogOrchestratorRolesNotReady} from "../../script/20261123-execute-zerog-orchestrator-roles.s.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";

/// @title ProposePendingBundlesShellTest
/// @notice `script/safe-queue.sh` and `script/pending-bundles-summary.sh` against a stub Safe Queue Service and stub
/// chain reads: the queue is the Safe Queue Service's, refused when it is not one proposal per nonce from the Safe's
/// nonce or when the Transaction Service holds a proposal it does not, and the summary names each transaction and
/// where authoring stopped.
contract ProposePendingBundlesShellTest is Test {
    string internal constant ROOT = "out/test-propose-shell/";
    address internal constant SAFE = LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_ZEROG;
    bytes32 internal constant QUEUED = keccak256("queued at 8");
    bytes32 internal constant FIRST = keccak256("proposal at 9");
    bytes32 internal constant SECOND = keccak256("proposal at 10");

    function stub(string memory name) internal pure returns (string memory) {
        return string.concat(ROOT, name, "/stub");
    }

    function dir(string memory name) internal pure returns (string memory) {
        return string.concat(ROOT, name);
    }

    /// A queue page of the Safe Queue Service holding `nonces`, each with `hashes[i]`, as it answers them: a decimal
    /// string nonce, a null `data` for a call without data.
    function page(uint256[] memory nonces, bytes32[] memory hashes, bool more) internal pure returns (string memory) {
        string memory results = "";
        for (uint256 i = 0; i < nonces.length; i++) {
            results = string.concat(
                results,
                i == 0 ? "" : ",",
                '{"safe":"',
                vm.toString(SAFE),
                '","chainId":"16661","nonce":"',
                vm.toString(nonces[i]),
                '","to":"',
                vm.toString(QUEUED_TO),
                '","value":"0","data":null,"operation":0,"safeTxHash":"',
                vm.toString(hashes[i]),
                '"}'
            );
        }
        return string.concat(
            '{"count":',
            vm.toString(nonces.length),
            ',"next":',
            more ? '"https://queue.test/next"' : "null",
            ',"previous":null,"results":[',
            results,
            "]}"
        );
    }

    /// The queued address every stub transaction calls.
    address internal constant QUEUED_TO = 0x9641d764fc13c8B624c04430C7356C1C7C8102e2;

    /// A page of the Safe Transaction Service's multisig transactions holding `nonces`, each with `hashes[i]`, as it
    /// answers them: an integer nonce, a null `data` for a call without data.
    function txPage(uint256[] memory nonces, bytes32[] memory hashes, bool more) internal pure returns (string memory) {
        string memory results = "";
        for (uint256 i = 0; i < nonces.length; i++) {
            results = string.concat(
                results,
                i == 0 ? "" : ",",
                '{"safe":"',
                vm.toString(SAFE),
                '","to":"',
                vm.toString(QUEUED_TO),
                '","value":"0","data":null,"operation":0,"nonce":',
                vm.toString(nonces[i]),
                ',"safeTxHash":"',
                vm.toString(hashes[i]),
                '","isExecuted":false}'
            );
        }
        return string.concat(
            '{"count":',
            vm.toString(nonces.length),
            ',"next":',
            more ? '"https://tx.test/next"' : "null",
            ',"previous":null,"results":[',
            results,
            "]}"
        );
    }

    /// Both services' queues holding `nonces`, each with `hashes[i]`.
    function writeQueues(string memory name, uint256[] memory nonces, bytes32[] memory hashes, bool more) internal {
        vm.writeFile(string.concat(stub(name), "/queue.json"), page(nonces, hashes, more));
        vm.writeFile(string.concat(stub(name), "/tx-queue.json"), txPage(nonces, hashes, more));
    }

    function one(uint256 value) internal pure returns (uint256[] memory list) {
        list = new uint256[](1);
        list[0] = value;
    }

    function oneHash(bytes32 value) internal pure returns (bytes32[] memory list) {
        list = new bytes32[](1);
        list[0] = value;
    }

    /// A summary authored at nonce 8 over one queued transaction, with two transactions at 9 and 10, or none;
    /// stub reads that still hold.
    function prepare(string memory name, bool pending) internal {
        prepareStopped(name, pending, "", "");
    }

    /// `prepare`, with authoring stopped at `stoppedAt` for `stopReason` when `stoppedAt` is not empty.
    function prepareStopped(string memory name, bool pending, string memory stoppedAt, bytes memory stopReason)
        internal
    {
        if (vm.isDir(dir(name))) vm.removeDir(dir(name), true);
        vm.createDir(stub(name), true);
        string memory parts = pending
            ? string.concat(
                '"partNonces":[9,10],"partSafeTxHashes":["',
                vm.toString(FIRST),
                '","',
                vm.toString(SECOND),
                '"],"partTo":["0x9641d764fc13c8B624c04430C7356C1C7C8102e2","0xd708186f68D527B64c001398550627508205EE31"],',
                '"partValue":[0,0],"partData":["0x8d80ff0a","0xc8b0506e"],"partOperation":[1,0],"partGas":[1,2],',
                '"migrations":["script/20990101-a.s.sol","script/20990102-b.s.sol"],"migrationParts":[0,1]'
            )
            : string.concat(
                '"partNonces":[],"partSafeTxHashes":[],"partTo":[],"partValue":[],"partData":[],"partOperation":[],',
                '"partGas":[],"migrations":[],"migrationParts":[]'
            );
        parts = string.concat(
            parts, ',"txGasBudget":15099494,"stoppedAt":"', stoppedAt, '","stopReason":"', vm.toString(stopReason), '"'
        );
        vm.writeFile(
            string.concat(dir(name), "/summary.json"),
            string.concat(
                '{"chainId":16661,"safe":"',
                vm.toString(SAFE),
                '","liveNonce":8,"queueNonces":[8],"queueSafeTxHashes":["',
                vm.toString(QUEUED),
                '"],',
                parts,
                "}"
            )
        );
        vm.writeFile(string.concat(stub(name), "/chain-id"), "16661\n");
        vm.writeFile(string.concat(stub(name), "/nonce"), "8\n");
        writeQueues(name, one(8), oneHash(QUEUED), false);
        vm.writeFile(
            string.concat(stub(name), "/config.json"), '{"shortName":"0g","transactionService":"https://tx.test/"}'
        );
        vm.writeFile(
            string.concat(stub(name), "/tx-safe.json"), string.concat('{"address":"', vm.toString(SAFE), '","nonce":8}')
        );
    }

    /// The scripts' environment, with the stand-ins for curl and cast.
    function env(string memory name) internal pure returns (string[] memory command) {
        command = new string[](7);
        command[0] = "env";
        command[1] = "CURL=test/fixture/pending-bundles/curl.sh";
        command[2] = "CAST=test/fixture/pending-bundles/cast.sh";
        command[3] = string.concat("STUB_DIR=", stub(name));
        command[4] = "SAFE_API_URL=https://queue.test";
        command[5] = "SAFE_API_KEY=test-key";
        command[6] = "SAFE_CONFIG_URL=https://safe-config.test";
    }

    /// `SAFE_API_KEY` goes to the Safe Queue Service only: every request to it carries the key, and none to the Safe
    /// config service or the Transaction Service does.
    function testTheApiKeyGoesOnlyToTheQueueService() external {
        prepare("auth", false);
        Vm.FfiResult memory result = readQueue("auth");
        assertEq(result.exitCode, 0, string(result.stderr));
        string[] memory requests = vm.split(vm.readFile(string.concat(stub("auth"), "/requests.log")), "\n");
        uint256 toQueue = 0;
        uint256 elsewhere = 0;
        for (uint256 i = 0; i < requests.length; i++) {
            if (bytes(requests[i]).length == 0) continue;
            bool queueService = vm.contains(requests[i], " https://queue.test/");
            bool withKey = vm.contains(requests[i], " auth");
            assertEq(withKey, queueService, requests[i]);
            if (queueService) toQueue++;
            else elsewhere++;
        }
        assertGt(toQueue, 0, "requests to the Queue Service");
        assertGt(elsewhere, 0, "requests elsewhere");
    }

    /// A summary without a `partNonces` array is malformed, not one with nothing pending: the summary fails on it.
    function testASummaryWithoutPartNoncesFails() external {
        prepare("malformed", true);
        string memory path = string.concat(dir("malformed"), "/summary.json");
        vm.writeFile(path, vm.replace(vm.readFile(path), '"partNonces":[9,10],', ""));
        assertTrue(summarize("malformed", "zerog", dir("malformed")).exitCode != 0, "the summary fails");

        vm.writeFile(path, vm.replace(vm.readFile(path), '{"chainId"', '{"partNonces":null,"chainId"'));
        assertTrue(summarize("malformed", "zerog", dir("malformed")).exitCode != 0, "a null partNonces fails too");
    }

    function readQueue(string memory name) internal returns (Vm.FfiResult memory) {
        string[] memory base = env(name);
        string[] memory command = new string[](base.length + 5);
        for (uint256 i = 0; i < base.length; i++) {
            command[i] = base[i];
        }
        command[base.length] = "bash";
        command[base.length + 1] = "script/safe-queue.sh";
        command[base.length + 2] = "stub-rpc";
        command[base.length + 3] = vm.toString(SAFE);
        command[base.length + 4] = string.concat(dir(name), "/queue.json");
        return vm.tryFfi(command);
    }

    /// The queue is written from the Safe Queue Service in the format `rainix-static safe-queue` writes, byte for byte:
    /// an integer nonce, a null `data` as "0x", a null `to` as the zero address, the keys sorted, two-space indented.
    function testTheQueueIsWrittenAsRainixWritesIt() external {
        prepare("read", false);
        Vm.FfiResult memory result = readQueue("read");
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory expected = string.concat(
            '{\n  "data": [\n    "0x"\n  ],\n  "nonce": [\n    8\n  ],\n  "operation": [\n    0\n  ],\n',
            '  "safeTxHash": [\n    "',
            vm.toString(QUEUED),
            '"\n  ],\n  "to": [\n    "',
            vm.toString(QUEUED_TO),
            '"\n  ],\n  "value": [\n    "0"\n  ]\n}\n'
        );
        assertEq(vm.readFile(string.concat(dir("read"), "/queue.json")), expected, "rainix's bytes");
        assertTrue(
            vm.contains(
                string(result.stdout), string.concat("Safe ", vm.toString(SAFE), " on chain 16661 at nonce 8; queued:")
            ),
            string(result.stdout)
        );

        string memory queuePath = string.concat(stub("read"), "/queue.json");
        vm.writeFile(
            queuePath,
            vm.replace(vm.readFile(queuePath), string.concat('"to":"', vm.toString(QUEUED_TO), '"'), '"to":null')
        );
        result = readQueue("read");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertEq(
            vm.parseJsonAddressArray(vm.readFile(string.concat(dir("read"), "/queue.json")), ".to")[0],
            address(0),
            "a null to is the zero address"
        );
    }

    /// The Safe Queue Service is the queue the Safe web app reads: a proposal only it holds is queued and written. A
    /// proposal only the Transaction Service holds is refused, and so is a Queue Service that answers with an error or
    /// without its results; nothing is written then.
    function testTheQueueServiceIsTheQueue() external {
        prepare("source", false);
        string memory queuePath = string.concat(stub("source"), "/queue.json");
        string memory txQueuePath = string.concat(stub("source"), "/tx-queue.json");
        string memory out = string.concat(dir("source"), "/queue.json");

        vm.writeFile(txQueuePath, txPage(new uint256[](0), new bytes32[](0), false));
        Vm.FfiResult memory result = readQueue("source");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertEq(vm.parseJsonBytes32Array(vm.readFile(out), ".safeTxHash")[0], QUEUED, "the Queue Service's proposal");
        vm.removeFile(out);

        vm.writeFile(txQueuePath, txPage(one(8), oneHash(FIRST), false));
        result = readQueue("source");
        assertRefused(result, "the Safe Transaction Service lists");
        assertTrue(vm.contains(string(result.stderr), vm.toString(FIRST)), string(result.stderr));
        assertFalse(vm.exists(out), "nothing written for another hash at 8");

        vm.writeFile(queuePath, page(new uint256[](0), new bytes32[](0), false));
        vm.writeFile(txQueuePath, txPage(one(8), oneHash(QUEUED), false));
        assertRefused(readQueue("source"), "the Safe Transaction Service lists");
        assertFalse(vm.exists(out), "nothing written for an empty Queue Service");

        vm.writeFile(queuePath, page(one(8), oneHash(QUEUED), false));
        vm.writeFile(string.concat(stub("source"), "/queue-status"), "503");
        assertRefused(readQueue("source"), "HTTP 503");
        assertFalse(vm.exists(out), "nothing written on an error");

        vm.removeFile(string.concat(stub("source"), "/queue-status"));
        vm.writeFile(queuePath, '{"detail":"unavailable"}');
        assertRefused(readQueue("source"), "has no results");
        assertFalse(vm.exists(out), "nothing written without results");
    }

    /// A Transaction Service whose nonce for the Safe is not the chain's has not caught up, and is refused.
    function testALaggingTransactionServiceIsRefused() external {
        prepare("lag", false);
        vm.writeFile(
            string.concat(stub("lag"), "/tx-safe.json"),
            string.concat('{"address":"', vm.toString(SAFE), '","nonce":7}')
        );
        Vm.FfiResult memory result = readQueue("lag");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "reports nonce 7"), string(result.stderr));
    }

    /// Two proposals at one nonce, a gap, a queue that does not start at the Safe's nonce, a second page, a count
    /// that is not the page's results, and results for another chain or Safe are refused, each saying so; two
    /// proposals at one nonce with how to clear them.
    function testAnAmbiguousQueueIsRefused() external {
        prepare("ambiguous", false);
        uint256[] memory nonces = new uint256[](2);
        bytes32[] memory hashes = new bytes32[](2);
        hashes[0] = QUEUED;
        hashes[1] = FIRST;

        nonces[0] = 8;
        nonces[1] = 8;
        writeQueues("ambiguous", nonces, hashes, false);
        Vm.FfiResult memory twoAtOne = readQueue("ambiguous");
        assertRefused(twoAtOne, "two proposals at one nonce");
        assertRefused(twoAtOne, "Its proposer deletes one, or the owners execute one, then rerun");

        nonces[1] = 10;
        writeQueues("ambiguous", nonces, hashes, false);
        assertRefused(readQueue("ambiguous"), "is not one proposal per nonce from the Safe nonce 8, without a gap");

        writeQueues("ambiguous", one(9), oneHash(FIRST), false);
        assertRefused(readQueue("ambiguous"), "[9] is not one proposal per nonce from the Safe nonce 8");

        writeQueues("ambiguous", one(8), oneHash(QUEUED), true);
        assertRefused(readQueue("ambiguous"), "the queue does not fit in one page");

        string memory queuePath = string.concat(stub("ambiguous"), "/queue.json");
        writeQueues("ambiguous", one(8), oneHash(QUEUED), false);
        vm.writeFile(queuePath, vm.replace(vm.readFile(queuePath), '"count":1', '"count":2'));
        assertRefused(readQueue("ambiguous"), "the queue does not fit in one page");

        writeQueues("ambiguous", one(8), oneHash(QUEUED), false);
        vm.writeFile(queuePath, vm.replace(vm.readFile(queuePath), '"chainId":"16661"', '"chainId":"1"'));
        assertRefused(readQueue("ambiguous"), "the Queue Service answered for another Safe or chain");

        writeQueues("ambiguous", one(8), oneHash(QUEUED), false);
        vm.writeFile(
            queuePath,
            vm.replace(vm.readFile(queuePath), vm.toString(SAFE), "0x000000000000000000000000000000000000bEEF")
        );
        assertRefused(readQueue("ambiguous"), "the Queue Service answered for another Safe or chain");
    }

    /// A queued transaction that sets `safeTxGas`, `baseGas`, `gasPrice`, `gasToken` or `refundReceiver` is refused,
    /// naming its nonce: the queue is replayed with those at zero. Zero, or the zero address, is accepted.
    function testAQueuedTransactionWithGasFieldsIsRefused() external {
        prepare("gas-fields", false);
        string memory queuePath = string.concat(stub("gas-fields"), "/queue.json");
        string memory plain = page(one(8), oneHash(QUEUED), false);
        string[5] memory fields = [
            '"safeTxGas":"50000",',
            '"baseGas":"1",',
            '"gasPrice":"1",',
            '"gasToken":"0x000000000000000000000000000000000000bEEF",',
            '"refundReceiver":"0x000000000000000000000000000000000000bEEF",'
        ];
        for (uint256 i = 0; i < fields.length; i++) {
            vm.writeFile(queuePath, vm.replace(plain, '"operation":0,', string.concat('"operation":0,', fields[i])));
            assertRefused(readQueue("gas-fields"), "the queued transaction at nonce 8 sets");
        }
        vm.writeFile(
            queuePath,
            vm.replace(
                plain,
                '"operation":0,',
                '"operation":0,"safeTxGas":"0","baseGas":"0","gasPrice":"0","gasToken":"0x0000000000000000000000000000000000000000","refundReceiver":null,'
            )
        );
        Vm.FfiResult memory result = readQueue("gas-fields");
        assertEq(result.exitCode, 0, string(result.stderr));
    }

    /// `readQueue` with `SAFE_API_KEY` empty.
    function readQueueWithoutKey(string memory name) internal returns (Vm.FfiResult memory) {
        string[] memory base = env(name);
        base[5] = "SAFE_API_KEY=";
        string[] memory command = new string[](base.length + 5);
        for (uint256 j = 0; j < base.length; j++) {
            command[j] = base[j];
        }
        command[base.length] = "bash";
        command[base.length + 1] = "script/safe-queue.sh";
        command[base.length + 2] = "stub-rpc";
        command[base.length + 3] = vm.toString(SAFE);
        command[base.length + 4] = string.concat(dir(name), "/queue.json");
        return vm.tryFfi(command);
    }

    /// A read without `SAFE_API_KEY` that the service refuses or rate-limits says so, so that a dry run shows
    /// whether keyless reads work from where it runs, and names the key for a run by hand and the secret for CI.
    function testARefusedKeylessReadSaysSo() external {
        prepare("keyless", false);
        string[2] memory statuses = ["401", "429"];
        for (uint256 i = 0; i < statuses.length; i++) {
            vm.writeFile(string.concat(stub("keyless"), "/queue-status"), statuses[i]);
            Vm.FfiResult memory result = readQueueWithoutKey("keyless");
            assertRefused(result, "Keyless read refused or rate-limited");
            assertTrue(
                vm.contains(
                    string(result.stderr), "SAFE_API_KEY by hand, the repository secret SAFE_API_READ_KEY in CI."
                ),
                string(result.stderr)
            );
        }
    }

    /// Only the Queue Service takes `SAFE_API_KEY`, so only its refusal suggests one: the Safe config service and the
    /// Transaction Service, always read without it, say which of them refused, and so does a Queue Service that
    /// refuses a read with the key.
    function testOnlyTheQueueServiceSuggestsAKey() external {
        prepare("which", false);
        string[2] memory files = ["config-status", "tx-status"];
        string[2] memory services = ["the Safe config service", "the Safe Transaction Service"];
        for (uint256 i = 0; i < files.length; i++) {
            vm.writeFile(string.concat(stub("which"), "/", files[i]), "429");
            Vm.FfiResult memory result = readQueueWithoutKey("which");
            assertRefused(result, string.concat("refused or rate-limited by ", services[i]));
            assertFalse(vm.contains(string(result.stderr), "SAFE_API_KEY"), string(result.stderr));
            vm.removeFile(string.concat(stub("which"), "/", files[i]));
        }
        vm.writeFile(string.concat(stub("which"), "/queue-status"), "429");
        Vm.FfiResult memory keyed = readQueue("which");
        assertRefused(keyed, "refused or rate-limited by the Safe Queue Service");
        assertFalse(vm.contains(string(keyed.stderr), "SAFE_API_KEY"), string(keyed.stderr));
    }

    function assertRefused(Vm.FfiResult memory result, string memory message) internal pure {
        assertTrue(result.exitCode != 0, string(result.stderr));
        assertTrue(vm.contains(string(result.stderr), message), string(result.stderr));
    }

    function summarize(string memory name, string memory first, string memory second)
        internal
        returns (Vm.FfiResult memory)
    {
        string[] memory base = env(name);
        string[] memory command = new string[](base.length + 5);
        for (uint256 i = 0; i < base.length; i++) {
            command[i] = base[i];
        }
        command[base.length] = "bash";
        command[base.length + 1] = "script/pending-bundles-summary.sh";
        command[base.length + 2] = first;
        command[base.length + 3] = second;
        command[base.length + 4] = "Authored";
        return vm.tryFfi(command);
    }

    function stopLine(string memory name) internal returns (Vm.FfiResult memory) {
        string[] memory base = env(name);
        string[] memory command = new string[](base.length + 4);
        for (uint256 i = 0; i < base.length; i++) {
            command[i] = base[i];
        }
        command[base.length] = "bash";
        command[base.length + 1] = "script/pending-bundles-summary.sh";
        command[base.length + 2] = "--stop-line";
        command[base.length + 3] = dir(name);
        return vm.tryFfi(command);
    }

    /// Authoring that stopped at the first pending script is reported as stopped, with the script and its decoded
    /// error, never as nothing pending.
    function testAStopAtTheFirstScriptIsReportedAsStopped() external {
        string memory script = "script/20261123-execute-zerog-orchestrator-roles.s.sol";
        bytes memory reason = abi.encodeWithSelector(ZerogOrchestratorRolesNotReady.selector, FIRST, true, false);
        prepareStopped("stopped", false, script, reason);
        string memory expected = string.concat(
            "Stopped at `", script, "`: ZerogOrchestratorRolesNotReady(", vm.toString(FIRST), ", true, false)"
        );

        Vm.FfiResult memory result = summarize("stopped", "zerog", dir("stopped"));
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory out = string(result.stdout);
        assertTrue(vm.contains(out, expected), out);
        assertFalse(vm.contains(out, "Nothing pending"), out);

        result = stopLine("stopped");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertTrue(vm.contains(string(result.stdout), expected), string(result.stdout));
    }

    /// Authoring that stopped after proposals lists them and names where it stopped; with nothing pending and no
    /// stop, the summary says nothing is pending and the stop line is empty.
    function testTheSummaryNamesWhereAuthoringStopped() external {
        prepareStopped("partial", true, "script/20990103-c.s.sol", abi.encodeWithSelector(bytes4(0x12345678)));
        Vm.FfiResult memory result = summarize("partial", "zerog", dir("partial"));
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory out = string(result.stdout);
        assertTrue(vm.contains(out, vm.toString(FIRST)), out);
        assertTrue(vm.contains(out, "Stopped at `script/20990103-c.s.sol`: 0x12345678"), out);

        prepare("pending-none", false);
        result = summarize("pending-none", "zerog", dir("pending-none"));
        assertTrue(vm.contains(string(result.stdout), "Nothing pending"), string(result.stdout));
        result = stopLine("pending-none");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertEq(result.stdout.length, 0, string(result.stdout));
    }

    /// The summary names the commit the run was on and, with it, the commands that check the transactions before
    /// signing and the warning against `run-script` while they are queued; without a commit it has neither.
    function testTheSummaryShowsTheCommit() external {
        prepare("commit", true);
        Vm.FfiResult memory result = summarize("commit", "zerog", dir("commit"));
        assertEq(result.exitCode, 0, string(result.stderr));
        assertFalse(vm.contains(string(result.stdout), "Commit:"), string(result.stdout));
        assertFalse(vm.contains(string(result.stdout), "verify(string)"), string(result.stdout));

        string memory path = string.concat(dir("commit"), "/summary.json");
        string memory commit = "0123456789abcdef0123456789abcdef01234567";
        vm.writeFile(
            path, vm.replace(vm.readFile(path), '{"chainId"', string.concat('{"commit":"', commit, '","chainId"'))
        );
        result = summarize("commit", "zerog", dir("commit"));
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory out = string(result.stdout);
        assertTrue(vm.contains(out, string.concat("Commit: `", commit, "`.")), out);
        string memory steps = string.concat(
            "Before the first of these executes, check every one of them, from a clone of this repo:\n\n",
            "1. `git checkout ",
            commit,
            "`\n",
            "2. `unzip -o pending-bundles-zerog.zip -d out/pending-bundles` (the run's artifact)\n",
            "3. `script/safe-queue.sh zerog ",
            vm.toString(SAFE),
            " out/safe-queue.json`\n",
            "4. `SAFE_QUEUE=out/safe-queue.json forge script script/ProposePendingBundles.sol --rpc-url zerog",
            " --sig 'verify(string)' out/pending-bundles/16661`\n",
            "5. Compare the device only with the `SIGN THIS` lines it logs.\n\n",
            "A local `run()` rewrites `out/pending-bundles/16661`: unzip again after one. Do not use `run-script` on",
            " this chain while these are queued: it reads the queue from another Safe service and can author a",
            " migration again."
        );
        assertTrue(vm.contains(out, steps), out);
    }
}
