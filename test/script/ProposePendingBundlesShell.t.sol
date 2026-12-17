// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test, Vm} from "forge-std-1.17.0/src/Test.sol";

import {ZerogOrchestratorRolesNotReady} from "../../script/20261123-execute-zerog-orchestrator-roles.s.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";

/// @title ProposePendingBundlesShellTest
/// @notice `script/propose-pending-bundles.sh` and `script/safe-queue.sh` against a stub Safe Queue Service and stub
/// chain reads, with a throwaway proposer key: proposals go out in nonce order, signed over their hash by the
/// proposer, only while the nonce, queue and delegation hold, and stop at the first the service refuses;
/// the queue is the Safe Queue Service's, refused when it is not one proposal per nonce from the Safe's nonce or when
/// the Transaction Service holds a proposal it does not.
contract ProposePendingBundlesShellTest is Test {
    string internal constant ROOT = "out/test-propose-shell/";
    address internal constant SAFE = LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_ZEROG;
    bytes32 internal constant QUEUED = keccak256("queued at 8");
    bytes32 internal constant FIRST = keccak256("proposal at 9");
    bytes32 internal constant SECOND = keccak256("proposal at 10");

    Vm.Wallet internal sProposer;
    /// `GITHUB_ACTIONS` in the scripts' environment, empty outside a workflow run.
    string internal sGithubActions;
    /// `PROPOSAL_ORIGIN_URL` in the scripts' environment, empty for none.
    string internal sOriginUrl;

    function setUp() public {
        sProposer = vm.createWallet("proposer");
    }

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

    function delegation(address safe, string memory chainId) internal view returns (string memory) {
        return string.concat(
            '{"count":1,"next":null,"previous":null,"results":[{"safe":"',
            vm.toString(safe),
            '","chainId":',
            chainId,
            ',"delegate":"',
            vm.toString(sProposer.addr),
            '","delegator":"0x000000000000000000000000000000000000dEaD"}]}'
        );
    }

    /// A summary authored at nonce 8 over one queued transaction, proposing two transactions at 9 and 10, or none;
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
        if (pending) {
            vm.writeFile(string.concat(dir(name), "/part-0.json"), '{"transactions":["first"]}');
            vm.writeFile(string.concat(dir(name), "/part-1.json"), '{"transactions":["second"]}');
        }
        vm.writeFile(string.concat(stub(name), "/chain-id"), "16661\n");
        vm.writeFile(string.concat(stub(name), "/nonce"), "8\n");
        writeQueues(name, one(8), oneHash(QUEUED), false);
        vm.writeFile(
            string.concat(stub(name), "/config.json"), '{"shortName":"0g","transactionService":"https://tx.test/"}'
        );
        vm.writeFile(
            string.concat(stub(name), "/tx-safe.json"), string.concat('{"address":"', vm.toString(SAFE), '","nonce":8}')
        );
        vm.writeFile(string.concat(stub(name), "/delegates.json"), delegation(SAFE, "16661"));
        vm.writeFile(string.concat(stub(name), "/hash-9"), string.concat(vm.toString(FIRST), "\n"));
        vm.writeFile(string.concat(stub(name), "/hash-10"), string.concat(vm.toString(SECOND), "\n"));
    }

    /// The scripts' environment, with the stand-in for `env` first on the PATH. The proposer key is not in it: only
    /// `proposeWith` passes it, from a file, so no `env` argument holds it.
    function env(string memory name) internal view returns (string[] memory command) {
        command = new string[](12);
        command[0] = "env";
        command[1] = "CURL=test/fixture/pending-bundles/curl.sh";
        command[2] = "CAST=test/fixture/pending-bundles/cast.sh";
        command[3] = "FORGE=test/fixture/pending-bundles/forge.sh";
        command[4] = string.concat("STUB_DIR=", stub(name));
        command[5] = "SAFE_API_URL=https://queue.test";
        command[6] =
            string.concat("PATH=", vm.projectRoot(), "/test/fixture/pending-bundles/bin:", vm.envString("PATH"));
        command[7] = "SAFE_API_KEY=test-key";
        command[8] = "SAFE_CONFIG_URL=https://safe-config.test";
        command[9] = string.concat("GITHUB_ACTIONS=", sGithubActions);
        command[10] = "READ_BACK_DELAY=0";
        command[11] = string.concat("PROPOSAL_ORIGIN_URL=", sOriginUrl);
    }

    function propose(string memory name) internal returns (Vm.FfiResult memory) {
        return proposeWith(name, new string[](0));
    }

    /// `propose` with `flags` before the arguments. The proposer key reaches the script's environment from a file
    /// through a shell assignment, never as a command argument.
    function proposeWith(string memory name, string[] memory flags) internal returns (Vm.FfiResult memory) {
        string memory keyFile = string.concat(stub(name), "/proposer-key");
        vm.writeFile(keyFile, vm.toString(bytes32(sProposer.privateKey)));
        string[] memory base = env(name);
        string[] memory command = new string[](base.length + flags.length + 8);
        for (uint256 i = 0; i < base.length; i++) {
            command[i] = base[i];
        }
        uint256 at = base.length;
        command[at++] = "bash";
        command[at++] = "-c";
        command[at++] = 'PROPOSER_PRIVATE_KEY=$(<"$1") exec bash "${@:2}"';
        command[at++] = "with-key";
        command[at++] = keyFile;
        command[at++] = "script/propose-pending-bundles.sh";
        for (uint256 i = 0; i < flags.length; i++) {
            command[at++] = flags[i];
        }
        command[at++] = "stub-rpc";
        command[at++] = dir(name);
        return vm.tryFfi(command);
    }

    function flag(string memory value) internal pure returns (string[] memory flags) {
        flags = new string[](1);
        flags[0] = value;
    }

    function posted(string memory name, uint256 n) internal view returns (bool) {
        return vm.exists(string.concat(stub(name), "/posted-", vm.toString(n), ".json"));
    }

    function assertSignedBy(string memory proposal, bytes32 hash) internal view {
        bytes memory signature = vm.parseJsonBytes(proposal, ".signatures[0]");
        assertEq(signature.length, 65, "one ECDSA signature");
        bytes32 r;
        bytes32 s;
        assembly ("memory-safe") {
            r := mload(add(signature, 0x20))
            s := mload(add(signature, 0x40))
        }
        assertEq(ecrecover(hash, uint8(signature[64]), r, s), sProposer.addr, "signed over the hash by the proposer");
    }

    /// Each transaction is proposed in nonce order, at its nonce, with its fields, no gas refund, and the proposer's
    /// signature over its hash.
    function testProposesEachTransactionInNonceOrder() external {
        prepare("ok", true);
        Vm.FfiResult memory result = propose("ok");
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory first = vm.readFile(string.concat(stub("ok"), "/posted-0.json"));
        assertEq(vm.parseJsonUint(first, ".nonce"), 9, "first at 9");
        assertEq(vm.parseJsonUint(first, ".chainId"), 16661, "chain");
        assertEq(vm.parseJsonAddress(first, ".safe"), SAFE, "Safe");
        assertEq(vm.parseJsonAddress(first, ".to"), 0x9641d764fc13c8B624c04430C7356C1C7C8102e2, "to");
        assertEq(vm.parseJsonUint(first, ".operation"), 1, "delegatecall");
        assertEq(vm.parseJsonBytes(first, ".data"), hex"8d80ff0a", "data");
        assertEq(vm.parseJsonUint(first, ".safeTxGas"), 0, "no safeTxGas");
        assertJson(string.concat(stub("ok"), "/posted-0.json"), ".value | type == \"number\" and . == 0");
        assertJson(string.concat(stub("ok"), "/posted-0.json"), proposalKeys(""));
        assertEq(vm.parseJsonUint(first, ".gasPrice"), 0, "no refund");
        assertEq(vm.parseJsonString(first, ".notes"), "ST0x pending migrations 1 of 2", "notes");
        assertSignedBy(first, FIRST);
        string memory second = vm.readFile(string.concat(stub("ok"), "/posted-1.json"));
        assertEq(vm.parseJsonUint(second, ".nonce"), 10, "second at 10");
        assertSignedBy(second, SECOND);
    }

    /// A `jq` filter that holds when a proposal has exactly the fields the service takes, `extra` (a JSON string,
    /// sorted among them) included when it is not empty.
    function proposalKeys(string memory extra) internal pure returns (string memory) {
        return string.concat(
            "keys == ([\"baseGas\",\"chainId\",\"data\",\"gasPrice\",\"gasToken\",\"nonce\",\"notes\",",
            "\"operation\",\"originName\",\"refundReceiver\",\"safe\",\"safeTxGas\",\"signatures\",\"to\",",
            "\"value\"",
            bytes(extra).length > 0 ? string.concat(",", extra) : "",
            "] | sort)"
        );
    }

    /// With `PROPOSAL_ORIGIN_URL` set, each proposal also carries it as `originUrl`, and nothing else more.
    function testTheOriginUrlIsProposedWhenSet() external {
        prepare("origin", true);
        sOriginUrl = "https://github.test/runs/1";
        Vm.FfiResult memory result = propose("origin");
        sOriginUrl = "";
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory path = string.concat(stub("origin"), "/posted-0.json");
        assertJson(path, proposalKeys("\"originUrl\""));
        assertEq(vm.parseJsonString(vm.readFile(path), ".originUrl"), "https://github.test/runs/1", "originUrl");
    }

    /// `verify` and then `checkProposal` run before anything touches the proposer key, with the live queue and
    /// without either key in their environment; when either fails, the key is never used and nothing is proposed.
    function testVerifyAndCheckProposalRunBeforeTheKey() external {
        prepare("checks", true);
        Vm.FfiResult memory result = propose("checks");
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory argv = vm.readFile(string.concat(stub("checks"), "/argv.log"));
        string[] memory afterVerify = vm.split(argv, "verify(string)");
        assertEq(afterVerify.length, 2, "verify once");
        string[] memory afterCheck = vm.split(afterVerify[1], "checkProposal(string)");
        assertEq(afterCheck.length, 2, "checkProposal once, after verify");
        assertFalse(vm.contains(afterVerify[0], "proposer()"), "the key is not used before verify");
        assertFalse(vm.contains(afterCheck[0], "proposer()"), "nor before checkProposal");
        assertTrue(vm.contains(afterCheck[1], "proposer()"), "but after both");

        string[2] memory names = ["verify", "checkProposal"];
        for (uint256 i = 0; i < names.length; i++) {
            prepare("checks", true);
            vm.writeFile(string.concat(stub("checks"), "/forge-", names[i], "-status"), "1");
            result = propose("checks");
            assertEq(result.exitCode, 1, names[i]);
            assertFalse(
                vm.contains(vm.readFile(string.concat(stub("checks"), "/argv.log")), "proposer()"), "the key unused"
            );
            assertFalse(posted("checks", 0), "nothing proposed");
        }
    }

    /// The proposer key reaches no command line, no output and no request: the stand-ins for cast, forge and `env`
    /// log their arguments, and the key's hex is in none of them. The forge runs that hold it get no `SAFE_API_KEY`:
    /// the stand-in for forge fails if one does.
    function testTheProposerKeyReachesNoCommandLine() external {
        prepare("argv", true);
        Vm.FfiResult memory result = propose("argv");
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory key = vm.replace(vm.toString(bytes32(sProposer.privateKey)), "0x", "");
        string memory argv = vm.toLowercase(vm.readFile(string.concat(stub("argv"), "/argv.log")));
        assertFalse(vm.contains(argv, key), "not in any argv");
        assertFalse(vm.contains(vm.readFile(string.concat(stub("argv"), "/requests.log")), key), "not in a request");
        assertFalse(vm.contains(vm.toLowercase(string(result.stdout)), key), "not in the output");
        assertFalse(vm.contains(vm.toLowercase(string(result.stderr)), key), "not in the error output");
        assertSignedBy(vm.readFile(string.concat(stub("argv"), "/posted-0.json")), FIRST);
    }

    /// `SAFE_API_KEY` goes to the Safe Queue Service only: every request to it carries the key, and none to the Safe
    /// config service or the Transaction Service does.
    function testTheApiKeyGoesOnlyToTheQueueService() external {
        prepare("auth", true);
        Vm.FfiResult memory result = propose("auth");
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

    /// Reverts unless `filter` holds on the JSON file at `path`.
    function assertJson(string memory path, string memory filter) internal {
        string[] memory command = new string[](4);
        command[0] = "jq";
        command[1] = "-e";
        command[2] = filter;
        command[3] = path;
        Vm.FfiResult memory result = vm.tryFfi(command);
        assertEq(result.exitCode, 0, string.concat(filter, ": ", string(result.stdout), string(result.stderr)));
    }

    /// A transaction that sends value is not proposed: the service takes `value` as a JSON integer, which `jq`
    /// cannot carry exactly beyond 2^53, and a combined transaction never sends any. It is refused before any check,
    /// key or POST, so none is proposed when only a later one sends value, and `--verify-only` refuses it too.
    function testATransactionWithValueIsNotProposed() external {
        prepare("value", true);
        string memory path = string.concat(dir("value"), "/summary.json");
        vm.writeFile(path, vm.replace(vm.readFile(path), '"partValue":[0,0]', '"partValue":[0,1]'));
        Vm.FfiResult memory result = propose("value");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "nonce 10 send value"), string(result.stderr));
        assertFalse(vm.exists(string.concat(stub("value"), "/argv.log")), "no check and no key");
        assertFalse(vm.exists(string.concat(stub("value"), "/requests.log")), "no request");
        assertFalse(posted("value", 0), "nothing proposed");

        result = verifyOnly("value");
        assertEq(result.exitCode, 1, "refused before verify");
        assertFalse(vm.contains(string(result.stdout), "Digest: "), string(result.stdout));
    }

    /// A transaction's data reaches the service from the summary without passing through a command argument, which
    /// Linux caps at 128 KiB: a proposal with 70,000 bytes of data is proposed whole.
    function testDataLargerThanAnArgumentIsProposed() external {
        prepare("large", true);
        bytes memory data = new bytes(70_000);
        for (uint256 i = 0; i < data.length; i++) {
            data[i] = keccak256(abi.encode(i))[0] | 0x01;
        }
        string memory path = string.concat(dir("large"), "/summary.json");
        vm.writeFile(path, vm.replace(vm.readFile(path), '"0x8d80ff0a"', string.concat('"', vm.toString(data), '"')));
        Vm.FfiResult memory result = propose("large");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertEq(
            keccak256(vm.parseJsonBytes(vm.readFile(string.concat(stub("large"), "/posted-0.json")), ".data")),
            keccak256(data),
            "the data whole"
        );
    }

    /// A queue that changed since authoring stops everything.
    function testAChangedQueueProposesNothing() external {
        prepare("queue", true);
        uint256[] memory nonces = new uint256[](2);
        nonces[0] = 8;
        nonces[1] = 9;
        bytes32[] memory hashes = new bytes32[](2);
        hashes[0] = QUEUED;
        hashes[1] = keccak256("someone else's");
        writeQueues("queue", nonces, hashes, false);
        Vm.FfiResult memory result = propose("queue");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "queue changed"), string(result.stderr));
        assertFalse(posted("queue", 0), "nothing proposed");
    }

    /// The queue is read again once `verify` has run, which takes minutes, and `checkProposal` runs on that read: a
    /// proposal made at the first proposal's nonce while `verify` ran stops everything.
    function testAQueueThatChangesDuringVerifyProposesNothing() external {
        prepare("during", true);
        uint256[] memory nonces = new uint256[](2);
        nonces[0] = 8;
        nonces[1] = 9;
        bytes32[] memory hashes = new bytes32[](2);
        hashes[0] = QUEUED;
        hashes[1] = keccak256("proposed meanwhile");
        vm.writeFile(string.concat(stub("during"), "/queue-after-verify.json"), page(nonces, hashes, false));
        vm.writeFile(string.concat(stub("during"), "/tx-queue-after-verify.json"), txPage(nonces, hashes, false));
        Vm.FfiResult memory result = propose("during");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "queue changed"), string(result.stderr));
        assertFalse(posted("during", 0), "nothing proposed");
        string memory requests = vm.readFile(string.concat(stub("during"), "/requests.log"));
        assertEq(
            vm.split(requests, "/multisig-transactions/queue?").length, 3, "the queue read before and after verify"
        );
    }

    /// Every proposal is signed before the first POST, and the queue is read once more right before it: a proposal
    /// made at the first proposal's nonce after `checkProposal` stops everything, with nothing posted.
    function testAQueueThatChangesBeforeTheFirstPostProposesNothing() external {
        prepare("before-post", true);
        uint256[] memory nonces = new uint256[](2);
        nonces[0] = 8;
        nonces[1] = 9;
        bytes32[] memory hashes = new bytes32[](2);
        hashes[0] = QUEUED;
        hashes[1] = keccak256("proposed meanwhile");
        vm.writeFile(string.concat(stub("before-post"), "/queue-after-check.json"), page(nonces, hashes, false));
        vm.writeFile(string.concat(stub("before-post"), "/tx-queue-after-check.json"), txPage(nonces, hashes, false));
        Vm.FfiResult memory result = propose("before-post");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "queue changed"), string(result.stderr));
        assertEq(
            vm.split(vm.readFile(string.concat(stub("before-post"), "/argv.log")), "proposerSignature(bytes32)").length,
            3,
            "both signed first"
        );
        string memory requests = vm.readFile(string.concat(stub("before-post"), "/requests.log"));
        assertFalse(vm.contains(requests, "POST "), "no POST");
        assertEq(vm.split(requests, "/multisig-transactions/queue?").length, 4, "the queue read last before the POST");
    }

    /// Each proposal is recorded as `posting` before its POST, so a run cancelled during the POST or its read-back
    /// still shows it, and the summary shows a proposal left `posting` as of unknown state.
    function testEachProposalIsRecordedBeforeItsPost() external {
        prepare("posting", true);
        Vm.FfiResult memory result = propose("posting");
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory first = vm.readFile(string.concat(stub("posting"), "/proposals-at-post-0.json"));
        assertEq(vm.parseJsonUint(first, "[0].nonce"), 9, "the first");
        assertEq(vm.parseJsonBytes32(first, "[0].safeTxHash"), FIRST, "its hash");
        assertEq(vm.parseJsonString(first, "[0].state"), "posting", "posting during its POST");
        string memory second = vm.readFile(string.concat(stub("posting"), "/proposals-at-post-1.json"));
        assertEq(vm.parseJsonString(second, "[0].state"), "proposed", "the first proposed");
        assertEq(vm.parseJsonUint(second, "[1].nonce"), 10, "the second");
        assertEq(vm.parseJsonString(second, "[1].state"), "posting", "posting during its POST");
        assertEq(vm.parseJsonString(proposals("posting"), "[1].state"), "proposed", "then proposed");

        vm.copyFile(
            string.concat(stub("posting"), "/proposals-at-post-1.json"),
            string.concat(dir("posting"), "/proposals.json")
        );
        string memory summaryOut = string(summarize("posting", "zerog", dir("posting")).stdout);
        assertTrue(
            vm.contains(summaryOut, string.concat("| 10 | `", vm.toString(SECOND), "` | state unknown |")), summaryOut
        );
    }

    /// `script/propose-pending-bundles.sh --verify-only` on `name`'s directory, with neither key in its environment.
    function verifyOnly(string memory name) internal returns (Vm.FfiResult memory) {
        string[] memory base = env(name);
        base[7] = "SAFE_API_KEY=";
        string[] memory command = new string[](base.length + 5);
        for (uint256 i = 0; i < base.length; i++) {
            command[i] = base[i];
        }
        command[base.length] = "bash";
        command[base.length + 1] = "script/propose-pending-bundles.sh";
        command[base.length + 2] = "--verify-only";
        command[base.length + 3] = "stub-rpc";
        command[base.length + 4] = dir(name);
        return vm.tryFfi(command);
    }

    /// The digest on the `Digest: ` line of `--verify-only`'s output.
    function digestOf(Vm.FfiResult memory result) internal pure returns (string memory) {
        string[] memory parts = vm.split(string(result.stdout), "Digest: ");
        assertEq(parts.length, 2, string(result.stdout));
        string memory digest = vm.split(parts[1], "\n")[0];
        assertEq(bytes(digest).length, 64, digest);
        return digest;
    }

    /// `--verified --expect-digest digest`.
    function verified(string memory digest) internal pure returns (string[] memory flags) {
        flags = new string[](3);
        flags[0] = "--verified";
        flags[1] = "--expect-digest";
        flags[2] = digest;
    }

    /// `--verify-only` runs `verify` and nothing after it, with neither key in its environment, as the workflow's
    /// job without the secrets does, and prints the digest of the summary and part files it verified; `--verified`
    /// then skips `verify`, reads the queue, runs `checkProposal` and proposes. Without either flag one run does
    /// both; with both it refuses.
    function testVerifyOnlyAndVerifiedSplitTheRun() external {
        prepare("split", true);
        Vm.FfiResult memory result = verifyOnly("split");
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory argv = vm.readFile(string.concat(stub("split"), "/argv.log"));
        assertTrue(vm.contains(argv, "verify(string)"), "verify ran");
        assertFalse(vm.contains(argv, "checkProposal(string)"), "nothing after it");
        assertFalse(vm.contains(argv, "proposer()"), "no key");
        assertFalse(posted("split", 0), "nothing proposed");

        vm.removeFile(string.concat(stub("split"), "/argv.log"));
        result = proposeWith("split", verified(digestOf(result)));
        assertEq(result.exitCode, 0, string(result.stderr));
        argv = vm.readFile(string.concat(stub("split"), "/argv.log"));
        assertFalse(vm.contains(argv, "verify(string)"), "verify not run again");
        assertTrue(vm.contains(argv, "checkProposal(string)"), "checkProposal ran");
        assertTrue(posted("split", 1), "both proposed");

        string[] memory both = new string[](2);
        both[0] = "--verify-only";
        both[1] = "--verified";
        prepare("split", true);
        assertEq(proposeWith("split", both).exitCode, 2, "one mode only");
    }

    /// `script/propose-pending-bundles.sh` with `args`, in the stubs' environment, with neither key.
    function proposeScript(string memory name, string[] memory args) internal returns (Vm.FfiResult memory) {
        string[] memory base = env(name);
        base[7] = "SAFE_API_KEY=";
        string[] memory command = new string[](base.length + 2 + args.length);
        for (uint256 i = 0; i < base.length; i++) {
            command[i] = base[i];
        }
        command[base.length] = "bash";
        command[base.length + 1] = "script/propose-pending-bundles.sh";
        for (uint256 i = 0; i < args.length; i++) {
            command[base.length + 2 + i] = args[i];
        }
        return vm.tryFfi(command);
    }

    /// `--digest <dir>` prints the digest `--verify-only` prints for the same files and does nothing else: no
    /// request, no forge and no cast. A changed part file changes it, and any other argument is refused.
    function testDigestPrintsTheVerifiedDigestOnly() external {
        prepare("digest-mode", true);
        string memory verifiedDigest = digestOf(verifyOnly("digest-mode"));
        string memory argv = string.concat(stub("digest-mode"), "/argv.log");
        string memory requests = string.concat(stub("digest-mode"), "/requests.log");
        vm.removeFile(argv);
        if (vm.exists(requests)) vm.removeFile(requests);

        string[] memory args = new string[](2);
        args[0] = "--digest";
        args[1] = dir("digest-mode");
        Vm.FfiResult memory result = proposeScript("digest-mode", args);
        assertEq(result.exitCode, 0, string(result.stderr));
        // ffi hands back output that is all hex as the bytes it encodes.
        assertEq(vm.toString(result.stdout), string.concat("0x", verifiedDigest), "the digest --verify-only prints");
        assertFalse(vm.exists(argv), "no forge and no cast");
        assertFalse(vm.exists(requests), "no request");

        string memory part = string.concat(dir("digest-mode"), "/part-1.json");
        vm.writeFile(part, string.concat(vm.readFile(part), " "));
        result = proposeScript("digest-mode", args);
        assertEq(result.exitCode, 0, string(result.stderr));
        assertEq(result.stdout.length, 32, vm.toString(result.stdout));
        assertNotEq(vm.toString(result.stdout), string.concat("0x", verifiedDigest), "a changed part file changes it");

        string[] memory extra = new string[](3);
        extra[0] = "--digest";
        extra[1] = dir("digest-mode");
        extra[2] = "stub-rpc";
        assertEq(proposeScript("digest-mode", extra).exitCode, 2, "one directory only");
    }

    /// `--verified` proposes only the files `--verify-only` verified: a summary or part file that differs from the
    /// digest it is given is refused before the key is used, and so is `--verified` without a digest. A file that
    /// changes while `verify` runs is refused by `--verify-only`, which then prints no digest.
    function testVerifiedProposesOnlyTheVerifiedFiles() external {
        string[2] memory files = ["/summary.json", "/part-1.json"];
        for (uint256 i = 0; i < files.length; i++) {
            prepare("digest", true);
            string memory digest = digestOf(verifyOnly("digest"));
            string memory path = string.concat(dir("digest"), files[i]);
            vm.writeFile(path, string.concat(vm.readFile(path), " "));
            vm.removeFile(string.concat(stub("digest"), "/argv.log"));
            Vm.FfiResult memory result = proposeWith("digest", verified(digest));
            assertEq(result.exitCode, 1, files[i]);
            assertTrue(vm.contains(string(result.stderr), "not the ones verified"), string(result.stderr));
            assertFalse(vm.exists(string.concat(stub("digest"), "/argv.log")), "no check and no key");
            assertFalse(posted("digest", 0), "nothing proposed");
        }

        prepare("digest", true);
        Vm.FfiResult memory unbound = proposeWith("digest", flag("--verified"));
        assertTrue(unbound.exitCode != 0, string(unbound.stderr));
        assertTrue(vm.contains(string(unbound.stderr), "--expect-digest"), string(unbound.stderr));
        assertFalse(posted("digest", 0), "nothing proposed without a digest");

        prepare("digest", true);
        vm.writeFile(string.concat(stub("digest"), "/rewrite-during-verify"), "");
        Vm.FfiResult memory rewritten = verifyOnly("digest");
        assertEq(rewritten.exitCode, 1, string(rewritten.stderr));
        assertTrue(vm.contains(string(rewritten.stderr), "changed while verify ran"), string(rewritten.stderr));
        assertFalse(vm.contains(string(rewritten.stdout), "Digest: "), string(rewritten.stdout));
    }

    /// A nonce that moved since authoring stops everything.
    function testAMovedNonceProposesNothing() external {
        prepare("nonce", true);
        vm.writeFile(string.concat(stub("nonce"), "/nonce"), "9\n");
        Vm.FfiResult memory result = propose("nonce");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "nonce moved"), string(result.stderr));
        assertFalse(posted("nonce", 0), "nothing proposed");
    }

    /// A proposer that is no delegate for this Safe on this chain proposes nothing.
    function testAProposerThatIsNoDelegateProposesNothing() external {
        prepare("delegate", true);
        vm.writeFile(
            string.concat(stub("delegate"), "/delegates.json"),
            delegation(0x000000000000000000000000000000000000bEEF, "16661")
        );
        Vm.FfiResult memory result = propose("delegate");
        assertEq(result.exitCode, 1, "another Safe");
        assertTrue(vm.contains(string(result.stderr), "is not a delegate"), string(result.stderr));
        vm.writeFile(string.concat(stub("delegate"), "/delegates.json"), delegation(SAFE, "1"));
        assertEq(propose("delegate").exitCode, 1, "another chain");
        assertFalse(posted("delegate", 0), "nothing proposed");
        vm.writeFile(string.concat(stub("delegate"), "/delegates.json"), delegation(SAFE, "null"));
        assertEq(propose("delegate").exitCode, 0, "every chain");
    }

    /// A proposal that reads back from the service under another hash stops everything after it.
    function testAProposalThatReadsBackOtherwiseStops() external {
        prepare("readback", true);
        vm.writeFile(
            string.concat(stub("readback"), "/readback.json"),
            string.concat('{"safeTxHash":"', vm.toString(SECOND), '","nonce":"9","safe":"', vm.toString(SAFE), '"}')
        );
        Vm.FfiResult memory result = propose("readback");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "does not read back"), string(result.stderr));
        assertFalse(posted("readback", 1), "nothing after it");
    }

    /// A proposal the service refuses with a 4xx other than 409, and that does not read back, is refused, not of
    /// unknown state: the run says so with the status, records it as refused, which the summary shows, and proposes
    /// nothing after it. A 409, a 5xx or a failed transfer that does not read back stays of unknown state.
    function testStopsAtTheFirstRefusedProposal() external {
        prepare("refused", true);
        vm.writeFile(string.concat(stub("refused"), "/post-status-0"), "422");
        Vm.FfiResult memory result = propose("refused");
        assertEq(result.exitCode, 1, "refused");
        string memory log = vm.readFile(string.concat(stub("refused"), "/requests.log"));
        assertEq(vm.split(log, "POST ").length, 2, "one POST");
        assertFalse(posted("refused", 0), "nothing kept");
        assertTrue(vm.contains(string(result.stderr), "HTTP 422"), string(result.stderr));
        assertTrue(vm.contains(string(result.stderr), "refused, not proposed"), string(result.stderr));
        assertFalse(vm.contains(string(result.stderr), "state unknown"), string(result.stderr));
        assertEq(vm.parseJsonString(proposals("refused"), "[0].state"), "refused", "recorded refused");
        string memory summaryOut = string(summarize("refused", "zerog", dir("refused")).stdout);
        assertTrue(vm.contains(summaryOut, string.concat("| 9 | `", vm.toString(FIRST), "` | refused |")), summaryOut);

        string[2] memory unknown = ["409", "503"];
        for (uint256 i = 0; i < unknown.length; i++) {
            prepare("refused", true);
            vm.writeFile(string.concat(stub("refused"), "/post-status-0"), unknown[i]);
            result = propose("refused");
            assertEq(result.exitCode, 1, unknown[i]);
            assertTrue(vm.contains(string(result.stderr), "state unknown"), string(result.stderr));
            assertEq(vm.parseJsonString(proposals("refused"), "[0].state"), "unknown", unknown[i]);
        }
    }

    /// The record of what was proposed: each transaction's nonce, hash and state.
    function proposals(string memory name) internal view returns (string memory) {
        return vm.readFile(string.concat(dir(name), "/proposals.json"));
    }

    /// A POST the service answers with an error, or that fails in transit, may still have stored the proposal: the
    /// proposal is read back, reported proposed when it reads back and of unknown state when it does not, and the run
    /// fails either way with nothing after it proposed. What was proposed is recorded, also when a later part fails,
    /// and the summary shows it.
    function testAFailedPostIsReadBackBeforeItIsReported() external {
        prepare("stored", true);
        vm.writeFile(string.concat(stub("stored"), "/post-status-1"), "502");
        vm.writeFile(string.concat(stub("stored"), "/post-stored-1"), "");
        Vm.FfiResult memory result = propose("stored");
        assertEq(result.exitCode, 1, "fails");
        assertTrue(vm.contains(string(result.stderr), "Nonce 10: the service answered HTTP 502"), string(result.stderr));
        assertTrue(vm.contains(string(result.stderr), "reads back: proposed"), string(result.stderr));
        string memory record = proposals("stored");
        assertEq(vm.parseJsonUint(record, "[0].nonce"), 9, "the first");
        assertEq(vm.parseJsonString(record, "[0].state"), "proposed", "proposed");
        assertEq(vm.parseJsonUint(record, "[1].nonce"), 10, "the second");
        assertEq(vm.parseJsonString(record, "[1].state"), "proposed", "proposed despite the error");
        string memory summaryOut = string(summarize("stored", "zerog", dir("stored")).stdout);
        assertTrue(
            vm.contains(summaryOut, string.concat("| 10 | `", vm.toString(SECOND), "` | proposed |")), summaryOut
        );

        prepare("lost", true);
        vm.writeFile(string.concat(stub("lost"), "/post-curl-exit-0"), "28");
        result = propose("lost");
        assertEq(result.exitCode, 1, "fails");
        assertTrue(vm.contains(string(result.stderr), "Nonce 9: curl failed"), string(result.stderr));
        assertTrue(
            vm.contains(string(result.stderr), "state unknown, check the queue before rerunning"), string(result.stderr)
        );
        assertEq(vm.parseJsonString(proposals("lost"), "[0].state"), "unknown", "unknown");
        assertEq(vm.split(vm.readFile(string.concat(stub("lost"), "/requests.log")), "POST ").length, 2, "one POST");
    }

    /// A summary without a `partNonces` array is malformed, not one with nothing to propose: proposing and the
    /// summary both fail on it.
    function testASummaryWithoutPartNoncesFails() external {
        prepare("malformed", true);
        string memory path = string.concat(dir("malformed"), "/summary.json");
        vm.writeFile(path, vm.replace(vm.readFile(path), '"partNonces":[9,10],', ""));
        Vm.FfiResult memory result = propose("malformed");
        assertTrue(result.exitCode != 0, "proposing fails");
        assertFalse(vm.contains(string(result.stdout), "nothing to propose"), string(result.stdout));
        assertTrue(summarize("malformed", "zerog", dir("malformed")).exitCode != 0, "the summary fails");

        vm.writeFile(path, vm.replace(vm.readFile(path), '{"chainId"', '{"partNonces":null,"chainId"'));
        assertTrue(propose("malformed").exitCode != 0, "a null partNonces fails too");
    }

    /// With nothing pending, no request is made and nothing is proposed.
    function testNothingPendingProposesNothing() external {
        prepare("none", false);
        Vm.FfiResult memory result = propose("none");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertTrue(vm.contains(string(result.stdout), "nothing to propose"), string(result.stdout));
        assertFalse(vm.exists(string.concat(stub("none"), "/requests.log")), "no request");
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
        base[7] = "SAFE_API_KEY=";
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
    /// error, never as nothing pending; proposing then proposes nothing and says why.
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

        result = propose("stopped");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertTrue(vm.contains(string(result.stdout), "Stopped at"), string(result.stdout));
        assertFalse(vm.contains(string(result.stdout), "Nothing pending"), string(result.stdout));
        assertFalse(posted("stopped", 0), "nothing proposed");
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

    /// `--allow-partial-at` with `path`.
    function allowPartialAt(string memory path) internal pure returns (string[] memory flags) {
        flags = new string[](2);
        flags[0] = "--allow-partial-at";
        flags[1] = path;
    }

    /// Authoring that stopped after some transactions proposes nothing unless `--allow-partial-at` names the chain
    /// and the script it stopped at: a fault in a script can stop authoring as a pre-flight refusal does, and a run
    /// that stops elsewhere, or at the same script on another chain, than the one the operator read is not the one
    /// accepted. The refusal names the stop with its decoded
    /// error, as an error annotation in a workflow run, before any check or key is used. With the stop named, the
    /// transactions before it are proposed.
    function testAPartialSummaryIsProposedOnlyAtTheAcceptedStop() external {
        string memory script = "script/20261123-execute-zerog-orchestrator-roles.s.sol";
        bytes memory reason = abi.encodeWithSelector(ZerogOrchestratorRolesNotReady.selector, FIRST, true, false);
        prepareStopped("partial-refused", true, script, reason);
        Vm.FfiResult memory result = propose("partial-refused");
        assertEq(result.exitCode, 1, string(result.stderr));
        assertTrue(
            vm.contains(string(result.stderr), string.concat("--allow-partial-at stub-rpc:", script)),
            string(result.stderr)
        );
        assertTrue(
            vm.contains(
                string(result.stderr), string.concat("Stopped at `", script, "`: ZerogOrchestratorRolesNotReady(")
            ),
            string(result.stderr)
        );
        assertFalse(
            vm.contains(vm.readFile(string.concat(stub("partial-refused"), "/argv.log")), "forge "),
            "no check and no key"
        );
        assertFalse(posted("partial-refused", 0), "nothing proposed");

        result = proposeWith("partial-refused", allowPartialAt("stub-rpc:script/20990103-c.s.sol"));
        assertEq(result.exitCode, 1, string(result.stderr));
        assertTrue(vm.contains(string(result.stderr), "not at stub-rpc:script/20990103-c.s.sol"), string(result.stderr));
        assertFalse(posted("partial-refused", 0), "nothing proposed at another stop");

        string[2] memory unbound = [string.concat("zerog:", script), script];
        for (uint256 i = 0; i < unbound.length; i++) {
            result = proposeWith("partial-refused", allowPartialAt(unbound[i]));
            assertEq(result.exitCode, 1, unbound[i]);
            assertFalse(posted("partial-refused", 0), "nothing proposed at the same script on another chain");
        }

        sGithubActions = "true";
        result = propose("partial-refused");
        sGithubActions = "";
        assertEq(result.exitCode, 1, string(result.stderr));
        assertTrue(vm.contains(string(result.stdout), "::error title="), string(result.stdout));

        prepareStopped("partial-allowed", true, script, reason);
        result = proposeWith("partial-allowed", allowPartialAt(string.concat("stub-rpc:", script)));
        assertEq(result.exitCode, 0, string(result.stderr));
        assertTrue(posted("partial-allowed", 1), "both proposed");

        prepare("partial-unstopped", true);
        result = proposeWith("partial-unstopped", allowPartialAt(string.concat("stub-rpc:", script)));
        assertEq(result.exitCode, 0, string(result.stderr));
        assertTrue(posted("partial-unstopped", 1), "a chain that did not stop is proposed whole");
    }

    /// The summary says which stop to accept to propose the transactions before it.
    function testTheSummaryNamesTheStopToAccept() external {
        prepareStopped("accept", true, "script/20990103-c.s.sol", abi.encodeWithSelector(bytes4(0x12345678)));
        Vm.FfiResult memory result = summarize("accept", "zerog", dir("accept"));
        assertEq(result.exitCode, 0, string(result.stderr));
        assertTrue(
            vm.contains(string(result.stdout), "only with `allow_partial_at` set to `zerog:script/20990103-c.s.sol`"),
            string(result.stdout)
        );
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
