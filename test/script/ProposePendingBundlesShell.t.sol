// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test, Vm} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";

import {ZerogOrchestratorRolesNotReady} from "../../script/20261123-execute-zerog-orchestrator-roles.s.sol";
import {LibProposerSignature} from "../../src/lib/LibProposerSignature.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";

/// @title ProposePendingBundlesShellTest
/// @notice `script/propose-pending-bundles.sh` and `script/pending-bundles-summary.sh` against a stub Safe Queue Service,
/// stub chain reads and stand-ins for gcloud, Cloud KMS and Secret Manager that answer as Google does for a throwaway
/// proposer key: proposals go out in nonce order, signed over their hash by the proposer, only once a grant is
/// active and while the nonce, queue and delegation hold, and stop at the first the service refuses; the summary
/// names each transaction, where authoring stopped, and the commands that check the transactions before signing.
contract ProposePendingBundlesShellTest is Test {
    string internal constant ROOT = "out/test-propose-shell/";
    address internal constant SAFE = LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_ZEROG;
    bytes32 internal constant QUEUED = keccak256("queued at 8");
    bytes32 internal constant FIRST = keccak256("proposal at 9");
    bytes32 internal constant SECOND = keccak256("proposal at 10");
    string internal constant KEY_VERSION =
        "projects/st0x-test/locations/global/keyRings/safe/cryptoKeys/proposer/cryptoKeyVersions/1";
    string internal constant ENTITLEMENT = "projects/st0x-test/locations/global/entitlements/safe-proposer";
    string internal constant SECRET = "projects/st0x-test/secrets/safe-api-key";
    /// The access token gcloud prints and the Safe API key in Secret Manager.
    string internal constant TOKEN = "ya29.test-access-token";
    string internal constant API_KEY = "test-safe-api-key";
    /// The read-only key the queue reads before the grant get.
    string internal constant READ_KEY = "test-read-key";

    Vm.Wallet internal sProposer;
    /// `GITHUB_ACTIONS` in the scripts' environment, empty outside a workflow run.
    string internal sGithubActions;
    /// `PROPOSAL_ORIGIN_URL` in the scripts' environment, empty for none.
    string internal sOriginUrl;

    /// `SAFE_PROPOSER_ADDRESS` in the scripts' environment, the proposer's unless a test sets another.
    string internal sExpectedProposer;
    /// `PAM_TIMEOUT_SECONDS` in the scripts' environment.
    string internal sPamTimeout = "60";
    /// A variable the scripts' environment sets to `sOverrideValue` instead, when not empty.
    string internal sOverride;
    string internal sOverrideValue;

    function setUp() public {
        sProposer = vm.createWallet("proposer");
        sExpectedProposer = vm.toString(sProposer.addr);
    }

    function stub(string memory name) internal pure returns (string memory) {
        return string.concat(ROOT, name, "/stub");
    }

    function dir(string memory name) internal pure returns (string memory) {
        return string.concat(ROOT, name);
    }

    /// The queue `rainix-static safe-queue` writes for `nonces`, each with `hashes[i]`: parallel arrays, each queued
    /// transaction a call without data.
    function queue(uint256[] memory nonces, bytes32[] memory hashes) internal pure returns (string memory) {
        string memory nonceList = "";
        string memory hashList = "";
        string memory rest = "";
        for (uint256 i = 0; i < nonces.length; i++) {
            string memory sep = i == 0 ? "" : ",";
            nonceList = string.concat(nonceList, sep, vm.toString(nonces[i]));
            hashList = string.concat(hashList, sep, '"', vm.toString(hashes[i]), '"');
            rest = string.concat(rest, sep, '"0"');
        }
        return string.concat(
            '{"nonce":[',
            nonceList,
            '],"safeTxHash":[',
            hashList,
            '],"value":[',
            rest,
            '],"data":[',
            vm.replace(rest, '"0"', '"0x"'),
            '],"operation":[',
            vm.replace(rest, '"0"', "0"),
            '],"to":[',
            vm.replace(rest, '"0"', '"0x9641d764fc13c8B624c04430C7356C1C7C8102e2"'),
            "]}"
        );
    }

    /// The Safe's queue, as the reader answers it, holding `nonces`, each with `hashes[i]`.
    function writeQueue(string memory name, uint256[] memory nonces, bytes32[] memory hashes) internal {
        vm.writeFile(string.concat(stub(name), "/queue.json"), queue(nonces, hashes));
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
                '"migrations":["script/20990101-a.s.sol","script/20990102-b.s.sol"],"migrationParts":[0,1],',
                '"migrationCalls":[3,2]'
            )
            : string.concat(
                '"partNonces":[],"partSafeTxHashes":[],"partTo":[],"partValue":[],"partData":[],"partOperation":[],',
                '"partGas":[],"migrations":[],"migrationParts":[],"migrationCalls":[]'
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
            writePart(name, 0, "ST0x pending migrations 1 of 2: 1-3 20990101-a", "first");
            writePart(name, 1, "ST0x pending migrations 2 of 2: 1-2 20990102-b", "second");
        }
        vm.writeFile(string.concat(stub(name), "/chain-id"), "16661\n");
        vm.writeFile(string.concat(stub(name), "/nonce"), "8\n");
        writeQueue(name, one(8), oneHash(QUEUED));
        vm.writeFile(string.concat(stub(name), "/config.json"), '{"shortName":"0g"}');
        vm.writeFile(string.concat(stub(name), "/delegates.json"), delegation(SAFE, "16661"));
        vm.writeFile(string.concat(stub(name), "/hash-9"), string.concat(vm.toString(FIRST), "\n"));
        vm.writeFile(string.concat(stub(name), "/hash-10"), string.concat(vm.toString(SECOND), "\n"));
        vm.writeFile(string.concat(stub(name), "/token"), TOKEN);
        vm.writeFile(string.concat(stub(name), "/safe-api-key"), API_KEY);
        vm.writeFile(string.concat(stub(name), "/grant-states"), "APPROVAL_AWAITED\nACTIVE\n");
        writeKms(name, sProposer);
        writeKmsSignature(name, sProposer, FIRST, false);
        writeKmsSignature(name, sProposer, SECOND, true);
    }

    /// A stand-in for the Transaction Builder JSON of transaction `k`, named `partName`.
    function writePart(string memory name, uint256 k, string memory partName, string memory transaction) internal {
        vm.writeFile(
            string.concat(dir(name), "/part-", vm.toString(k), ".json"),
            string.concat('{"meta":{"name":"', partName, '"},"transactions":["', transaction, '"]}')
        );
    }

    /// The KMS key version is `key`: its public key as KMS returns it, and as `SafeProposer` takes it.
    function writeKms(string memory name, Vm.Wallet memory key) internal {
        bytes memory publicKey =
            abi.encodePacked(LibProposerSignature.SPKI_PREFIX, bytes32(key.publicKeyX), bytes32(key.publicKeyY));
        vm.writeFile(
            string.concat(stub(name), "/kms-public-key.json"),
            string.concat(
                '{"pem":"-----BEGIN PUBLIC KEY-----\\n',
                vm.toBase64(publicKey),
                '\\n-----END PUBLIC KEY-----\\n","algorithm":"EC_SIGN_SECP256K1_SHA256","name":"',
                KEY_VERSION,
                '","protectionLevel":"HSM"}'
            )
        );
        vm.writeFile(string.concat(stub(name), "/public-key.hex"), vm.replace(vm.toString(publicKey), "0x", ""));
        vm.writeFile(string.concat(stub(name), "/kms-address"), vm.toString(key.addr));
    }

    /// KMS signs `hash` with `key`: the DER it returns, with `s` in the upper half of the group order when `high`, and
    /// the `r || s || v` `SafeProposer` makes of it.
    function writeKmsSignature(string memory name, Vm.Wallet memory key, bytes32 hash, bool high) internal {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, hash);
        bytes memory signature = der(r, high ? bytes32(LibProposerSignature.N - uint256(s)) : s);
        string memory hex_ = vm.replace(vm.toString(hash), "0x", "");
        vm.writeFile(string.concat(stub(name), "/kms-sig-", hex_, ".b64"), vm.toBase64(signature));
        vm.writeFile(string.concat(stub(name), "/kms-sig-", hex_, ".der"), vm.replace(vm.toString(signature), "0x", ""));
        vm.writeFile(string.concat(stub(name), "/sig-", hex_), vm.toString(abi.encodePacked(r, s, v)));
    }

    /// `r` and `s` as the DER ECDSA signature KMS returns: two minimal INTEGERs in a SEQUENCE.
    function der(bytes32 r, bytes32 s) internal pure returns (bytes memory) {
        bytes memory body = abi.encodePacked(derInteger(r), derInteger(s));
        return abi.encodePacked(bytes1(0x30), uint8(body.length), body);
    }

    function derInteger(bytes32 value) internal pure returns (bytes memory) {
        uint256 skip = 0;
        while (skip < 31 && value[skip] == 0) {
            skip++;
        }
        bool pad = uint8(value[skip]) >= 0x80;
        bytes memory body = new bytes(32 - skip + (pad ? 1 : 0));
        for (uint256 i = skip; i < 32; i++) {
            body[i - skip + (pad ? 1 : 0)] = value[i];
        }
        return abi.encodePacked(bytes1(0x02), uint8(body.length), body);
    }

    /// The scripts' environment, with the stand-ins, the proposer's settings and Google
    /// credentials as the workflow's sign-in leaves them, which no process but gcloud and curl may get.
    function env(string memory name) internal view returns (string[] memory command) {
        command = new string[](31);
        command[0] = "env";
        command[1] = "CURL=test/fixture/pending-bundles/curl.sh";
        command[2] = "CAST=test/fixture/pending-bundles/cast.sh";
        command[3] = "FORGE=test/fixture/pending-bundles/forge.sh";
        command[4] = string.concat("STUB_DIR=", stub(name));
        command[5] = "SAFE_API_URL=https://queue.test";
        command[6] = string.concat("PATH=", vm.envString("PATH"));
        command[7] = string.concat("SAFE_API_KEY=", READ_KEY);
        command[8] = "SAFE_CONFIG_URL=https://safe-config.test";
        command[9] = string.concat("GITHUB_ACTIONS=", sGithubActions);
        command[10] = "READ_BACK_DELAY=0";
        command[11] = string.concat("PROPOSAL_ORIGIN_URL=", sOriginUrl);
        command[12] = "RAINIX_STATIC=test/fixture/pending-bundles/rainix-static.sh";
        command[13] = "GCLOUD=test/fixture/pending-bundles/gcloud.sh";
        command[14] = string.concat("SAFE_PROPOSER_KMS_KEY=", KEY_VERSION);
        command[15] = string.concat("SAFE_PROPOSER_PAM_ENTITLEMENT=", ENTITLEMENT);
        command[16] = string.concat("SAFE_PROPOSER_ADDRESS=", sExpectedProposer);
        command[17] = string.concat("SAFE_API_KEY_SECRET=", SECRET);
        command[18] = "PAM_POLL_SECONDS=0";
        command[19] = "GRANT_PROPAGATION_DELAY=0";
        command[20] = "GOOGLE_APPLICATION_CREDENTIALS=gha-creds-test.json";
        command[21] = "ACTIONS_ID_TOKEN_REQUEST_TOKEN=test-oidc-request";
        command[22] = "ACTIONS_ID_TOKEN_REQUEST_URL=https://oidc.test";
        command[23] = string.concat("PAM_TIMEOUT_SECONDS=", sPamTimeout);
        // Empty: the default.
        command[24] = "SAFE_PROPOSER_GRANT_SECONDS=";
        command[25] = string.concat("PAM_GRANT_FILE=", grantFile(name));
        command[26] = string.concat("GITHUB_STEP_SUMMARY=", stepSummary(name));
        command[27] = "CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE=gha-creds-test.json";
        command[28] = "GOOGLE_GHA_CREDS_PATH=gha-creds-test.json";
        // The workflow's copy of the read-only key, which no process the scripts start may get.
        command[29] = string.concat("SAFE_API_READ_KEY=", READ_KEY);
        // Empty: the default.
        command[30] = "AUTHOR_SCRIPT=";
        if (bytes(sOverride).length > 0) {
            for (uint256 i = 1; i < command.length; i++) {
                if (keccak256(bytes(vm.split(command[i], "=")[0])) == keccak256(bytes(sOverride))) {
                    command[i] = string.concat(sOverride, "=", sOverrideValue);
                }
            }
        }
    }

    function propose(string memory name) internal returns (Vm.FfiResult memory) {
        return proposeWith(name, new string[](0));
    }

    /// `propose` with `flags` before the arguments.
    function proposeWith(string memory name, string[] memory flags) internal returns (Vm.FfiResult memory) {
        return proposeTraced(name, flags, false);
    }

    /// `proposeWith`, run with `bash -x` when `traced`.
    function proposeTraced(string memory name, string[] memory flags, bool traced)
        internal
        returns (Vm.FfiResult memory)
    {
        string[] memory base = env(name);
        string[] memory command = new string[](base.length + flags.length + 5);
        for (uint256 i = 0; i < base.length; i++) {
            command[i] = base[i];
        }
        uint256 at = base.length;
        command[at++] = "bash";
        command[at++] = traced ? "-x" : "--";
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
        assertEq(vm.parseJsonString(first, ".notes"), "ST0x pending migrations 1 of 2: 1-3 20990101-a", "notes");
        assertSignedBy(first, FIRST);
        string memory second = vm.readFile(string.concat(stub("ok"), "/posted-1.json"));
        assertEq(vm.parseJsonUint(second, ".nonce"), 10, "second at 10");
        assertEq(vm.parseJsonString(second, ".notes"), "ST0x pending migrations 2 of 2: 1-2 20990102-b", "notes");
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

    /// Transactions another script authored, whose summary holds only the fields the input requires, are verified by
    /// that script and proposed. A name too long for a note is cut to its start, with the run's link when there is
    /// one, or to 200 characters when its start is too long as well.
    function testTransactionsAnotherScriptAuthoredAreProposed() external {
        prepare("other-author", true);
        string memory path = string.concat(dir("other-author"), "/summary.json");
        string memory summary = vm.replace(
            vm.readFile(path),
            string.concat(
                ',"migrations":["script/20990101-a.s.sol","script/20990102-b.s.sol"],"migrationParts":[0,1],',
                '"migrationCalls":[3,2],"txGasBudget":15099494,"stoppedAt":"","stopReason":"0x"'
            ),
            ',"stoppedAt":""'
        );
        summary = vm.replace(summary, '"partGas":[1,2]', '"partGas":[412345,187654]');
        summary = vm.replace(
            summary,
            '"liveNonce":8,',
            string.concat('"liveNonce":8,"liveHead":"', vm.toString(keccak256("live head")), '",')
        );
        assertFalse(vm.contains(summary, "migration"), "no migrations");
        assertFalse(vm.contains(summary, "stopReason"), "no stop reason");
        assertTrue(vm.contains(summary, '"partGas":[412345,187654]'), "gas over the calldata's cost");
        assertTrue(vm.contains(summary, '"liveHead"'), "a live head");
        vm.writeFile(path, summary);
        writePart("other-author", 0, padded("Declared state: ", 201), "first");
        writePart("other-author", 1, padded("Declared", 201), "second");
        sOriginUrl = "https://github.test/runs/1";
        sOverride = "AUTHOR_SCRIPT";
        sOverrideValue = "script/Another.sol";
        Vm.FfiResult memory result = propose("other-author");
        sOverride = "";
        sOriginUrl = "";
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory argv = vm.readFile(string.concat(stub("other-author"), "/argv.log"));
        assertTrue(vm.contains(argv, "script/Another.sol --sig verify(string)"), "its author verifies it");
        assertTrue(vm.contains(argv, "script/SafeProposer.sol --sig checkProposal(string)"), "the proposer checks it");
        assertFalse(vm.contains(argv, "ProposePendingBundles.sol"), "nothing runs the pending migrations' script");
        assertEq(
            postedNote("other-author", 0), "Declared state, listed at https://github.test/runs/1", "its start, the run"
        );
        assertEq(postedNote("other-author", 1), padded("Declared", 200), "cut to the limit");
    }

    /// A summary whose `stoppedAt` is missing, misspelled, not a string or only a newline may hold only a part of the
    /// transactions, so it is refused before any check or key, also when it holds none, and is not summarized.
    function testASummaryWithoutAStoppedAtIsRefused() external {
        string[5] memory fields =
            ['"other":""', '"stopedAt":"script/a"', '"stoppedAt":null', '"stoppedAt":0', '"stoppedAt":"\\n"'];
        for (uint256 i = 0; i < 2 * fields.length; i++) {
            string memory field = fields[i / 2];
            prepare("no-stop", i % 2 == 0);
            string memory path = string.concat(dir("no-stop"), "/summary.json");
            vm.writeFile(path, vm.replace(vm.readFile(path), '"stoppedAt":""', field));
            Vm.FfiResult memory result = propose("no-stop");
            assertEq(result.exitCode, 1, field);
            assertStopRefused(result);
            assertFalse(vm.exists(string.concat(stub("no-stop"), "/argv.log")), "no check and no key");
            assertFalse(posted("no-stop", 0), "nothing proposed");

            result = summarize("no-stop", "zerog", dir("no-stop"));
            assertEq(result.exitCode, 1, string.concat("summary: ", field));
            assertStopRefused(result);
            result = stopLine("no-stop");
            assertEq(result.exitCode, 1, string.concat("stop line: ", field));
            assertStopRefused(result);
        }
    }

    /// The script's own message, and no `jq` error.
    function assertStopRefused(Vm.FfiResult memory result) internal pure {
        assertTrue(vm.contains(string(result.stderr), "stoppedAt is missing, not a string"), string(result.stderr));
        assertFalse(vm.contains(string(result.stderr), "jq: error"), string(result.stderr));
    }

    /// A stop without a `stopReason` is still refused, naming the script.
    function testAStopWithoutAReasonIsRefused() external {
        prepareStopped("no-reason", true, "script/20990103-c.s.sol", "");
        string memory path = string.concat(dir("no-reason"), "/summary.json");
        vm.writeFile(path, vm.replace(vm.readFile(path), ',"stopReason":"0x"', ""));
        assertFalse(vm.contains(vm.readFile(path), "stopReason"), "no stop reason");
        Vm.FfiResult memory result = propose("no-reason");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(
            vm.contains(string(result.stderr), "Stopped at `script/20990103-c.s.sol`: no revert data"),
            string(result.stderr)
        );
        assertFalse(posted("no-reason", 0), "nothing proposed");
    }

    /// A part file whose `meta.name` is missing, not a string or blank, also a later one, is refused before any check,
    /// key or grant.
    function testAPartWithoutANameIsRefused() external {
        string[5] memory parts = [
            '{"transactions":[]}',
            '{"meta":{"name":null}}',
            '{"meta":{"name":0}}',
            '{"meta":{"name":""}}',
            '{"meta":{"name":" \\n"}}'
        ];
        for (uint256 i = 0; i < parts.length; i++) {
            prepare("no-name", true);
            vm.writeFile(string.concat(dir("no-name"), "/part-1.json"), parts[i]);
            Vm.FfiResult memory result = propose("no-name");
            assertEq(result.exitCode, 1, parts[i]);
            assertTrue(
                vm.contains(string(result.stderr), "meta.name of part-1.json is missing, not a string or blank"),
                string(result.stderr)
            );
            assertFalse(vm.exists(string.concat(stub("no-name"), "/argv.log")), "no check and no key");
            assertFalse(posted("no-name", 0), "nothing proposed");
        }
    }

    /// An `AUTHOR_SCRIPT` that is not a script of `script/` is refused before forge runs: forge would take an option
    /// for itself and exit 0 without verifying.
    function testAnAuthorScriptOutsideScriptIsRefused() external {
        string[5] memory values = [
            "--help", "src/Another.sol", "script/../src/Another.sol", "script/Another.sol --help", "script/another.sh"
        ];
        for (uint256 i = 0; i < values.length; i++) {
            prepare("author-script", true);
            sOverride = "AUTHOR_SCRIPT";
            sOverrideValue = values[i];
            Vm.FfiResult memory result = propose("author-script");
            sOverride = "";
            assertEq(result.exitCode, 1, values[i]);
            assertTrue(vm.contains(string(result.stderr), "AUTHOR_SCRIPT is not script/"), string(result.stderr));
            assertFalse(vm.exists(string.concat(stub("author-script"), "/argv.log")), "forge did not run");
            assertFalse(posted("author-script", 0), "nothing proposed");
        }
    }

    /// `prefix` followed by `x` up to `length` characters.
    function padded(string memory prefix, uint256 length) internal pure returns (string memory) {
        bytes memory result = bytes(prefix);
        while (result.length < length) {
            result = bytes.concat(result, "x");
        }
        return string(result);
    }

    /// The note of the proposal `k` the run under `name` posted.
    function postedNote(string memory name, uint256 k) internal view returns (string memory) {
        return vm.parseJsonString(vm.readFile(string.concat(stub(name), "/posted-", vm.toString(k), ".json")), ".notes");
    }

    /// A transaction name of up to 200 characters is the proposal's note. A longer one, which the Safe service does not
    /// take as a note, gives way to the transaction's migration count and the run's link, or the count alone when
    /// that does not fit or there is no run; the record and the job summary say which proposals that was.
    function testANameOverTheNoteLimitFallsBackToTheMigrationCount() external {
        string memory prefix = "ST0x pending migrations 1 of 2: 1 ";
        prepare("long", true);
        writePart("long", 0, padded(prefix, 200), "first");
        sOriginUrl = "https://github.test/runs/1";
        Vm.FfiResult memory result = propose("long");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertEq(postedNote("long", 0), padded(prefix, 200), "200 characters fit");
        assertFalse(vm.parseJsonBool(proposals("long"), "[0].notesShortened"), "not shortened");

        prepare("long", true);
        writePart("long", 0, padded(prefix, 201), "first");
        result = propose("long");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertEq(
            postedNote("long", 0),
            "ST0x pending migrations 1 of 2: 1 migration, listed at https://github.test/runs/1",
            "the count and the run"
        );
        assertEq(postedNote("long", 1), "ST0x pending migrations 2 of 2: 1-2 20990102-b", "the next one in full");
        assertTrue(vm.parseJsonBool(proposals("long"), "[0].notesShortened"), "the first shortened");
        assertFalse(vm.parseJsonBool(proposals("long"), "[1].notesShortened"), "the second not");
        string memory out = string(summarize("long", "zerog", dir("long")).stdout);
        assertTrue(
            vm.contains(
                out,
                "The note of nonce 9 gives the migration count, with the link to the run when it fits, instead of their list"
            ),
            out
        );
        assertFalse(vm.contains(out, "The note of nonce 10"), out);

        prepare("long", true);
        writePart("long", 0, padded(prefix, 201), "first");
        vm.writeFile(string.concat(stub("long"), "/post-status-0"), "400");
        result = propose("long");
        assertEq(result.exitCode, 1, "refused");
        assertEq(vm.parseJsonString(proposals("long"), "[0].state"), "refused", "the first refused");
        out = string(summarize("long", "zerog", dir("long")).stdout);
        assertFalse(vm.contains(out, "The note of nonce 9"), out);

        // Each count is of its own transaction's migrations.
        prepare("long", true);
        groupThree("long");
        writePart("long", 0, padded("ST0x pending migrations 1 of 2: 1-2 ", 201), "first");
        writePart("long", 1, padded("ST0x pending migrations 2 of 2: 1-4 ", 201), "second");
        result = propose("long");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertEq(
            postedNote("long", 0),
            "ST0x pending migrations 1 of 2: 2 migrations, listed at https://github.test/runs/1",
            "two in the first"
        );
        assertEq(
            postedNote("long", 1),
            "ST0x pending migrations 2 of 2: 1 migration, listed at https://github.test/runs/1",
            "one in the second"
        );

        prepare("long", true);
        writePart("long", 0, padded(prefix, 201), "first");
        sOriginUrl = padded("https://github.test/runs/", 160);
        result = propose("long");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertEq(postedNote("long", 0), "ST0x pending migrations 1 of 2: 1 migration", "a link that does not fit");

        prepare("long", true);
        writePart("long", 0, padded(prefix, 201), "first");
        sOriginUrl = "";
        result = propose("long");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertEq(postedNote("long", 0), "ST0x pending migrations 1 of 2: 1 migration", "no run");
    }

    /// `verify` and then `checkProposal` run before anything reaches Google, with the live queue and without the
    /// Google credentials or a Safe API key in their environment; when either fails, nothing reaches Google and
    /// nothing is proposed.
    function testVerifyAndCheckProposalRunBeforeGoogle() external {
        prepare("checks", true);
        Vm.FfiResult memory result = propose("checks");
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory argv = vm.readFile(string.concat(stub("checks"), "/argv.log"));
        string[] memory afterVerify = vm.split(argv, "verify(string)");
        assertEq(afterVerify.length, 2, "verify once");
        assertTrue(vm.contains(argv, "script/ProposePendingBundles.sol --sig verify(string)"), "the default author's");
        assertTrue(vm.contains(argv, "script/SafeProposer.sol --sig checkProposal(string)"), "the proposer's own");
        string[] memory afterCheck = vm.split(afterVerify[1], "checkProposal(string)");
        assertEq(afterCheck.length, 2, "checkProposal once, after verify");
        assertFalse(vm.contains(afterVerify[0], "gcloud "), "nothing from Google before verify");
        assertFalse(vm.contains(afterCheck[0], "gcloud "), "nor before checkProposal");
        assertFalse(vm.contains(afterCheck[0], "googleapis"), "no Google API call either");
        assertTrue(vm.contains(afterCheck[1], "gcloud auth print-access-token"), "but after both");

        string[2] memory names = ["verify", "checkProposal"];
        for (uint256 i = 0; i < names.length; i++) {
            prepare("checks", true);
            vm.writeFile(string.concat(stub("checks"), "/forge-", names[i], "-status"), "1");
            result = propose("checks");
            assertEq(result.exitCode, 1, names[i]);
            argv = vm.readFile(string.concat(stub("checks"), "/argv.log"));
            assertFalse(vm.contains(argv, "gcloud "), "nothing from Google");
            assertFalse(vm.contains(argv, "googleapis"), "no Google API call");
            assertFalse(posted("checks", 0), "nothing proposed");
        }
    }

    /// Reverts if `secret` is in any file under `name`'s stub directory or its record, or in `result`'s output.
    function assertNowhere(string memory name, Vm.FfiResult memory result, string memory secret) internal {
        string[3] memory files = ["/argv.log", "/requests.log", "/queue-reads.log"];
        for (uint256 i = 0; i < files.length; i++) {
            assertFalse(vm.contains(vm.readFile(string.concat(stub(name), files[i])), secret), files[i]);
        }
        assertFalse(vm.contains(string(result.stdout), secret), "not in the output");
        assertFalse(vm.contains(string(result.stderr), secret), "not in the error output");
        assertFalse(vm.contains(proposals(name), secret), "not in the record");
        Vm.FfiResult memory summary = summarize(name, "zerog", dir(name));
        assertFalse(vm.contains(string(summary.stdout), secret), "not in the job summary");
    }

    /// The access token and the Safe API key reach no command line, no request URL, no output, no record and no job
    /// summary, also under `bash -x`: the stand-ins log their arguments and the requests, and neither is in any.
    /// Forge and the queue reader never get the Google credentials, and neither they, cast nor curl get the
    /// workflow's `SAFE_API_READ_KEY`: their stand-ins fail if they do.
    function testTheTokenAndTheApiKeyReachNoArgumentOrOutput() external {
        prepare("argv", true);
        Vm.FfiResult memory result = propose("argv");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertNowhere("argv", result, TOKEN);
        assertNowhere("argv", result, API_KEY);
        assertSignedBy(vm.readFile(string.concat(stub("argv"), "/posted-0.json")), FIRST);

        prepare("traced", true);
        result = proposeTraced("traced", new string[](0), true);
        assertEq(result.exitCode, 0, string(result.stderr));
        assertNowhere("traced", result, TOKEN);
        assertNowhere("traced", result, API_KEY);
        assertTrue(posted("traced", 1), "both proposed");
    }

    /// The access token goes with every Google call and nowhere else; the Safe API key from Secret Manager goes with
    /// every request to the Safe Queue Service and with the queue read before the first POST. The queue reads before
    /// the grant get the read-only key, and every read is of the Safe named in the summary.
    function testEachKeyGoesOnlyWhereItBelongs() external {
        prepare("auth", true);
        Vm.FfiResult memory result = propose("auth");
        assertEq(result.exitCode, 0, string(result.stderr));
        string[] memory requests = vm.split(vm.readFile(string.concat(stub("auth"), "/requests.log")), "\n");
        uint256 toSafe = 0;
        uint256 toGoogle = 0;
        for (uint256 i = 0; i < requests.length; i++) {
            if (bytes(requests[i]).length == 0 || vm.contains(requests[i], "SIGN ")) continue;
            bool safeService = vm.contains(requests[i], " https://queue.test/");
            bool google = vm.contains(requests[i], ".googleapis.com/");
            assertTrue(safeService || google, requests[i]);
            assertTrue(vm.contains(requests[i], safeService ? " auth" : " google"), requests[i]);
            if (safeService) toSafe++;
            else toGoogle++;
        }
        assertGt(toSafe, 0, "requests to the Queue Service");
        assertEq(toGoogle, 4, "the public key, the secret and two signatures");
        string[] memory reads = vm.split(vm.readFile(string.concat(stub("auth"), "/queue-reads.log")), "\n");
        assertEq(reads.length, 4, "three queue reads");
        assertEq(reads[0], string.concat("safe-queue ", vm.toString(SAFE), " read-key"), reads[0]);
        assertEq(reads[1], string.concat("safe-queue ", vm.toString(SAFE), " read-key"), reads[1]);
        assertEq(reads[2], string.concat("safe-queue ", vm.toString(SAFE), " api-key"), reads[2]);
    }

    /// A queue the reader refuses proposes nothing.
    function testARefusedQueueReadProposesNothing() external {
        prepare("unread", true);
        vm.writeFile(string.concat(stub("unread"), "/queue-exit"), "1");
        Vm.FfiResult memory result = propose("unread");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(
            vm.contains(string(result.stderr), "could not read the Safe's queue: nothing proposed"),
            string(result.stderr)
        );
        assertFalse(posted("unread", 0), "nothing proposed");
        assertFalse(
            vm.contains(vm.readFile(string.concat(stub("unread"), "/argv.log")), "--sig verify(string)"), "no verify"
        );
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
        writeQueue("queue", nonces, hashes);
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
        vm.writeFile(string.concat(stub("during"), "/queue-after-verify.json"), queue(nonces, hashes));
        Vm.FfiResult memory result = propose("during");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "queue changed"), string(result.stderr));
        assertFalse(posted("during", 0), "nothing proposed");
        string memory reads = vm.readFile(string.concat(stub("during"), "/queue-reads.log"));
        assertEq(vm.split(reads, "safe-queue ").length, 3, "the queue read before and after verify");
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
        vm.writeFile(string.concat(stub("before-post"), "/queue-after-check.json"), queue(nonces, hashes));
        Vm.FfiResult memory result = propose("before-post");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "queue changed"), string(result.stderr));
        assertEq(
            vm.split(
                vm.readFile(string.concat(stub("before-post"), "/argv.log")), "proposerSignature(bytes32,bytes,address)"
            )
            .length,
            3,
            "both signed first"
        );
        string memory requests = vm.readFile(string.concat(stub("before-post"), "/requests.log"));
        assertFalse(vm.contains(requests, "POST https://queue.test/"), "no POST");
        string memory reads = vm.readFile(string.concat(stub("before-post"), "/queue-reads.log"));
        assertEq(vm.split(reads, "safe-queue ").length, 4, "the queue read last before the POST");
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
        assertFalse(vm.contains(argv, "gcloud "), "nothing from Google");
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
    /// request, no forge and no cast. A changed part file changes it; a missing directory and any other argument
    /// are refused.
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
        string[] memory bare = new string[](1);
        bare[0] = "--digest";
        Vm.FfiResult memory refused = proposeScript("digest-mode", bare);
        assertEq(refused.exitCode, 2, "a directory is required");
        assertTrue(vm.contains(string(refused.stderr), "usage:"), string(refused.stderr));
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
            assertFalse(vm.exists(string.concat(stub("digest"), "/argv.log")), "no check and nothing from Google");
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
        assertEq(vm.split(log, "POST https://queue.test/").length, 2, "one POST");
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
        assertEq(
            vm.split(vm.readFile(string.concat(stub("lost"), "/requests.log")), "POST https://queue.test/").length,
            2,
            "one POST"
        );
    }

    /// A summary without a `partNonces` array is malformed, not one with nothing to propose: proposing and the
    /// summary both fail on it.
    function testASummaryWithoutPartNoncesFails() external {
        prepare("malformed", true);
        string memory path = string.concat(dir("malformed"), "/summary.json");
        vm.writeFile(path, vm.replace(vm.readFile(path), '"partNonces":[9,10],', ""));
        Vm.FfiResult memory result = propose("malformed");
        assertEq(result.exitCode, 1, "proposing fails");
        assertTrue(vm.contains(string(result.stderr), "partNonces is missing or not an array"), string(result.stderr));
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

    function summarize(string memory name, string memory first, string memory second)
        internal
        returns (Vm.FfiResult memory)
    {
        string[] memory base = env(name);
        // The workflow's summary steps get no read-only key.
        base[29] = "SAFE_API_READ_KEY=";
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

    /// `name`'s summary and part names with three migrations instead: `20990101-a` of two calls and `20990102-b` of
    /// one in the first transaction, `20990103-c` of four in the second.
    function groupThree(string memory name) internal {
        string memory path = string.concat(dir(name), "/summary.json");
        vm.writeFile(
            path,
            vm.replace(
                vm.readFile(path),
                string.concat(
                    '"migrations":["script/20990101-a.s.sol","script/20990102-b.s.sol"],',
                    '"migrationParts":[0,1],"migrationCalls":[3,2]'
                ),
                string.concat(
                    '"migrations":["script/20990101-a.s.sol","script/20990102-b.s.sol","script/20990103-c.s.sol"],',
                    '"migrationParts":[0,0,1],"migrationCalls":[2,1,4]'
                )
            )
        );
        writePart(name, 0, "ST0x pending migrations 1 of 2: 1-2 20990101-a; 3 20990102-b", "first");
        writePart(name, 1, "ST0x pending migrations 2 of 2: 1-4 20990103-c", "second");
    }

    /// The Migrations column lists each transaction's migrations in order, each with the positions of its calls among
    /// the transaction's calls, as its Transaction Builder name does.
    function testTheMigrationsColumnListsThePositionsOfTheirCalls() external {
        prepare("positions", true);
        groupThree("positions");
        Vm.FfiResult memory result = summarize("positions", "zerog", dir("positions"));
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory out = string(result.stdout);
        assertTrue(vm.contains(out, "` | 1 | 1-2 20990101-a<br>3 20990102-b |\n"), out);
        assertTrue(vm.contains(out, "` | 2 | 1-4 20990103-c |"), out);
    }

    /// The Migrations column is the list in each transaction's part file name, which `verify` checks, so it shows
    /// what the Transaction Builder title and the note show even where `summary.json` would read otherwise.
    function testTheMigrationsColumnIsThePartName() external {
        prepare("part-name", true);
        writePart("part-name", 0, "ST0x pending migrations 1 of 2: 1-2 20990101-x; 3 20990109-y", "first");
        Vm.FfiResult memory result = summarize("part-name", "zerog", dir("part-name"));
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory out = string(result.stdout);
        assertTrue(vm.contains(out, "` | 1 | 1-2 20990101-x<br>3 20990109-y |\n"), out);
        assertTrue(vm.contains(out, "` | 2 | 1-2 20990102-b |"), out);
    }

    function stopLine(string memory name) internal returns (Vm.FfiResult memory) {
        string[] memory base = env(name);
        base[29] = "SAFE_API_READ_KEY=";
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
        string memory table = string.concat(
            "| Nonce | SafeTxHash | Gas estimate (budget 15099494) | Migrations |\n",
            "| --- | --- | --- | --- |\n",
            "| 9 | `",
            vm.toString(FIRST),
            "` | 1 | 1-3 20990101-a |\n",
            "| 10 | `",
            vm.toString(SECOND),
            "` | 2 | 1-2 20990102-b |\n"
        );
        assertTrue(vm.contains(out, table), out);
        assertTrue(vm.contains(out, "Stopped at `script/20990103-c.s.sol`: 0x12345678"), out);

        prepare("pending-none", false);
        result = summarize("pending-none", "zerog", dir("pending-none"));
        assertEq(result.exitCode, 0, string(result.stderr));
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

    /// The summary names the commit the run was on and, with it, the variables the network alias and the queue read
    /// need, the commands that check the transactions before signing, reading the queue at the recorded rainix, and the
    /// warning against `run-script` while they are queued; without a commit it has none of them.
    function testTheSummaryShowsTheCommit() external {
        prepare("commit", true);
        Vm.FfiResult memory result = summarize("commit", "zerog", dir("commit"));
        assertEq(result.exitCode, 0, string(result.stderr));
        assertFalse(vm.contains(string(result.stdout), "Commit:"), string(result.stdout));
        assertFalse(vm.contains(string(result.stdout), "verify(string)"), string(result.stdout));

        string memory path = string.concat(dir("commit"), "/summary.json");
        string memory commit = "0123456789abcdef0123456789abcdef01234567";
        string memory rainix = "47ce39b1729b2991d02388042a077733cd3c31c4";
        vm.writeFile(
            path,
            vm.replace(
                vm.readFile(path),
                '{"chainId"',
                string.concat('{"commit":"', commit, '","rainix":"', rainix, '","chainId"')
            )
        );
        result = summarize("commit", "zerog", dir("commit"));
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory out = string(result.stdout);
        assertTrue(vm.contains(out, string.concat("Commit: `", commit, "`.")), out);
        string memory steps = string.concat(
            "Before the first of these executes, check every one of them, from a clone of this repo:\n\n",
            "Set `ZEROG_RPC_URL` (and `SAFE_API_KEY`, a read-only Safe API key, if the keyless queue read is",
            " refused).\n\n",
            "1. `git checkout ",
            commit,
            "`\n",
            "2. `nix develop --command forge soldeer install`\n",
            "3. `nix develop --command forge build script`\n",
            "4. `unzip -o pending-bundles-zerog.zip -d out/pending-bundles` (the run's artifact)\n",
            "5. `nix develop github:rainlanguage/rainix/",
            rainix,
            "#sol-shell -c rainix-static safe-queue zerog ",
            vm.toString(SAFE),
            " out/safe-queue.json`\n",
            "6. `SAFE_QUEUE=out/safe-queue.json nix develop --command forge script script/ProposePendingBundles.sol",
            " --rpc-url zerog --sig 'verify(string)' out/pending-bundles/16661`\n",
            "7. Compare the device only with the `SIGN THIS` lines it logs.\n\n",
            "A local `run()` rewrites `out/pending-bundles/16661`: unzip again after one. Do not use `run-script` on",
            " this chain while these are queued: it reads the queue from another Safe service and can author a",
            " migration again."
        );
        assertTrue(vm.contains(out, steps), out);
    }

    /// A summary with a commit but no rainix revision cannot say which reader read the queue: it prints no signer
    /// steps, says the transactions must not be signed from it, and fails.
    function testASummaryWithACommitButNoRainixHasNoSignerSteps() external {
        prepare("no-rainix", true);
        string memory path = string.concat(dir("no-rainix"), "/summary.json");
        vm.writeFile(
            path,
            vm.replace(
                vm.readFile(path), '{"chainId"', '{"commit":"0123456789abcdef0123456789abcdef01234567","chainId"'
            )
        );
        Vm.FfiResult memory result = summarize("no-rainix", "zerog", dir("no-rainix"));
        string memory out = string(result.stdout);
        assertTrue(result.exitCode != 0, out);
        assertFalse(vm.contains(out, "rainix/#sol-shell"), out);
        assertFalse(vm.contains(out, "verify(string)"), out);
        assertTrue(
            vm.contains(
                out,
                "This summary does not record the rainix revision that read the queue: do not sign these transactions"
                " from it."
            ),
            out
        );
    }

    /// Each proposal's record holds what a watcher needs to check offline that the proposer made it: the chain, the
    /// Safe, the nonce, the hash, the proposer and its signature, which recovers the proposer from the hash, with the
    /// commit and the run; the job summary shows them.
    function testTheRecordHoldsWhatAWatcherChecks() external {
        prepare("record", true);
        string memory path = string.concat(dir("record"), "/summary.json");
        string memory commit = "0123456789abcdef0123456789abcdef01234567";
        vm.writeFile(
            path, vm.replace(vm.readFile(path), '{"chainId"', string.concat('{"commit":"', commit, '","chainId"'))
        );
        sOriginUrl = "https://github.test/runs/7";
        Vm.FfiResult memory result = propose("record");
        sOriginUrl = "";
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory record = proposals("record");
        bytes32[2] memory hashes = [FIRST, SECOND];
        for (uint256 k = 0; k < 2; k++) {
            string memory at = string.concat("[", vm.toString(k), "]");
            assertEq(vm.parseJsonUint(record, string.concat(at, ".chainId")), 16661, "chain");
            assertEq(vm.parseJsonAddress(record, string.concat(at, ".safe")), SAFE, "Safe");
            assertEq(vm.parseJsonUint(record, string.concat(at, ".nonce")), 9 + k, "nonce");
            assertEq(vm.parseJsonBytes32(record, string.concat(at, ".safeTxHash")), hashes[k], "hash");
            assertEq(vm.parseJsonAddress(record, string.concat(at, ".proposer")), sProposer.addr, "proposer");
            assertEq(vm.parseJsonString(record, string.concat(at, ".commit")), commit, "commit");
            assertEq(vm.parseJsonString(record, string.concat(at, ".runUrl")), "https://github.test/runs/7", "run");
            bytes memory signature = vm.parseJsonBytes(record, string.concat(at, ".signature"));
            assertEq(recovered(hashes[k], signature), sProposer.addr, "the signature recovers the proposer");
        }
        string memory summaryOut = string(summarize("record", "zerog", dir("record")).stdout);
        assertTrue(vm.contains(summaryOut, vm.toString(sProposer.addr)), summaryOut);
        assertTrue(vm.contains(summaryOut, vm.parseJsonString(record, "[1].signature")), summaryOut);
        assertTrue(vm.contains(summaryOut, "https://github.test/runs/7"), summaryOut);
    }

    function recovered(bytes32 hash, bytes memory signature) internal pure returns (address) {
        assertEq(signature.length, 65, "r, s and v");
        bytes32 r;
        bytes32 s;
        assembly ("memory-safe") {
            r := mload(add(signature, 0x20))
            s := mload(add(signature, 0x40))
        }
        assertLe(uint256(s), LibProposerSignature.N / 2, "low s");
        return ecrecover(hash, uint8(signature[64]), r, s);
    }

    /// Reverts unless `name`'s run asked for no grant, had nothing signed, read no Safe API key and proposed nothing.
    function assertNothingGranted(string memory name, bool requested) internal view {
        string memory argv = vm.readFile(string.concat(stub(name), "/argv.log"));
        assertEq(vm.contains(argv, "gcloud pam grants create"), requested, "a grant requested");
        string memory requests = vm.exists(string.concat(stub(name), "/requests.log"))
            ? vm.readFile(string.concat(stub(name), "/requests.log"))
            : "";
        assertFalse(vm.contains(requests, "SIGN "), "nothing signed");
        assertFalse(vm.contains(requests, "secretmanager"), "no Safe API key read");
        assertFalse(vm.contains(requests, "POST https://queue.test/"), "no POST");
        assertFalse(posted(name, 0), "nothing proposed");
    }

    /// A KMS key version whose address is not `SAFE_PROPOSER_ADDRESS`, or that is not a secp256k1 signing key, or
    /// whose public key cannot be read, stops the run before any grant is asked for.
    function testAnotherKeyRequestsNoGrant() external {
        prepare("other-key", true);
        sExpectedProposer = vm.toString(vm.createWallet("expected").addr);
        Vm.FfiResult memory result = propose("other-key");
        sExpectedProposer = vm.toString(sProposer.addr);
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "UnexpectedProposer"), string(result.stderr));
        assertTrue(vm.contains(string(result.stderr), "SafeProposer refused the KMS public key"), string(result.stderr));
        assertNothingGranted("other-key", false);

        prepare("other-key", true);
        string memory path = string.concat(stub("other-key"), "/kms-public-key.json");
        vm.writeFile(path, vm.replace(vm.readFile(path), "EC_SIGN_SECP256K1_SHA256", "EC_SIGN_P256_SHA256"));
        result = propose("other-key");
        assertEq(result.exitCode, 1, "another algorithm");
        assertTrue(vm.contains(string(result.stderr), "EC_SIGN_SECP256K1_SHA256 public key"), string(result.stderr));
        assertNothingGranted("other-key", false);

        prepare("other-key", true);
        vm.writeFile(string.concat(stub("other-key"), "/kms-public-key-status"), "403");
        result = propose("other-key");
        assertEq(result.exitCode, 1, "unreadable");
        assertTrue(vm.contains(string(result.stderr), "(HTTP 403)"), string(result.stderr));
        assertNothingGranted("other-key", false);

        prepare("other-key", true);
        vm.writeFile(string.concat(stub("other-key"), "/token-exit"), "");
        result = propose("other-key");
        assertEq(result.exitCode, 1, "not signed in");
        assertTrue(vm.contains(string(result.stderr), "Could not get a Google access token"), string(result.stderr));
        assertNothingGranted("other-key", false);
    }

    /// A grant an approver denies, one that expires unapproved, one ending, ended or withdrawn, a wait past the
    /// timeout and a grant that cannot be read each stop the run, saying which, with nothing signed, no Safe API key
    /// read and nothing proposed.
    function testAGrantThatDoesNotTurnActiveProposesNothing() external {
        string[9] memory states = [
            "DENIED",
            "EXPIRED",
            "WITHDRAWN",
            "ENDED",
            "REVOKED",
            "ACTIVATION_FAILED",
            "REVOKING",
            "WITHDRAWING",
            "PAUSED"
        ];
        string[9] memory messages = [
            "An approver denied the grant",
            "expired before an approver approved it",
            "was withdrawn: nothing proposed",
            "ended at its duration: nothing proposed",
            "An approver revoked the grant",
            "PAM could not activate the grant",
            "is ending (REVOKING): nothing proposed",
            "is ending (WITHDRAWING): nothing proposed",
            "a state this script does not know, PAUSED"
        ];
        for (uint256 i = 0; i < states.length; i++) {
            prepare("grant", true);
            vm.writeFile(
                string.concat(stub("grant"), "/grant-states"), string.concat("APPROVAL_AWAITED\n", states[i], "\n")
            );
            Vm.FfiResult memory result = propose("grant");
            assertEq(result.exitCode, 1, states[i]);
            assertTrue(vm.contains(string(result.stderr), messages[i]), string(result.stderr));
            assertNothingGranted("grant", true);
        }

        prepare("grant", true);
        vm.writeFile(string.concat(stub("grant"), "/grant-states"), "APPROVAL_AWAITED\n");
        sPamTimeout = "0";
        Vm.FfiResult memory timedOut = propose("grant");
        sPamTimeout = "60";
        assertEq(timedOut.exitCode, 1, "timed out");
        assertTrue(vm.contains(string(timedOut.stderr), "No approval of the grant"), string(timedOut.stderr));
        assertNothingGranted("grant", true);

        prepare("grant", true);
        vm.writeFile(string.concat(stub("grant"), "/grant-describe-exit"), "");
        Vm.FfiResult memory unread = propose("grant");
        assertEq(unread.exitCode, 1, "unreadable");
        assertTrue(vm.contains(string(unread.stderr), "10 times in a row"), string(unread.stderr));
        assertNothingGranted("grant", true);
    }

    /// The grant is asked for with the entitlement for 30 minutes, the default, and its justification names the
    /// commit, the run and each transaction's network, nonce and hash.
    function testTheGrantJustificationNamesTheRun() external {
        prepare("justify", true);
        string memory path = string.concat(dir("justify"), "/summary.json");
        string memory commit = "0123456789abcdef0123456789abcdef01234567";
        vm.writeFile(
            path, vm.replace(vm.readFile(path), '{"chainId"', string.concat('{"commit":"', commit, '","chainId"'))
        );
        sOriginUrl = "https://github.test/runs/7";
        Vm.FfiResult memory result = propose("justify");
        sOriginUrl = "";
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory argv = vm.readFile(string.concat(stub("justify"), "/argv.log"));
        assertTrue(
            vm.contains(
                argv,
                string.concat("gcloud pam grants create --entitlement=", ENTITLEMENT, " --requested-duration=1800s")
            ),
            argv
        );
        string memory justification = vm.readFile(string.concat(stub("justify"), "/justification"));
        string[4] memory named = [
            string.concat("Commit: ", commit),
            "Run: https://github.test/runs/7",
            string.concat("stub-rpc nonce 9 ", vm.toString(FIRST)),
            string.concat("stub-rpc nonce 10 ", vm.toString(SECOND))
        ];
        for (uint256 i = 0; i < named.length; i++) {
            assertTrue(vm.contains(justification, named[i]), named[i]);
        }
    }

    /// A setting that is missing or malformed stops the run before anything is read, naming it.
    function testAMissingSettingProposesNothing() external {
        string[4] memory names =
            ["SAFE_PROPOSER_KMS_KEY", "SAFE_PROPOSER_PAM_ENTITLEMENT", "SAFE_PROPOSER_ADDRESS", "SAFE_API_KEY_SECRET"];
        for (uint256 i = 0; i < names.length; i++) {
            prepare("settings", true);
            sOverride = names[i];
            sOverrideValue = "";
            Vm.FfiResult memory missing = propose("settings");
            sOverrideValue = "projects/x";
            Vm.FfiResult memory malformed = propose("settings");
            sOverride = "";
            assertEq(missing.exitCode, 1, names[i]);
            assertTrue(
                vm.contains(string(missing.stderr), string.concat(names[i], " is not set")), string(missing.stderr)
            );
            assertEq(malformed.exitCode, 1, names[i]);
            assertTrue(
                vm.contains(string(malformed.stderr), string.concat(names[i], " is not ")), string(malformed.stderr)
            );
            assertFalse(vm.exists(string.concat(stub("settings"), "/argv.log")), "nothing run");
            assertFalse(vm.exists(string.concat(stub("settings"), "/requests.log")), "nothing requested");
        }
    }

    /// A KMS signature `SafeProposer` does not recover to the proposer stops the run before the first POST: every
    /// transaction is signed and recovered first.
    function testASignatureThatDoesNotRecoverProposesNothing() external {
        prepare("unrecovered", true);
        string memory hex_ = vm.replace(vm.toString(SECOND), "0x", "");
        vm.writeFile(string.concat(stub("unrecovered"), "/kms-sig-", hex_, ".der"), "00");
        Vm.FfiResult memory result = propose("unrecovered");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "ProposerNotRecovered"), string(result.stderr));
        assertTrue(vm.contains(string(result.stderr), "SafeProposer refused the KMS signature"), string(result.stderr));
        assertFalse(
            vm.contains(vm.readFile(string.concat(stub("unrecovered"), "/requests.log")), "POST https://queue.test/"),
            "no POST"
        );
        assertFalse(posted("unrecovered", 0), "nothing proposed");
    }

    /// With the real `SafeProposer` turning what KMS returns into signatures, a low-s and a high-s DER signature both
    /// become `r || s || v` that recover the proposer from the hash.
    function testSafeProposerTurnsKmsSignaturesIntoSafeSignatures() external {
        prepare("real", true);
        vm.writeFile(string.concat(stub("real"), "/real-forge"), "");
        Vm.FfiResult memory result = propose("real");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertSignedBy(vm.readFile(string.concat(stub("real"), "/posted-0.json")), FIRST);
        assertSignedBy(vm.readFile(string.concat(stub("real"), "/posted-1.json")), SECOND);
        assertEq(
            vm.parseJsonBytes(vm.readFile(string.concat(stub("real"), "/posted-1.json")), ".signatures[0]"),
            vm.parseBytes(vm.readFile(string.concat(stub("real"), "/sig-", vm.replace(vm.toString(SECOND), "0x", "")))),
            "the low-s form of the high-s DER"
        );
    }

    /// A grant of the entitlement already open, approved, awaiting approval or still ending, stops the run before it
    /// asks for another, naming it and what the operator does.
    function testAnOpenGrantIsNamedWithWhatToDo() external {
        string[4] memory states = ["APPROVAL_AWAITED", "ACTIVE", "REVOKING", "WITHDRAWING"];
        for (uint256 i = 0; i < states.length; i++) {
            prepare("open", true);
            vm.writeFile(
                string.concat(stub("open"), "/open-grants"),
                string.concat(ENTITLEMENT, "/grants/earlier\tENDED\n", ENTITLEMENT, "/grants/open\t", states[i], "\n")
            );
            Vm.FfiResult memory result = propose("open");
            assertEq(result.exitCode, 1, states[i]);
            assertTrue(
                vm.contains(
                    string(result.stderr),
                    string.concat("already open: ", ENTITLEMENT, "/grants/open (", states[i], ")")
                ),
                string(result.stderr)
            );
            assertTrue(vm.contains(string(result.stderr), "then dispatch again"), string(result.stderr));
            assertEq(vm.contains(string(result.stderr), "wait a moment"), i >= 2, string(result.stderr));
            assertNothingGranted("open", false);
            assertFalse(vm.contains(vm.readFile(string.concat(stub("open"), "/argv.log")), "withdraw"), "not touched");
            assertFalse(vm.exists(grantFile("open")), "not taken as this run's");
        }
    }

    /// `name`'s run with `args` after the script, as the workflow's proposing job runs it.
    function proposeArgs(string memory name, string[] memory args) internal returns (Vm.FfiResult memory) {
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

    /// `--verified --expect-digest` the digest of `name`'s directory, then `extra`, then the network and directory.
    function verifiedArgs(string memory name, string[] memory extra) internal returns (string[] memory args) {
        string memory digest = digestOf(verifyOnly(name));
        args = new string[](5 + extra.length);
        args[0] = "--verified";
        args[1] = "--expect-digest";
        args[2] = digest;
        for (uint256 i = 0; i < extra.length; i++) {
            args[3 + i] = extra[i];
        }
        args[3 + extra.length] = "stub-rpc";
        args[4 + extra.length] = dir(name);
    }

    /// A run over several chains asks for one grant: `--check-only` checks a chain with nothing from Google,
    /// `--request-grant` asks once for every chain given, naming each chain's hashes, and `--grant` proposes
    /// each chain under that grant without asking for another.
    function testOneGrantServesEveryChain() external {
        prepare("chain-a", true);
        prepare("chain-b", true);
        string[] memory checkOnly = new string[](1);
        checkOnly[0] = "--check-only";
        Vm.FfiResult memory result = proposeArgs("chain-a", verifiedArgs("chain-a", checkOnly));
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory argv = vm.readFile(string.concat(stub("chain-a"), "/argv.log"));
        assertTrue(vm.contains(argv, "checkProposal(string)"), "checked");
        assertFalse(vm.contains(argv, "gcloud "), "nothing from Google");
        assertFalse(vm.exists(string.concat(dir("chain-a"), "/proposals.json")), "nothing recorded");

        string[] memory request = new string[](3);
        request[0] = "--request-grant";
        request[1] = string.concat("zerog:", dir("chain-a"));
        request[2] = string.concat("base:", dir("chain-b"));
        result = proposeArgs("chain-a", request);
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory grant = string.concat(ENTITLEMENT, "/grants/run-1");
        assertTrue(vm.contains(string(result.stdout), string.concat("Grant: ", grant)), string(result.stdout));
        assertEq(vm.trim(vm.readFile(grantFile("chain-a"))), grant, "the run's grant, kept as soon as requested");
        assertFalse(
            vm.contains(vm.readFile(string.concat(stub("chain-a"), "/argv.log")), "withdraw"), "kept for the chains"
        );
        string memory justification = vm.readFile(string.concat(stub("chain-a"), "/justification"));
        assertTrue(vm.contains(justification, string.concat("zerog nonce 9 ", vm.toString(FIRST))), justification);
        assertTrue(vm.contains(justification, string.concat("base nonce 9 ", vm.toString(FIRST))), justification);
        assertFalse(
            vm.contains(vm.readFile(string.concat(stub("chain-a"), "/requests.log")), "SIGN "), "nothing signed"
        );

        string[] memory withGrant = new string[](2);
        withGrant[0] = "--grant";
        withGrant[1] = grant;
        string[2] memory names = ["chain-a", "chain-b"];
        for (uint256 i = 0; i < names.length; i++) {
            string memory log = string.concat(stub(names[i]), "/argv.log");
            if (vm.exists(log)) vm.removeFile(log);
            // The grant the run asked for is active by now, seen from each chain.
            vm.writeFile(string.concat(stub(names[i]), "/grant-states"), "ACTIVE\n");
            result = proposeArgs(names[i], verifiedArgs(names[i], withGrant));
            assertEq(result.exitCode, 0, string(result.stderr));
            argv = vm.readFile(string.concat(stub(names[i]), "/argv.log"));
            assertFalse(vm.contains(argv, "gcloud pam grants create"), "no grant of its own");
            assertTrue(vm.contains(argv, string.concat("gcloud pam grants describe ", grant)), "the grant checked");
            assertSignedBy(vm.readFile(string.concat(stub(names[i]), "/posted-1.json")), SECOND);
        }
    }

    /// The justification names each chain's own nonces and hashes under its network, read from its own summary.
    function testTheJustificationTellsTheChainsApart() external {
        prepare("apart-a", true);
        prepare("apart-b", true);
        bytes32 otherFirst = keccak256("proposal at 20 on base");
        bytes32 otherSecond = keccak256("proposal at 21 on base");
        string memory path = string.concat(dir("apart-b"), "/summary.json");
        string memory summary = vm.replace(vm.readFile(path), '"partNonces":[9,10]', '"partNonces":[20,21]');
        summary = vm.replace(summary, vm.toString(FIRST), vm.toString(otherFirst));
        vm.writeFile(path, vm.replace(summary, vm.toString(SECOND), vm.toString(otherSecond)));
        string[] memory request = new string[](3);
        request[0] = "--request-grant";
        request[1] = string.concat("zerog:", dir("apart-a"));
        request[2] = string.concat("base:", dir("apart-b"));
        Vm.FfiResult memory result = proposeArgs("apart-a", request);
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory justification = vm.readFile(string.concat(stub("apart-a"), "/justification"));
        string[4] memory lines = [
            string.concat("zerog nonce 9 ", vm.toString(FIRST), "\n"),
            string.concat("zerog nonce 10 ", vm.toString(SECOND), "\n"),
            string.concat("base nonce 20 ", vm.toString(otherFirst), "\n"),
            string.concat("base nonce 21 ", vm.toString(otherSecond))
        ];
        for (uint256 i = 0; i < lines.length; i++) {
            assertTrue(vm.contains(justification, lines[i]), justification);
        }
        assertFalse(vm.contains(justification, "base nonce 9 "), justification);
        assertFalse(vm.contains(justification, "zerog nonce 20 "), justification);
        assertEq(vm.split(justification, vm.toString(FIRST)).length, 2, "the first chain's hash once");
    }

    /// `--grant` with a grant that is not active, or not of the entitlement, proposes nothing.
    function testAGrantGivenThatIsNotActiveProposesNothing() external {
        string[] memory withGrant = new string[](2);
        withGrant[0] = "--grant";
        withGrant[1] = string.concat(ENTITLEMENT, "/grants/run-1");
        prepare("given", true);
        vm.writeFile(string.concat(stub("given"), "/grant-states"), "ENDED\n");
        Vm.FfiResult memory result = proposeArgs("given", verifiedArgs("given", withGrant));
        assertEq(result.exitCode, 1, "ended");
        assertTrue(vm.contains(string(result.stderr), "is ENDED, not active"), string(result.stderr));
        assertNothingGranted("given", false);

        prepare("given", true);
        withGrant[1] = "projects/st0x-test/locations/global/entitlements/other/grants/run-1";
        result = proposeArgs("given", verifiedArgs("given", withGrant));
        assertEq(result.exitCode, 1, "another entitlement");
        assertTrue(
            vm.contains(string(result.stderr), "not a grant of SAFE_PROPOSER_PAM_ENTITLEMENT"), string(result.stderr)
        );
        assertNothingGranted("given", false);
    }

    /// Right after the grant turns active, KMS and Secret Manager may still refuse with PERMISSION_DENIED while the
    /// grant's conditioned bindings propagate: a 403 is tried again for five minutes, 31 tries 10 seconds apart by
    /// default, then stops the run, naming the binding condition to check. A 429 or a 5xx, which a read or a signature
    /// can be tried again after, is tried three times; any other error stops the run at once. Nothing is signed after
    /// a refused secret, and nothing is posted after a refused signature; one 503 only delays it.
    function testPermissionDeniedAndTransientErrorsAreTriedAgain() external {
        string[5] memory statuses = ["403", "503", "429", "000", "400"];
        uint256[5] memory tries = [uint256(31), 3, 3, 3, 1];
        for (uint256 i = 0; i < statuses.length; i++) {
            prepare("denied", true);
            vm.writeFile(string.concat(stub("denied"), "/kms-sign-status"), statuses[i]);
            Vm.FfiResult memory result = propose("denied");
            assertEq(result.exitCode, 1, statuses[i]);
            assertTrue(
                vm.contains(string(result.stderr), string.concat("(HTTP ", statuses[i], ")")), string(result.stderr)
            );
            assertEq(
                vm.contains(string(result.stderr), "the KMS binding's condition, which names the project by its id"),
                i == 0,
                string(result.stderr)
            );
            string memory requests = vm.readFile(string.concat(stub("denied"), "/requests.log"));
            assertEq(vm.split(requests, "SIGN ").length, tries[i] + 1, statuses[i]);
            assertFalse(vm.contains(requests, "POST https://queue.test/"), "no POST");
        }

        prepare("denied", true);
        vm.writeFile(string.concat(stub("denied"), "/kms-sign-status-once"), "503");
        Vm.FfiResult memory once = propose("denied");
        assertEq(once.exitCode, 0, string(once.stderr));
        assertEq(
            vm.split(vm.readFile(string.concat(stub("denied"), "/requests.log")), "SIGN ").length,
            4,
            "two signatures, one tried again"
        );
        assertTrue(posted("denied", 1), "both proposed");

        prepare("denied", true);
        vm.writeFile(string.concat(stub("denied"), "/secret-status"), "403");
        Vm.FfiResult memory refused = propose("denied");
        assertEq(refused.exitCode, 1, "secret refused");
        assertTrue(
            vm.contains(
                string(refused.stderr), "the Secret Manager binding's condition, which names the project by its number"
            ),
            string(refused.stderr)
        );
        string memory log = vm.readFile(string.concat(stub("denied"), "/requests.log"));
        assertEq(vm.split(log, "secretmanager.googleapis.com").length, 32, "31 secret reads");
        assertFalse(vm.contains(log, "SIGN "), "nothing signed");
    }

    /// A grant duration outside PAM's shortest and the entitlement's longest is refused before anything is read.
    function testTheGrantDurationIsBounded() external {
        string[3] memory values = ["1799", "3601", "1h"];
        for (uint256 i = 0; i < values.length; i++) {
            prepare("duration", true);
            sOverride = "SAFE_PROPOSER_GRANT_SECONDS";
            sOverrideValue = values[i];
            Vm.FfiResult memory result = propose("duration");
            sOverride = "";
            assertEq(result.exitCode, 1, values[i]);
            assertTrue(
                vm.contains(string(result.stderr), "SAFE_PROPOSER_GRANT_SECONDS is not between 1800 and 3600"),
                string(result.stderr)
            );
            assertFalse(vm.exists(string.concat(stub("duration"), "/argv.log")), "nothing run");
        }
    }

    /// The grant's name from the run's own request, written where `PAM_GRANT_FILE` says.
    function grantFile(string memory name) internal pure returns (string memory) {
        return string.concat(stub(name), "/grant-file");
    }

    /// A grant still awaiting approval at the timeout is withdrawn, once, and its name taken out of `PAM_GRANT_FILE`,
    /// so the workflow's last step does not withdraw it again; a refused withdrawal keeps it there and says what an
    /// approver does.
    function testATimedOutGrantIsWithdrawn() external {
        bool[2] memory refused = [false, true];
        for (uint256 i = 0; i < refused.length; i++) {
            prepare("withdraw", true);
            vm.writeFile(string.concat(stub("withdraw"), "/grant-states"), "APPROVAL_AWAITED\n");
            if (refused[i]) vm.writeFile(string.concat(stub("withdraw"), "/withdraw-exit"), "");
            if (refused[i]) vm.writeFile(string.concat(stub("withdraw"), "/revoke-exit"), "");
            sPamTimeout = "0";
            Vm.FfiResult memory result = propose("withdraw");
            sPamTimeout = "60";
            assertEq(result.exitCode, 1, "timed out");
            string memory argv = vm.readFile(string.concat(stub("withdraw"), "/argv.log"));
            assertEq(
                vm.split(argv, string.concat("gcloud beta pam grants withdraw ", ENTITLEMENT, "/grants/run-1\n"))
                .length,
                2,
                "withdrawn once"
            );
            assertEq(
                vm.contains(string(result.stderr), "an approver can revoke it, or it expires at its duration"),
                refused[i],
                string(result.stderr)
            );
            assertEq(vm.contains(string(result.stdout), "Withdrawal started for the grant"), !refused[i], "said");
            assertEq(
                vm.trim(vm.readFile(grantFile("withdraw"))),
                refused[i] ? string.concat(ENTITLEMENT, "/grants/run-1") : "",
                "kept only when refused"
            );
            assertNothingGranted("withdraw", true);
        }
    }

    /// The job summary of the step the scripts run in.
    function stepSummary(string memory name) internal pure returns (string memory) {
        return string.concat(stub(name), "/step-summary");
    }

    /// A grant whose withdrawal and revocation are both refused fails nothing, so in a workflow run it is also a
    /// warning, `Grant still open`, and a line of the job summary, which a green run would otherwise hide; outside a
    /// workflow run it is neither.
    function testAGrantLeftOpenIsAWarningInAWorkflowRun() external {
        string[] memory args = new string[](2);
        args[0] = "--withdraw-grant";
        args[1] = string.concat(ENTITLEMENT, "/grants/run-1");
        string[2] memory actions = ["true", ""];
        for (uint256 i = 0; i < actions.length; i++) {
            prepare("left-open", true);
            vm.writeFile(string.concat(stub("left-open"), "/withdraw-exit"), "");
            vm.writeFile(string.concat(stub("left-open"), "/revoke-exit"), "");
            sGithubActions = actions[i];
            Vm.FfiResult memory result = proposeArgs("left-open", args);
            sGithubActions = "";
            assertEq(result.exitCode, 0, string(result.stderr));
            bool warned = vm.contains(
                string(result.stdout),
                string.concat("::warning title=Grant still open::Could not withdraw or revoke the grant ", args[1])
            );
            assertEq(warned, i == 0, string(result.stdout));
            bool summarised = vm.exists(stepSummary("left-open"))
                && vm.contains(
                    vm.readFile(stepSummary("left-open")),
                    string.concat("Could not withdraw or revoke the grant ", args[1])
                );
            assertEq(summarised, i == 0, "in the job summary");
        }
    }

    /// A run by hand withdraws its grant when it ends, after its last POST or after a failure under the grant; a
    /// refused withdrawal is said and does not fail a run that proposed everything.
    function testARunByHandWithdrawsItsGrantWhenItEnds() external {
        string memory withdraw = string.concat("gcloud beta pam grants withdraw ", ENTITLEMENT, "/grants/run-1\n");
        prepare("hand", true);
        Vm.FfiResult memory result = propose("hand");
        assertEq(result.exitCode, 0, string(result.stderr));
        string[] memory afterPost = vm.split(vm.readFile(string.concat(stub("hand"), "/argv.log")), "-X POST");
        assertEq(vm.split(afterPost[afterPost.length - 1], withdraw).length, 2, "withdrawn once, after the last POST");
        assertTrue(vm.contains(string(result.stdout), "Withdrawal started for the grant"), string(result.stdout));

        prepare("hand", true);
        vm.writeFile(string.concat(stub("hand"), "/withdraw-exit"), "");
        vm.writeFile(string.concat(stub("hand"), "/revoke-exit"), "");
        result = propose("hand");
        assertEq(result.exitCode, 0, "a refused withdrawal does not fail the run");
        assertTrue(posted("hand", 1), "both proposed");
        assertTrue(
            vm.contains(string(result.stderr), "an approver can revoke it, or it expires at its duration"),
            string(result.stderr)
        );

        prepare("hand", true);
        vm.writeFile(
            string.concat(stub("hand"), "/delegates.json"), '{"count":0,"next":null,"previous":null,"results":[]}'
        );
        result = propose("hand");
        assertEq(result.exitCode, 1, "fails under the grant");
        assertEq(
            vm.split(vm.readFile(string.concat(stub("hand"), "/argv.log")), withdraw).length, 2, "withdrawn after it"
        );
    }

    /// `--withdraw-grant` withdraws only a grant of the entitlement, takes a refusal of one already ending or ended as
    /// done, says when it is otherwise refused without failing, and never reaches a grant of another entitlement.
    function testWithdrawGrantTouchesOnlyAGrantOfTheEntitlement() external {
        string[] memory args = new string[](2);
        args[0] = "--withdraw-grant";
        args[1] = string.concat(ENTITLEMENT, "/grants/run-1");
        prepare("only", true);
        Vm.FfiResult memory result = proposeArgs("only", args);
        assertEq(result.exitCode, 0, string(result.stderr));
        assertTrue(
            vm.contains(
                vm.readFile(string.concat(stub("only"), "/argv.log")),
                string.concat("gcloud beta pam grants withdraw ", args[1], "\n")
            ),
            "withdrawn"
        );

        prepare("only", true);
        vm.writeFile(string.concat(stub("only"), "/withdraw-exit"), "");
        vm.writeFile(string.concat(stub("only"), "/revoke-exit"), "");
        result = proposeArgs("only", args);
        assertEq(result.exitCode, 0, "refused, said, not fatal");
        assertTrue(vm.contains(string(result.stderr), "Could not withdraw or revoke the grant"), string(result.stderr));

        string[3] memory ended = ["WITHDRAWN", "WITHDRAWING", "ENDED"];
        for (uint256 i = 0; i < ended.length; i++) {
            prepare("only", true);
            vm.writeFile(string.concat(stub("only"), "/withdraw-exit"), "");
            vm.writeFile(string.concat(stub("only"), "/grant-states"), string.concat(ended[i], "\n"));
            result = proposeArgs("only", args);
            assertEq(result.exitCode, 0, ended[i]);
            assertTrue(
                vm.contains(string(result.stdout), string.concat("already ", ended[i], ": nothing to withdraw")),
                string(result.stdout)
            );
            assertFalse(vm.contains(string(result.stderr), "Could not withdraw"), string(result.stderr));
        }

        prepare("only", true);
        args[1] = "projects/st0x-test/locations/global/entitlements/other/grants/run-1";
        result = proposeArgs("only", args);
        assertEq(result.exitCode, 1, "another entitlement");
        assertFalse(vm.exists(string.concat(stub("only"), "/argv.log")), "nothing called");
    }

    /// The approvers read one line per transaction, its network, nonce and full `safeTxHash`, with the commit and the
    /// run once and no Safe address; a run over every deploy network is requested whole, however long that is.
    function testTheJustificationListsEveryTransactionOnce() external {
        prepare("every", true);
        string memory path = string.concat(dir("every"), "/summary.json");
        string memory commit = "0123456789abcdef0123456789abcdef01234567";
        vm.writeFile(
            path, vm.replace(vm.readFile(path), '{"chainId"', string.concat('{"commit":"', commit, '","chainId"'))
        );
        string[6] memory networks = ["base", "ethereum", "hyperevm", "robinhood", "bsc", "zerog"];
        string[] memory request = new string[](1 + networks.length);
        request[0] = "--request-grant";
        string memory expected = string.concat(
            "st0x.deploy: approve only if the run lists each safeTxHash below.\nCommit: ",
            commit,
            "\nRun: https://github.test/runs/7"
        );
        for (uint256 i = 0; i < networks.length; i++) {
            request[1 + i] = string.concat(networks[i], ":", dir("every"));
            expected = string.concat(
                expected,
                "\n",
                networks[i],
                " nonce 9 ",
                vm.toString(FIRST),
                "\n",
                networks[i],
                " nonce 10 ",
                vm.toString(SECOND)
            );
        }
        sOriginUrl = "https://github.test/runs/7";
        Vm.FfiResult memory result = proposeArgs("every", request);
        sOriginUrl = "";
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory justification = vm.readFile(string.concat(stub("every"), "/justification"));
        assertEq(justification, expected, "one line per transaction");
        assertGt(bytes(justification).length, 1000, "past 1000 characters, whole");
    }

    /// A chain given by RPC URL, which can hold an RPC key, is named to the approvers by its chain id only, by
    /// `--request-grant` as by a run by hand: the URL is split from the directory at its last colon.
    function testAChainGivenByUrlIsNamedByItsChainId() external {
        string memory url = "https://rpc.test/v2/secret-rpc-key";
        prepare("by-url", true);
        string[] memory args = new string[](2);
        args[0] = "--request-grant";
        args[1] = string.concat(url, ":", dir("by-url"));
        Vm.FfiResult memory result = proposeArgs("by-url", args);
        assertEq(result.exitCode, 0, string(result.stderr));
        string memory justification = vm.readFile(string.concat(stub("by-url"), "/justification"));
        assertTrue(
            vm.contains(justification, string.concat("\nchain 16661 nonce 9 ", vm.toString(FIRST))), justification
        );
        assertTrue(
            vm.contains(justification, string.concat("\nchain 16661 nonce 10 ", vm.toString(SECOND))), justification
        );
        assertFalse(vm.contains(justification, "rpc.test"), "no URL");
        assertFalse(vm.contains(justification, "secret-rpc-key"), "no RPC key");

        prepare("by-url", true);
        args[0] = url;
        args[1] = dir("by-url");
        result = proposeArgs("by-url", args);
        assertEq(result.exitCode, 0, string(result.stderr));
        assertTrue(posted("by-url", 1), "both proposed");
        justification = vm.readFile(string.concat(stub("by-url"), "/justification"));
        assertTrue(
            vm.contains(justification, string.concat("\nchain 16661 nonce 9 ", vm.toString(FIRST))), justification
        );
        assertFalse(vm.contains(justification, "secret-rpc-key"), "no RPC key");
    }

    /// PAM may name a grant's project by its number where `SAFE_PROPOSER_PAM_ENTITLEMENT` names its id, or the other
    /// way round: the grant is still the run's, and is recorded, used and withdrawn under the entitlement as
    /// `SAFE_PROPOSER_PAM_ENTITLEMENT` names it, by a run by hand, by `--grant` and by `--withdraw-grant`.
    function testAGrantNamingTheProjectOtherwiseIsRecordedUsedAndWithdrawn() external {
        string[2] memory entitlements =
            [ENTITLEMENT, "projects/123456789012/locations/global/entitlements/safe-proposer"];
        string[2] memory returned = ["123456789012", "st0x-test"];
        for (uint256 i = 0; i < entitlements.length; i++) {
            string memory grant = string.concat(entitlements[i], "/grants/run-1");
            sOverride = "SAFE_PROPOSER_PAM_ENTITLEMENT";
            sOverrideValue = entitlements[i];
            prepare("project", true);
            vm.writeFile(string.concat(stub("project"), "/grant-project"), returned[i]);
            Vm.FfiResult memory result = propose("project");
            assertEq(result.exitCode, 0, string(result.stderr));
            assertTrue(posted("project", 1), "both proposed");
            string memory argv = vm.readFile(string.concat(stub("project"), "/argv.log"));
            assertTrue(vm.contains(argv, string.concat("gcloud pam grants describe ", grant, " ")), "awaited");
            assertTrue(vm.contains(argv, string.concat("gcloud beta pam grants withdraw ", grant, "\n")), "withdrawn");

            prepare("project", true);
            vm.writeFile(string.concat(stub("project"), "/grant-project"), returned[i]);
            string[] memory request = new string[](2);
            request[0] = "--request-grant";
            request[1] = string.concat("zerog:", dir("project"));
            result = proposeArgs("project", request);
            assertEq(result.exitCode, 0, string(result.stderr));
            assertEq(vm.trim(vm.readFile(grantFile("project"))), grant, "recorded");

            prepare("project", true);
            vm.writeFile(string.concat(stub("project"), "/grant-states"), "ACTIVE\n");
            string[] memory withGrant = new string[](2);
            withGrant[0] = "--grant";
            withGrant[1] = grant;
            result = proposeArgs("project", verifiedArgs("project", withGrant));
            assertEq(result.exitCode, 0, string(result.stderr));
            assertTrue(posted("project", 1), "proposed under --grant");

            string[] memory withdraw = new string[](2);
            withdraw[0] = "--withdraw-grant";
            withdraw[1] = grant;
            result = proposeArgs("project", withdraw);
            sOverride = "";
            assertEq(result.exitCode, 0, string(result.stderr));
            assertTrue(
                vm.contains(
                    vm.readFile(string.concat(stub("project"), "/argv.log")),
                    string.concat("gcloud beta pam grants withdraw ", grant, "\n")
                ),
                "withdrawn by --withdraw-grant"
            );
        }
    }

    /// A grant named in another project, under the same location and entitlement id, is never passed to gcloud as
    /// given, whether PAM returns it, `--grant` gives it or `--withdraw-grant` does: every describe, withdrawal and
    /// revocation names the grant under `SAFE_PROPOSER_PAM_ENTITLEMENT`, so none reaches the other project. The
    /// stand-in for gcloud refuses any other name.
    function testAGrantOfAnotherProjectIsAddressedUnderTheEntitlement() external {
        string memory other = "projects/another-project/locations/global/entitlements/safe-proposer/grants/run-1";
        string memory own = string.concat(ENTITLEMENT, "/grants/run-1");

        prepare("elsewhere", true);
        vm.writeFile(string.concat(stub("elsewhere"), "/grant-project"), "another-project");
        Vm.FfiResult memory result = propose("elsewhere");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertTrue(posted("elsewhere", 1), "both proposed");
        assertAddressedUnderTheEntitlement("elsewhere", own);
        assertEq(vm.trim(vm.readFile(grantFile("elsewhere"))), "", "withdrawn, so not again");

        prepare("elsewhere", true);
        vm.writeFile(string.concat(stub("elsewhere"), "/grant-project"), "another-project");
        string[] memory args = new string[](2);
        args[0] = "--request-grant";
        args[1] = string.concat("zerog:", dir("elsewhere"));
        result = proposeArgs("elsewhere", args);
        assertEq(result.exitCode, 0, string(result.stderr));
        assertTrue(vm.contains(string(result.stdout), string.concat("Grant: ", own)), string(result.stdout));
        assertEq(vm.trim(vm.readFile(grantFile("elsewhere"))), own, "recorded under the entitlement");
        assertAddressedUnderTheEntitlement("elsewhere", own);

        prepare("elsewhere", true);
        vm.writeFile(string.concat(stub("elsewhere"), "/grant-states"), "ACTIVE\n");
        args[0] = "--grant";
        args[1] = other;
        result = proposeArgs("elsewhere", verifiedArgs("elsewhere", args));
        assertEq(result.exitCode, 0, string(result.stderr));
        assertTrue(posted("elsewhere", 1), "proposed under --grant");
        assertAddressedUnderTheEntitlement("elsewhere", own);

        prepare("elsewhere", true);
        vm.writeFile(string.concat(stub("elsewhere"), "/grant-states"), "ACTIVE\n");
        vm.writeFile(string.concat(stub("elsewhere"), "/withdraw-exit"), "");
        args[0] = "--withdraw-grant";
        result = proposeArgs("elsewhere", args);
        assertEq(result.exitCode, 0, string(result.stderr));
        (uint256 withdrawn, uint256 revoked) = endings("elsewhere", own);
        assertEq(withdrawn + revoked, 2, "withdrawal refused, then revoked");
        assertAddressedUnderTheEntitlement("elsewhere", own);
    }

    /// Reverts unless every gcloud call in `name`'s run that names a grant names `grant`, and none names another
    /// project.
    function assertAddressedUnderTheEntitlement(string memory name, string memory grant) internal view {
        string[] memory lines = vm.split(vm.readFile(string.concat(stub(name), "/argv.log")), "\n");
        uint256 named = 0;
        for (uint256 i = 0; i < lines.length; i++) {
            assertFalse(vm.contains(lines[i], "projects/another-project"), lines[i]);
            if (
                vm.contains(lines[i], "gcloud pam grants describe ")
                    || vm.contains(lines[i], "gcloud beta pam grants withdraw ")
                    || vm.contains(lines[i], "gcloud pam grants revoke ")
            ) {
                assertTrue(vm.contains(string.concat(lines[i], " "), string.concat(" ", grant, " ")), lines[i]);
                named++;
            }
        }
        assertGt(named, 0, "a grant named");
    }

    /// A grant PAM creates under a name that is not of the entitlement stops the run, named in its error, and is
    /// neither recorded nor withdrawn or revoked, by a run by hand as by `--request-grant`: the script acts on a grant
    /// of the entitlement only, so the workflow's last step finds nothing to end either.
    function testAGrantOfAnotherEntitlementIsRefusedAndNeverEnded() external {
        string memory foreign = "projects/st0x-test/locations/global/entitlements/other/grants/run-1";
        string[] memory request = new string[](2);
        request[0] = "--request-grant";
        request[1] = string.concat("zerog:", dir("foreign"));
        for (uint256 i = 0; i < 2; i++) {
            prepare("foreign", true);
            vm.writeFile(string.concat(stub("foreign"), "/grant-name"), string.concat(foreign, "\n"));
            Vm.FfiResult memory result = i == 0 ? propose("foreign") : proposeArgs("foreign", request);
            assertEq(result.exitCode, 1, string(result.stderr));
            assertTrue(vm.contains(string(result.stderr), "Could not request a grant"), string(result.stderr));
            assertTrue(vm.contains(string(result.stderr), foreign), "named");
            assertFalse(vm.exists(grantFile("foreign")), "not recorded");
            string memory argv = vm.readFile(string.concat(stub("foreign"), "/argv.log"));
            assertFalse(vm.contains(argv, "withdraw"), "not withdrawn");
            assertFalse(vm.contains(argv, "revoke"), "not revoked");
            assertNothingGranted("foreign", true);
        }
    }

    /// The run can wait hours for an approver after `checkProposal`: a summary that changes after it is refused before
    /// anything is signed, and one that changes while the transactions are signed is refused before the first POST.
    function testASummaryThatChangesAfterTheCheckIsNotProposed() external {
        prepare("after-check", true);
        vm.writeFile(string.concat(stub("after-check"), "/rewrite-after-check"), "");
        Vm.FfiResult memory result = propose("after-check");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "not the ones checked"), string(result.stderr));
        assertFalse(
            vm.contains(vm.readFile(string.concat(stub("after-check"), "/requests.log")), "SIGN "), "nothing signed"
        );
        assertFalse(posted("after-check", 0), "nothing proposed");

        prepare("after-check", true);
        vm.writeFile(string.concat(stub("after-check"), "/rewrite-at-sign"), "");
        result = propose("after-check");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "not the ones checked"), string(result.stderr));
        string memory requests = vm.readFile(string.concat(stub("after-check"), "/requests.log"));
        assertTrue(vm.contains(requests, "SIGN "), "signed");
        assertFalse(vm.contains(requests, "POST https://queue.test/"), "no POST");
        assertFalse(posted("after-check", 0), "nothing proposed");
    }

    /// The nonces and hashes each proposal is recorded and read back with are the ones the last digest check
    /// covered, not a later read of the summary: a summary that changes after that check changes neither.
    function testTheRecordAndTheReadBackUseTheCheckedNoncesAndHashes() external {
        prepare("captured", true);
        vm.writeFile(string.concat(stub("captured"), "/rewrite-at-last-read"), "");
        Vm.FfiResult memory result = propose("captured");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertEq(vm.parseJsonUint(vm.readFile(string.concat(dir("captured"), "/summary.json")), ".partNonces[0]"), 109);
        string memory record = proposals("captured");
        assertEq(vm.parseJsonUint(record, "[0].nonce"), 9, "the first's nonce");
        assertEq(vm.parseJsonBytes32(record, "[0].safeTxHash"), FIRST, "the first's hash");
        assertEq(vm.parseJsonString(record, "[0].state"), "proposed", "the first read back");
        assertEq(vm.parseJsonUint(record, "[1].nonce"), 10, "the second's nonce");
        assertEq(vm.parseJsonBytes32(record, "[1].safeTxHash"), SECOND, "the second's hash");
        assertEq(vm.parseJsonString(record, "[1].state"), "proposed", "the second read back");
        assertEq(vm.parseJsonUint(record, "[0].chainId"), 16661, "the chain");
        assertEq(vm.parseJsonAddress(record, "[0].safe"), SAFE, "the Safe");
    }

    /// Of the processes the script starts, only gcloud gets the Google credentials the workflow's sign-in leaves in
    /// the environment, every time: the stand-ins for forge, cast, curl and the queue reader fail if they get them.
    function testOnlyGcloudGetsTheGoogleCredentials() external {
        prepare("credentials", true);
        Vm.FfiResult memory result = propose("credentials");
        assertEq(result.exitCode, 0, string(result.stderr));
        assertTrue(posted("credentials", 1), "both proposed");
        string memory log = vm.readFile(string.concat(stub("credentials"), "/gcloud-credentials.log"));
        assertTrue(vm.contains(log, "credentials"), log);
        assertFalse(vm.contains(log, "none"), log);
    }

    /// Reverts unless every withdrawal and revocation in `name`'s run names `grant`, and returns how many of each.
    function endings(string memory name, string memory grant)
        internal
        view
        returns (uint256 withdrawn, uint256 revoked)
    {
        string[] memory lines = vm.split(vm.readFile(string.concat(stub(name), "/argv.log")), "\n");
        for (uint256 i = 0; i < lines.length; i++) {
            bool withdraw = vm.contains(lines[i], "gcloud beta pam grants withdraw ");
            bool revoke = vm.contains(lines[i], "gcloud pam grants revoke ");
            if (withdraw || revoke) {
                assertTrue(vm.contains(string.concat(lines[i], " "), string.concat(" ", grant, " ")), lines[i]);
            }
            if (withdraw) withdrawn++;
            if (revoke) revoked++;
        }
    }

    /// The run ends its own grant, and no other: a pending grant is withdrawn; an active one whose withdrawal is
    /// refused, as withdrawing an active grant is a Preview feature, is revoked; when both are refused that is said,
    /// and a run that proposed everything still succeeds.
    function testTheRunsGrantIsRevokedWhenItsWithdrawalIsRefused() external {
        string memory grant = string.concat(ENTITLEMENT, "/grants/run-1");
        prepare("revoke", true);
        vm.writeFile(string.concat(stub("revoke"), "/grant-states"), "APPROVAL_AWAITED\n");
        sPamTimeout = "0";
        Vm.FfiResult memory result = propose("revoke");
        sPamTimeout = "60";
        assertEq(result.exitCode, 1, "timed out");
        (uint256 withdrawn, uint256 revoked) = endings("revoke", grant);
        assertEq(withdrawn, 1, "pending: withdrawn");
        assertEq(revoked, 0, "pending: not revoked");

        prepare("revoke", true);
        vm.writeFile(string.concat(stub("revoke"), "/withdraw-exit"), "");
        result = propose("revoke");
        assertEq(result.exitCode, 0, string(result.stderr));
        (withdrawn, revoked) = endings("revoke", grant);
        assertEq(withdrawn, 1, "active: withdrawal tried");
        assertEq(revoked, 1, "active: revoked after it");
        assertTrue(vm.contains(string(result.stdout), "Revocation started for the grant"), string(result.stdout));
        assertEq(vm.trim(vm.readFile(grantFile("revoke"))), "", "done, so not again");

        prepare("revoke", true);
        vm.writeFile(string.concat(stub("revoke"), "/withdraw-exit"), "");
        vm.writeFile(string.concat(stub("revoke"), "/revoke-exit"), "");
        result = propose("revoke");
        assertEq(result.exitCode, 0, "both refused after a run that proposed everything");
        assertTrue(posted("revoke", 1), "both proposed");
        assertTrue(vm.contains(string(result.stderr), "Could not withdraw or revoke the grant"), string(result.stderr));
        (withdrawn, revoked) = endings("revoke", grant);
        assertEq(withdrawn + revoked, 2, "each tried once");

        string[] memory args = new string[](2);
        args[0] = "--withdraw-grant";
        args[1] = grant;
        prepare("revoke", true);
        vm.writeFile(string.concat(stub("revoke"), "/withdraw-exit"), "");
        vm.writeFile(string.concat(stub("revoke"), "/grant-states"), "ACTIVE\n");
        result = proposeArgs("revoke", args);
        assertEq(result.exitCode, 0, string(result.stderr));
        (withdrawn, revoked) = endings("revoke", grant);
        assertEq(revoked, 1, "--withdraw-grant revokes it too");
    }

    /// End to end through the real `SafeProposer`'s KMS conversions: the hash KMS is asked to sign is the hash the Safe
    /// itself computes for exactly the fields posted, and the posted signature recovers the proposer from it. The
    /// summary's hashes are the Safe's own for its fields, through `LibSafeTx.safeTxHash`, the hash `checkProposal`
    /// holds them to; `checkProposal` itself stays a stand-in, as it reads the migration registry's head on a live
    /// chain.
    function testTheHashSignedIsTheSafesHashOfThePostedFields() external {
        vm.chainId(16661);
        vm.etch(SAFE, address(new Safe()).code);
        Safe chainSafe = Safe(payable(SAFE));
        prepare("e2e", true);
        string memory path = string.concat(dir("e2e"), "/summary.json");
        string memory summary = vm.readFile(path);
        bytes32[2] memory placeholders = [FIRST, SECOND];
        for (uint256 k = 0; k < 2; k++) {
            string memory at = string.concat("[", vm.toString(k), "]");
            SafeTx memory txn = SafeTx({
                to: vm.parseJsonAddress(summary, string.concat(".partTo", at)),
                value: 0,
                data: vm.parseJsonBytes(summary, string.concat(".partData", at)),
                operation: Enum.Operation(vm.parseJsonUint(summary, string.concat(".partOperation", at)))
            });
            bytes32 hash = LibSafeTx.safeTxHash(chainSafe, txn, 9 + k);
            summary = vm.replace(summary, vm.toString(placeholders[k]), vm.toString(hash));
            writeKmsSignature("e2e", sProposer, hash, k == 1);
            vm.writeFile(string.concat(stub("e2e"), "/hash-", vm.toString(9 + k)), vm.toString(hash));
        }
        vm.writeFile(path, summary);
        vm.writeFile(string.concat(stub("e2e"), "/real-forge"), "");

        Vm.FfiResult memory result = propose("e2e");
        assertEq(result.exitCode, 0, string(result.stderr));
        string[] memory signed = vm.split(vm.readFile(string.concat(stub("e2e"), "/requests.log")), "SIGN ");
        assertEq(signed.length, 3, "two hashes signed");
        for (uint256 k = 0; k < 2; k++) {
            string memory posted_ = vm.readFile(string.concat(stub("e2e"), "/posted-", vm.toString(k), ".json"));
            // The Safe and the chain the hash below is computed on are the ones posted.
            assertEq(vm.parseJsonAddress(posted_, ".safe"), address(chainSafe), "the Safe posted");
            assertEq(vm.parseJsonUint(posted_, ".chainId"), block.chainid, "the chain posted");
            bytes32 onChain = chainSafe.getTransactionHash(
                vm.parseJsonAddress(posted_, ".to"),
                vm.parseJsonUint(posted_, ".value"),
                vm.parseJsonBytes(posted_, ".data"),
                Enum.Operation(vm.parseJsonUint(posted_, ".operation")),
                vm.parseJsonUint(posted_, ".safeTxGas"),
                vm.parseJsonUint(posted_, ".baseGas"),
                vm.parseJsonUint(posted_, ".gasPrice"),
                vm.parseJsonAddress(posted_, ".gasToken"),
                vm.parseJsonAddress(posted_, ".refundReceiver"),
                vm.parseJsonUint(posted_, ".nonce")
            );
            assertEq(
                vm.parseBytes32(string.concat("0x", vm.split(signed[k + 1], "\n")[0])), onChain, "the hash KMS signed"
            );
            assertSignedBy(posted_, onChain);
        }
    }

    /// Secret Manager answering anything but 200 stops the run, whatever its body holds.
    function testASecretReadThatFailsProposesNothing() external {
        prepare("secret", true);
        vm.writeFile(string.concat(stub("secret"), "/secret-status"), "500");
        Vm.FfiResult memory result = propose("secret");
        assertEq(result.exitCode, 1, "refused");
        assertTrue(vm.contains(string(result.stderr), "Could not read a Safe API key"), string(result.stderr));
        string memory requests = vm.readFile(string.concat(stub("secret"), "/requests.log"));
        assertFalse(vm.contains(requests, "SIGN "), "nothing signed");
        assertFalse(vm.contains(requests, "POST https://queue.test/"), "no POST");
    }
}
