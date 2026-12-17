// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test, Vm} from "forge-std-1.17.0/src/Test.sol";

import {ZerogOrchestratorRolesNotReady} from "../../script/20261123-execute-zerog-orchestrator-roles.s.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";

/// @title ProposePendingBundlesShellTest
/// @notice `script/pending-bundles-summary.sh` against a stub Safe config service: the summary names each transaction,
/// where authoring stopped, and the commands that check the transactions before signing.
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

    /// A summary authored at nonce 8 over one queued transaction, with two transactions at 9 and 10, or none;
    /// the Safe config service names the chain.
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
        vm.writeFile(string.concat(stub(name), "/config.json"), '{"shortName":"0g"}');
    }

    /// The summary's environment, with the stand-in for curl.
    function env(string memory name) internal pure returns (string[] memory command) {
        command = new string[](4);
        command[0] = "env";
        command[1] = "CURL=test/fixture/pending-bundles/curl.sh";
        command[2] = string.concat("STUB_DIR=", stub(name));
        command[3] = "SAFE_CONFIG_URL=https://safe-config.test";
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
        string memory table = string.concat(
            "| Nonce | SafeTxHash | Gas estimate (budget 15099494) | Migrations |\n",
            "| --- | --- | --- | --- |\n",
            "| 9 | `",
            vm.toString(FIRST),
            "` | 1 | 20990101-a |\n",
            "| 10 | `",
            vm.toString(SECOND),
            "` | 2 | 20990102-b |\n"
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
}
