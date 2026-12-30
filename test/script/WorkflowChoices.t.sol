// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Vm, VmSafe} from "forge-std-1.17.0/src/Vm.sol";

import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";

/// @title WorkflowChoicesTest
/// @notice The `run-script` and `manual-broadcast` dispatch choices name existing scripts and the deploy networks, and
/// every script is offered by one of them unless it is history-only; `manual-propose-pending-bundles` offers every
/// deploy network and all of them.
contract WorkflowChoicesTest is Test {
    string internal constant RUN_SCRIPT = ".github/workflows/run-script.yaml";
    string internal constant MANUAL_BROADCAST = ".github/workflows/manual-broadcast.yaml";
    string internal constant PROPOSE_PENDING = ".github/workflows/manual-propose-pending-bundles.yaml";

    /// The scripts whose `run()` refuses because the V5 backfill writes their root-line record.
    function historyOnly() internal pure returns (string[] memory) {
        string[] memory scripts = new string[](5);
        scripts[0] = "20260813-execute-timelock-operations";
        scripts[1] = "20260813-timelock-rehearsal-cancel";
        scripts[2] = "20260813-timelock-rehearsal-schedule";
        scripts[3] = "20261006-grant-eu-authoriser-roles";
        scripts[4] = "20261006-grant-orchestrator-emergency";
        return scripts;
    }

    function indentation(string memory line) internal pure returns (uint256) {
        bytes memory raw = bytes(line);
        uint256 i = 0;
        while (i < raw.length && raw[i] == " ") {
            i++;
        }
        return i;
    }

    function isInert(string memory line) internal pure returns (bool) {
        bytes memory trimmed = bytes(vm.trim(line));
        return trimmed.length == 0 || trimmed[0] == "#";
    }

    /// `value` without a trailing ` # ...` comment and without one pair of enclosing single or double quotes.
    function unquote(string memory value) internal pure returns (string memory) {
        string[] memory commented = vm.split(value, " #");
        bytes memory raw = bytes(vm.trim(commented[0]));
        bool single = raw.length >= 2 && raw[0] == "'" && raw[raw.length - 1] == "'";
        bool double = raw.length >= 2 && raw[0] == '"' && raw[raw.length - 1] == '"';
        if (single || double) {
            bytes memory inner = new bytes(raw.length - 2);
            for (uint256 i = 0; i < inner.length; i++) {
                inner[i] = raw[i + 1];
            }
            return string(inner);
        }
        return string(raw);
    }

    /// The `options` of `input` in `workflow`.
    function choices(string memory workflow, string memory input) internal view returns (string[] memory) {
        return choicesIn(workflow, vm.readFile(workflow), input);
    }

    /// The index of the line of `input` directly under the first `inputs:` of `lines`, read from `workflow`.
    function inputLine(string memory workflow, string[] memory lines, string memory input)
        internal
        pure
        returns (uint256)
    {
        uint256 i = 0;
        while (i < lines.length && keccak256(bytes(vm.trim(lines[i]))) != keccak256("inputs:")) {
            i++;
        }
        assertTrue(i < lines.length, string.concat(workflow, " has no inputs"));
        uint256 inputsIndentation = indentation(lines[i]);
        i++;
        bytes32 header = keccak256(bytes(string.concat(input, ":")));
        uint256 childIndentation = 0;
        bool matched = false;
        for (; i < lines.length; i++) {
            if (isInert(lines[i])) {
                continue;
            }
            if (indentation(lines[i]) <= inputsIndentation) {
                break;
            }
            if (childIndentation == 0) {
                childIndentation = indentation(lines[i]);
            }
            if (indentation(lines[i]) == childIndentation && keccak256(bytes(vm.trim(lines[i]))) == header) {
                matched = true;
                break;
            }
        }
        assertTrue(matched, string.concat(workflow, " has no input ", input));
        return i;
    }

    /// The `options` of `input` in the workflow text `text`, read from `workflow`.
    function choicesIn(string memory workflow, string memory text, string memory input)
        internal
        pure
        returns (string[] memory)
    {
        string[] memory lines = vm.split(text, "\n");
        uint256 i = inputLine(workflow, lines, input);
        uint256 inputIndentation = indentation(lines[i]);
        i++;
        while (i < lines.length && keccak256(bytes(vm.trim(lines[i]))) != keccak256("options:")) {
            assertTrue(isInert(lines[i]) || indentation(lines[i]) > inputIndentation, "options outside the input");
            i++;
        }
        assertTrue(i < lines.length, string.concat(workflow, " input ", input, " has no options"));
        uint256 optionsIndentation = indentation(lines[i]);
        i++;
        string[] memory found = new string[](lines.length - i);
        uint256 count = 0;
        for (; i < lines.length; i++) {
            if (isInert(lines[i])) {
                continue;
            }
            if (indentation(lines[i]) <= optionsIndentation) {
                break;
            }
            bytes memory item = bytes(vm.trim(lines[i]));
            assertTrue(
                item.length >= 2 && item[0] == "-" && item[1] == " ",
                string.concat(workflow, " input ", input, " has a line that is not a choice")
            );
            bytes memory choice = new bytes(item.length - 2);
            for (uint256 j = 0; j < choice.length; j++) {
                choice[j] = item[j + 2];
            }
            found[count] = unquote(vm.trim(string(choice)));
            count++;
        }
        assertTrue(count > 0, string.concat(workflow, " input ", input, " lists nothing"));
        assembly ("memory-safe") {
            mstore(found, count)
        }
        return found;
    }

    function contains(string[] memory list, string memory value) internal pure returns (bool) {
        for (uint256 i = 0; i < list.length; i++) {
            if (keccak256(bytes(list[i])) == keccak256(bytes(value))) {
                return true;
            }
        }
        return false;
    }

    function assertScriptChoices(string memory workflow) internal view {
        assertScripts(workflow, choices(workflow, "script"));
    }

    /// Each of `scripts` is a script under `script/`, once, and not history-only.
    function assertScripts(string memory workflow, string[] memory scripts) internal view {
        for (uint256 i = 0; i < scripts.length; i++) {
            assertTrue(
                vm.exists(string.concat("script/", scripts[i], ".s.sol")),
                string.concat(workflow, " lists ", scripts[i])
            );
            assertFalse(
                contains(historyOnly(), scripts[i]), string.concat(workflow, " lists history-only ", scripts[i])
            );
            for (uint256 j = i + 1; j < scripts.length; j++) {
                assertTrue(
                    keccak256(bytes(scripts[i])) != keccak256(bytes(scripts[j])),
                    string.concat(workflow, " repeats ", scripts[i])
                );
            }
        }
    }

    function assertNetworkChoices(string memory workflow) internal view {
        assertNetworks(workflow, choices(workflow, "network"));
    }

    /// `networks` are exactly the deploy networks.
    function assertNetworks(string memory workflow, string[] memory networks) internal pure {
        string[] memory deployed = LibStoxDeployNetworks.deploymentNetworks();
        assertEq(networks.length, deployed.length, string.concat(workflow, " network count"));
        for (uint256 i = 0; i < deployed.length; i++) {
            assertTrue(contains(networks, deployed[i]), string.concat(workflow, " misses ", deployed[i]));
        }
    }

    /// Each `run-script` choice is a script under `script/`, once, and not history-only.
    function testRunScriptChoicesAreScripts() external view {
        assertScriptChoices(RUN_SCRIPT);
    }

    /// Each `manual-broadcast` choice is a script under `script/`, once, and not history-only.
    function testManualBroadcastChoicesAreScripts() external view {
        assertScriptChoices(MANUAL_BROADCAST);
    }

    /// Both workflows offer exactly the deploy networks.
    function testNetworkChoicesAreTheDeployNetworks() external view {
        assertNetworkChoices(RUN_SCRIPT);
        assertNetworkChoices(MANUAL_BROADCAST);
    }

    /// The pending-bundles workflow offers `all`, then exactly the deploy networks, and `all` runs exactly the deploy
    /// networks.
    function testProposePendingNetworksAreTheDeployNetworks() external view {
        string[] memory offered = choices(PROPOSE_PENDING, "network");
        assertEq(offered[0], "all", "all first");
        string[] memory networks = new string[](offered.length - 1);
        for (uint256 i = 0; i < networks.length; i++) {
            networks[i] = offered[i + 1];
        }
        assertNetworks(PROPOSE_PENDING, networks);
        assertNetworks(PROPOSE_PENDING, allNetworks(vm.readFile(PROPOSE_PENDING)));
    }

    /// The JSON list of the workflow's one active `ALL_NETWORKS` key; comments and other keys are not read, and a
    /// second active `ALL_NETWORKS` is refused.
    function allNetworks(string memory text) internal pure returns (string[] memory networks) {
        string[] memory lines = vm.split(text, "\n");
        bool found = false;
        for (uint256 i = 0; i < lines.length; i++) {
            if (isInert(lines[i])) continue;
            string memory line = vm.trim(lines[i]);
            if (keccak256(bytes(vm.split(line, ":")[0])) != keccak256("ALL_NETWORKS")) continue;
            if (found) revert("duplicate ALL_NETWORKS");
            found = true;
            networks = vm.parseJsonStringArray(unquote(vm.replace(line, "ALL_NETWORKS:", "")), ".");
        }
        if (!found) revert("no ALL_NETWORKS");
    }

    /// The pending-bundles verify job declares a digest and a run attempt output for each network `all` runs, read
    /// from its digest step, which runs only once verification succeeded: matrix legs share one set of job outputs,
    /// and a network without its own would never be proposed.
    function testProposePendingVerifyDeclaresADigestPerNetwork() external view {
        string memory text = vm.readFile(PROPOSE_PENDING);
        string[] memory networks = allNetworks(text);
        string[2] memory names = ["digest-", "attempt-"];
        for (uint256 i = 0; i < networks.length; i++) {
            for (uint256 j = 0; j < names.length; j++) {
                string memory output =
                    string.concat(names[j], networks[i], ": ${{ steps.digest.outputs.", names[j], networks[i], " }}");
                assertTrue(vm.contains(text, output), string.concat("no ", names[j], "output for ", networks[i]));
            }
        }
        assertFalse(vm.contains(text, "steps.verify.outputs"), "no output from the step that runs the scripts");
    }

    /// The verify job's digest step takes the digest from `script/propose-pending-bundles.sh --digest`, the formula
    /// `--verify-only` and `--verified` use, and requires verification to have printed it; the workflow hashes
    /// nothing itself, so the two cannot drift apart.
    function testProposePendingDigestIsTheScripts() external view {
        string memory text = vm.readFile(PROPOSE_PENDING);
        string memory step = vm.split(vm.split(text, "\n      - name: Digest\n")[1], "\n  verified:\n")[0];
        assertTrue(
            vm.contains(step, "DIGEST=$(nix develop --command script/propose-pending-bundles.sh --digest \"${DIR}\")"),
            "the script's digest"
        );
        assertTrue(
            vm.contains(step, "if [[ \"$(tail -n 1 \"${RUNNER_TEMP}/verify.log\")\" != \"Digest: ${DIGEST}\" ]]; then"),
            "the digest verification printed"
        );
        assertFalse(vm.contains(text, "sha256sum"), "no hashing in the workflow");
    }

    /// The gate reads where authoring stopped as the scripts do, so that none of them takes a summary that does not say
    /// for one that did not stop. The gate fails on such a summary.
    function testProposePendingGateReadsTheStopAsTheScripts() external view {
        string memory read = "=$(jq -er '.stoppedAt | strings | select(test(\"[[:cntrl:]]\") | not)' ";
        string[] memory gate = vm.split(job("gate"), string.concat("if ! STOPPED", read));
        assertEq(gate.length, 2, "the gate");
        string memory refusal = vm.split(gate[1], "\n            fi\n")[0];
        assertTrue(vm.contains(string.concat(refusal, "\n"), "\n              exit 1\n"), "the gate's refusal");
        string memory script = string.concat("if ! stopped", read);
        assertTrue(vm.contains(vm.readFile("script/propose-pending-bundles.sh"), script), "the proposing script");
        assertTrue(vm.contains(vm.readFile("script/pending-bundles-summary.sh"), script), "the summary script");
    }

    /// The pending-bundles workflow's job `name`: the text after its header up to the next job.
    function job(string memory name) internal view returns (string memory) {
        string memory text = vm.readFile(PROPOSE_PENDING);
        string[] memory after_ = vm.split(text, string.concat("\n  ", name, ":\n"));
        assertEq(after_.length, 2, string.concat("one job ", name));
        string memory body = after_[1];
        // The job ends where the next line indented by two spaces starts a key.
        string[] memory lines = vm.split(body, "\n");
        string memory out = "";
        for (uint256 i = 0; i < lines.length; i++) {
            bytes memory line = bytes(lines[i]);
            if (line.length > 2 && line[0] == " " && line[1] == " " && line[2] != " ") break;
            out = string.concat(out, lines[i], "\n");
        }
        return out;
    }

    /// The proposing job's steps, each the text after its `- ` up to the next step.
    function proposeSteps() internal view returns (string[] memory steps) {
        string[] memory parts = vm.split(vm.split(job("propose"), "\n    steps:\n")[1], "\n      - ");
        steps = new string[](parts.length);
        for (uint256 i = 0; i < parts.length; i++) {
            steps[i] = parts[i];
        }
    }

    /// The proposing job's first step, before anything reaches Google, refuses a verification from another attempt of
    /// the run: it reads every network's attempt from `verify` through `env` and fails unless each is this attempt.
    function testProposeRefusesAVerificationFromAnotherAttempt() external view {
        string memory text = job("propose");
        string memory first = vm.split(string.concat("\n", vm.split(text, "\n    steps:\n")[1]), "\n      - ")[1];
        assertTrue(vm.contains(first, "name: Refuse a verification from another attempt\n"), "first step");
        assertTrue(vm.contains(text, "VERIFY_OUTPUTS: ${{ toJSON(needs.verify.outputs) }}\n"), "reads the attempts");
        assertTrue(
            vm.contains(first, "--arg key \"attempt-${NETWORK}\" '.[$key] // \"\"' <<<\"${VERIFY_OUTPUTS}\")"),
            "each network's attempt"
        );
        assertTrue(
            vm.contains(first, "if [[ \"${VERIFIED_ATTEMPT}\" != \"${GITHUB_RUN_ATTEMPT}\" ]]; then"), "compares it"
        );
        assertTrue(vm.contains(first, "exit 1\n"), "fails");
    }

    /// Only the proposing job can sign in to Google Cloud: it alone holds `id-token: write`, runs in the
    /// `safe-proposer` environment the workload identity pool requires, and is a job of this file, whose name the
    /// pool names; the sign-in comes after every chain is checked and before the one grant is requested.
    function testOnlyTheProposingJobSignsIn() external view {
        string memory text = vm.readFile(PROPOSE_PENDING);
        assertEq(PROPOSE_PENDING, ".github/workflows/manual-propose-pending-bundles.yaml", "the file the pool names");
        assertEq(vm.split(text, "id-token: write").length, 2, "one id-token: write");
        assertEq(vm.split(text, "google-github-actions/auth@").length, 2, "one sign-in");
        assertEq(vm.split(text, "\n    environment:").length, 2, "one job with an environment");
        string memory propose = job("propose");
        assertTrue(vm.contains(propose, "\n      id-token: write\n"), "in propose");
        assertTrue(vm.contains(propose, "\n    environment: safe-proposer\n"), "in the pool's environment");
        assertTrue(
            vm.contains(propose, "google-github-actions/auth@7c6bc770dae815cd3e89ee6cdf493a5fab2cc093 # v3.0.0"),
            "the pinned sign-in"
        );
        assertFalse(vm.contains(propose, "\n    uses:"), "not a reusable workflow");
        assertTrue(vm.contains(propose, "group: manual-propose-pending-bundles-propose\n"), "one run at a time");
        assertTrue(
            vm.contains(propose, "\n      cancel-in-progress: false\n"), "a waiting run never cancels one proposing"
        );
        string memory condition = vm.split(vm.split(propose, "\n    if: ${{ ")[1], " }}\n")[0];
        assertTrue(
            vm.contains(condition, "&& github.ref == format('refs/heads/{0}', github.event.repository.default_branch)"),
            "only from the default branch"
        );
        assertFalse(vm.contains(propose, "matrix"), "one job for every chain, so one grant");

        string[] memory steps = proposeSteps();
        uint256 checked = type(uint256).max;
        uint256 signIn = type(uint256).max;
        uint256 grant = type(uint256).max;
        for (uint256 i = 0; i < steps.length; i++) {
            if (vm.contains(steps[i], "name: Check each chain\n")) checked = i;
            if (vm.contains(steps[i], "google-github-actions/auth@")) signIn = i;
            if (vm.contains(steps[i], "name: Request the grant\n")) grant = i;
        }
        assertLt(checked, signIn, "every chain checked before the sign-in");
        // Builds run before the sign-in writes its credentials file and variables. GitHub's
        // ACTIONS_ID_TOKEN_REQUEST_* are in every step of the job, these included.
        string[3] memory builds = [
            "nix develop --command forge soldeer install\n",
            "nix develop --command forge build script\n",
            "nix build \"github:rainlanguage/rainix/${RAINIX_SHA}#rainix-static\""
        ];
        for (uint256 b = 0; b < builds.length; b++) {
            bool built = false;
            for (uint256 i = 0; i < steps.length; i++) {
                if (vm.contains(steps[i], builds[b])) {
                    assertLt(i, signIn, builds[b]);
                    built = true;
                }
            }
            assertTrue(built, builds[b]);
        }
        assertLt(signIn, grant, "the sign-in before the grant");
        assertTrue(vm.contains(steps[checked], "--check-only"), "checked without Google");
        assertLt(grant, steps.length, "a grant");
    }

    /// The proposing job installs the gcloud its script runs, an exact Cloud SDK version through a pinned installer,
    /// with the `beta` component its withdrawal uses, before the sign-in, so that it configures no credentials: the
    /// script hands them to gcloud itself.
    function testProposeInstallsGcloudBeforeTheSignIn() external view {
        string[] memory steps = proposeSteps();
        uint256 install = type(uint256).max;
        uint256 signIn = type(uint256).max;
        for (uint256 i = 0; i < steps.length; i++) {
            if (vm.contains(steps[i], "google-github-actions/setup-gcloud@")) install = i;
            if (vm.contains(steps[i], "google-github-actions/auth@")) signIn = i;
        }
        assertLt(install, signIn, "installed before the sign-in");
        assertTrue(
            vm.contains(
                steps[install], "google-github-actions/setup-gcloud@aa5489c8933f4cc7a4f7d45035b3b1440c9c10db # v3.0.1"
            ),
            "the pinned installer"
        );
        assertTrue(vm.contains(steps[install], "\n          version: '596.0.1'\n"), "an exact Cloud SDK version");
        assertTrue(vm.contains(steps[install], "\n          install_components: beta\n"), "with beta");
    }

    /// Right after proposing, the first of the steps that run whatever came before, also on a cancel, which GitHub
    /// ends a few minutes later, withdraws the grant the run requested, read from the file the script writes its name
    /// to as soon as it has one, and no other; only steps that also always run come after it.
    function testProposeWithdrawsItsOwnGrantFirstOfTheAlwaysSteps() external view {
        string memory propose = job("propose");
        assertTrue(vm.contains(propose, "PAM_GRANT_FILE: ${{ runner.temp }}/grant\n"), "the run's grant file");
        string[] memory steps = proposeSteps();
        uint256 at = type(uint256).max;
        for (uint256 i = 0; i < steps.length; i++) {
            if (vm.contains(steps[i], "name: Withdraw the grant\n")) at = i;
        }
        assertLt(at, steps.length, "a withdrawing step");
        assertTrue(vm.contains(steps[at - 1], "name: Propose chain by chain\n"), "right after proposing");
        for (uint256 i = 0; i < at; i++) {
            assertFalse(vm.contains(steps[i], "always()"), steps[i]);
        }
        for (uint256 i = at; i < steps.length; i++) {
            assertTrue(vm.contains(steps[i], "if: ${{ always()"), steps[i]);
        }
        string memory withdraw = steps[at];
        assertTrue(vm.contains(withdraw, "if: ${{ always() }}\n"), "whatever came before");
        assertTrue(vm.contains(withdraw, "if [[ -s \"${PAM_GRANT_FILE}\" ]]; then"), "only once a grant was requested");
        assertTrue(
            vm.contains(
                withdraw, "script/propose-pending-bundles.sh --withdraw-grant \"$(cat \"${PAM_GRANT_FILE}\")\""
            ),
            "the run's own grant"
        );
        assertEq(vm.split(propose, "--withdraw-grant").length, 2, "nowhere else");
    }

    /// The proposing job and `verify` hold no secret but the RPC URLs and the optional read-only Safe API key, which
    /// the proposing job gives only to the steps that read the queue before the Safe API key in Secret Manager: the
    /// proposer's settings are repository variables, read through `env`, and no `run:` interpolates an expression.
    function testProposeAndVerifyHoldNoSecretButTheRpc() external view {
        string[2] memory names = ["propose", "verify"];
        for (uint256 n = 0; n < names.length; n++) {
            string[] memory uses = vm.split(job(names[n]), "secrets.");
            for (uint256 i = 1; i < uses.length; i++) {
                bool rpc = vm.contains(vm.split(uses[i], " ")[0], "RPC_URL_");
                bool readKey = vm.contains(vm.split(uses[i], " ")[0], "SAFE_API_READ_KEY");
                assertTrue(rpc || readKey, string.concat(names[n], ": secrets.", vm.split(uses[i], "\n")[0]));
            }
        }
        string memory propose = job("propose");
        string[6] memory settings = [
            "SAFE_PROPOSER_WIF_PROVIDER",
            "SAFE_PROPOSER_SERVICE_ACCOUNT",
            "SAFE_PROPOSER_KMS_KEY",
            "SAFE_PROPOSER_PAM_ENTITLEMENT",
            "SAFE_PROPOSER_ADDRESS",
            "SAFE_API_KEY_SECRET"
        ];
        for (uint256 i = 0; i < settings.length; i++) {
            assertTrue(
                vm.contains(propose, string.concat(settings[i], ": ${{ vars.", settings[i], " }}\n")), settings[i]
            );
        }
        string[] memory steps = proposeSteps();
        for (uint256 i = 0; i < steps.length; i++) {
            string[] memory run = vm.split(steps[i], "run: ");
            if (run.length > 1) assertFalse(vm.contains(run[1], "${{"), steps[i]);
        }
        assertTrue(vm.contains(steps[2], "name: Refuse a missing setting\n"), "settings checked second");
        assertFalse(vm.contains(steps[1], "\n        if:"), "the attempt check always runs");
        assertFalse(vm.contains(steps[2], "\n        if:"), "the settings check always runs");
        for (uint256 i = 0; i < 6; i++) {
            assertTrue(vm.contains(steps[2], settings[i]), settings[i]);
        }
    }

    /// The proposing job's steps that read the queue before the script reads the Safe API key from Secret Manager,
    /// checking each chain and the start of proposing each, pass the optional read-only key to the script as
    /// `SAFE_API_KEY`, as `verify` does; no other step of the job has it.
    function testProposeReadsTheQueueWithTheReadOnlyKey() external view {
        string[] memory steps = proposeSteps();
        uint256 found = 0;
        for (uint256 i = 0; i < steps.length; i++) {
            bool reads = vm.contains(steps[i], "name: Check each chain\n")
                || vm.contains(steps[i], "name: Propose chain by chain\n");
            if (reads) {
                found++;
                assertTrue(
                    vm.contains(steps[i], "\n          SAFE_API_READ_KEY: ${{ secrets.SAFE_API_READ_KEY }}\n"), steps[i]
                );
                assertTrue(
                    vm.contains(
                        steps[i],
                        "SAFE_API_KEY=\"${SAFE_API_READ_KEY}\" nix develop --command script/propose-pending-bundles.sh"
                    ),
                    steps[i]
                );
            } else {
                assertFalse(vm.contains(steps[i], "SAFE_API_READ_KEY"), steps[i]);
                assertFalse(vm.contains(steps[i], "SAFE_API_KEY="), steps[i]);
            }
        }
        assertEq(found, 2, "both steps");
        assertFalse(vm.contains(vm.split(job("propose"), "\n    steps:\n")[0], "SAFE_API_READ_KEY"), "not job-wide");
    }

    function externalAllNetworks(string memory text) external pure returns (string[] memory) {
        return allNetworks(text);
    }

    /// The `ALL_NETWORKS` list is read from its line, and a workflow without one is refused.
    function testAllNetworksReadsItsLine() external {
        string[] memory found =
            this.externalAllNetworks("env:\n  NETWORK: x\n  ALL_NETWORKS: '[\"base\",\"bsc\"]'\nrun: |\n");
        assertEq(found.length, 2, "two networks");
        assertEq(found[1], "bsc", "in order");
        vm.expectRevert(bytes("no ALL_NETWORKS"));
        this.externalAllNetworks("env:\n  NETWORK: x\n");
    }

    /// Only the active `ALL_NETWORKS` key is read: not a commented list before it, nor another key holding its name,
    /// and a second active one is refused.
    function testAllNetworksReadsOnlyTheActiveKey() external {
        string[] memory found = this.externalAllNetworks(
            string.concat(
                "env:\n",
                "  # ALL_NETWORKS: '[\"base\",\"ethereum\"]'\n",
                "  NOT_ALL_NETWORKS: '[\"base\",\"hyperevm\"]'\n",
                "  ALL_NETWORKS: '[\"bsc\"]'\n"
            )
        );
        assertEq(found.length, 1, "the active list");
        assertEq(found[0], "bsc", "its network");
        vm.expectRevert(bytes("no ALL_NETWORKS"));
        this.externalAllNetworks("env:\n  # ALL_NETWORKS: '[\"base\"]'\n  NOT_ALL_NETWORKS: '[\"base\"]'\n");
        vm.expectRevert(bytes("duplicate ALL_NETWORKS"));
        this.externalAllNetworks("env:\n  ALL_NETWORKS: '[\"base\"]'\n  ALL_NETWORKS: '[\"bsc\"]'\n");
    }

    /// Every script under `script/` is offered by a workflow, or is history-only and exists.
    function testEveryScriptIsDispatchable() external view {
        string[] memory names = scriptNames(vm.readDir("script", 2));
        assertOffered(names, choices(RUN_SCRIPT, "script"), choices(MANUAL_BROADCAST, "script"));
        assertHistoryOnlyExists(historyOnly());
    }

    /// The names of the `.s.sol` scripts among `entries`, each directly under `script/`; there is at least one.
    function scriptNames(Vm.DirEntry[] memory entries) internal pure returns (string[] memory) {
        string[] memory names = new string[](entries.length);
        uint256 count = 0;
        for (uint256 i = 0; i < entries.length; i++) {
            string memory path = entries[i].path;
            if (!vm.contains(path, ".s.sol")) {
                continue;
            }
            assertTrue(entries[i].depth == 1, string.concat("nested script ", path));
            string[] memory parts = vm.split(path, "/");
            names[count] = vm.replace(parts[parts.length - 1], ".s.sol", "");
            count++;
        }
        assertTrue(count > 0, "no scripts");
        assembly ("memory-safe") {
            mstore(names, count)
        }
        return names;
    }

    /// Each of `history` is a script under `script/`.
    function assertHistoryOnlyExists(string[] memory history) internal view {
        for (uint256 i = 0; i < history.length; i++) {
            assertTrue(
                vm.exists(string.concat("script/", history[i], ".s.sol")), string.concat("no script ", history[i])
            );
        }
    }

    /// Each of `names` is in `run` or `broadcast`, or is history-only.
    function assertOffered(string[] memory names, string[] memory run, string[] memory broadcast) internal pure {
        for (uint256 i = 0; i < names.length; i++) {
            assertTrue(
                contains(run, names[i]) || contains(broadcast, names[i]) || contains(historyOnly(), names[i]),
                string.concat("no workflow offers ", names[i])
            );
        }
    }

    function externalChoicesIn(string memory text, string memory input) external pure returns (string[] memory) {
        return choicesIn("fixture", text, input);
    }

    function externalAssertScripts(string[] memory scripts) external view {
        assertScripts("fixture", scripts);
    }

    function externalAssertNetworks(string[] memory networks) external pure {
        assertNetworks("fixture", networks);
    }

    function externalAssertOffered(string[] memory names, string[] memory run, string[] memory broadcast)
        external
        pure
    {
        assertOffered(names, run, broadcast);
    }

    function one(string memory value) internal pure returns (string[] memory) {
        string[] memory list = new string[](1);
        list[0] = value;
        return list;
    }

    /// The parser reads an input's list, skips comments, unquotes, and stops at the next key.
    function testChoicesReadTheInputsList() external view {
        string[] memory found = this.externalChoicesIn(
            "on:\n  workflow_dispatch:\n    inputs:\n      network:\n        type: choice\n        options:\n"
            "          # a comment\n          - 'base'\n\n          - bsc\n      sig:\n        options:\n          - run()\n",
            "network"
        );
        assertEq(found.length, 2, "two networks");
        assertEq(found[0], "base", "unquoted");
        assertEq(found[1], "bsc", "after a blank line");
    }

    /// Double quotes and a trailing comment are stripped from a choice.
    function testChoicesStripDoubleQuotesAndComments() external view {
        string[] memory found = this.externalChoicesIn(
            "inputs:\n  script:\n    options:\n      - \"20261030-backfill-migration-registry-v5\"\n"
            "      - 20261109-execute-revoke-service-signer-deposit-withdraw # the executor\n  network:\n",
            "script"
        );
        assertEq(found.length, 2, "two choices");
        assertEq(found[0], "20261030-backfill-migration-registry-v5", "double quotes");
        assertEq(found[1], "20261109-execute-revoke-service-signer-deposit-withdraw", "comment");
    }

    /// A line inside the options block that is not a choice is refused rather than ending the list.
    function testChoicesRefuseAStrayLine() external {
        vm.expectRevert(bytes("fixture input script has a line that is not a choice"));
        this.externalChoicesIn("inputs:\n  script:\n    options:\n      - a\n        continued\n      - b\n", "script");
    }

    /// An input without options, or without its key, is refused.
    function testChoicesRefuseAMissingList() external {
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn("inputs:\n  network:\n    options:\n      - base\n", "script");
        vm.expectRevert(bytes("fixture input script has no options"));
        this.externalChoicesIn("inputs:\n  script:\n    type: choice\n", "script");
        vm.expectRevert(bytes("options outside the input"));
        this.externalChoicesIn("inputs:\n  script:\n  network:\n    options:\n      - base\n", "script");
        vm.expectRevert(bytes("fixture input script lists nothing"));
        this.externalChoicesIn("inputs:\n  script:\n    options:\n  network: x\n", "script");
    }

    /// A choice with no script, a repeated choice, and a history-only choice are refused.
    function testScriptChoicesRefuseABadEntry() external {
        vm.expectRevert(bytes("fixture lists 29990101-no-such-script"));
        this.externalAssertScripts(one("29990101-no-such-script"));
        string[] memory repeated = new string[](2);
        repeated[0] = "20261030-backfill-migration-registry-v5";
        repeated[1] = "20261030-backfill-migration-registry-v5";
        vm.expectRevert(bytes("fixture repeats 20261030-backfill-migration-registry-v5"));
        this.externalAssertScripts(repeated);
        vm.expectRevert(bytes("fixture lists history-only 20261006-grant-orchestrator-emergency"));
        this.externalAssertScripts(one("20261006-grant-orchestrator-emergency"));
    }

    /// A missing or extra network is refused.
    function testNetworkChoicesRefuseAnotherSet() external {
        string[] memory networks = LibStoxDeployNetworks.deploymentNetworks();
        networks[4] = "arbitrum";
        vm.expectRevert(bytes("fixture misses bsc"));
        this.externalAssertNetworks(networks);
        vm.expectRevert(bytes(string.concat("fixture network count: 1 != ", vm.toString(networks.length))));
        this.externalAssertNetworks(one("base"));
    }

    /// The history-only list is exactly the scripts whose test extends `BackfilledHistoryScriptTest`, which proves
    /// their `run()` refuses on every chain.
    function testHistoryOnlyIsTheBackfilledHistoryScripts() external view {
        Vm.DirEntry[] memory entries = vm.readDir("test/script", 1);
        string[] memory paths = new string[](entries.length);
        string[] memory texts = new string[](entries.length);
        for (uint256 i = 0; i < entries.length; i++) {
            paths[i] = entries[i].path;
            texts[i] = entries[i].isDir ? "" : vm.readFile(entries[i].path);
        }
        assertHistoryOnlyIs(markedScripts(paths, texts), historyOnly());
    }

    /// A script refuses with a `RecordedByBackfill` error exactly when it is history-only.
    function testHistoryOnlyIsEveryRefusingScript() external view {
        string[] memory names = scriptNames(vm.readDir("script", 2));
        string[] memory texts = new string[](names.length);
        for (uint256 i = 0; i < names.length; i++) {
            texts[i] = vm.readFile(string.concat("script/", names[i], ".s.sol"));
        }
        assertRefusingIsHistoryOnly(names, texts, historyOnly());
    }

    /// The script `names[i]`, with source `texts[i]`, reverts with a `RecordedByBackfill(block.chainid)` error exactly
    /// when it is in `history`.
    function assertRefusingIsHistoryOnly(string[] memory names, string[] memory texts, string[] memory history)
        internal
        pure
    {
        for (uint256 i = 0; i < names.length; i++) {
            bool refuses = vm.contains(texts[i], "RecordedByBackfill(block.chainid)");
            bool listed = contains(history, names[i]);
            assertTrue(!refuses || listed, string.concat("refuses but not history-only: ", names[i]));
            assertTrue(refuses || !listed, string.concat("history-only but runs: ", names[i]));
        }
    }

    /// `history` is exactly `marked`, and `marked` names each script once.
    function assertHistoryOnlyIs(string[] memory marked, string[] memory history) internal pure {
        for (uint256 i = 0; i < marked.length; i++) {
            assertTrue(contains(history, marked[i]), string.concat("history-only but not listed: ", marked[i]));
            for (uint256 j = i + 1; j < marked.length; j++) {
                assertTrue(
                    keccak256(bytes(marked[i])) != keccak256(bytes(marked[j])),
                    string.concat("two history tests for ", marked[i])
                );
            }
        }
        for (uint256 i = 0; i < history.length; i++) {
            assertTrue(contains(marked, history[i]), string.concat("listed but no history test: ", history[i]));
        }
    }

    /// The import that marks a test as a `BackfilledHistoryScriptTest`, built in two parts so this file does not carry
    /// it.
    function historyMarker() internal pure returns (string memory) {
        return string.concat("../lib/Backfilled", "HistoryScriptTest.sol");
    }

    /// The scripts whose test, at `paths[i]` with text `texts[i]`, imports `BackfilledHistoryScriptTest`, named by the
    /// test file's name up to its first `.`.
    function markedScripts(string[] memory paths, string[] memory texts) internal pure returns (string[] memory) {
        string[] memory marked = new string[](paths.length);
        uint256 count = 0;
        for (uint256 i = 0; i < paths.length; i++) {
            if (!vm.contains(paths[i], ".t.sol") || !vm.contains(texts[i], historyMarker())) {
                continue;
            }
            string[] memory parts = vm.split(paths[i], "/");
            marked[count] = vm.split(parts[parts.length - 1], ".")[0];
            count++;
        }
        assembly ("memory-safe") {
            mstore(marked, count)
        }
        return marked;
    }

    function externalScriptNames(Vm.DirEntry[] memory entries) external pure returns (string[] memory) {
        return scriptNames(entries);
    }

    function externalAssertHistoryOnlyExists(string[] memory history) external view {
        assertHistoryOnlyExists(history);
    }

    function externalAssertHistoryOnlyIs(string[] memory marked, string[] memory history) external pure {
        assertHistoryOnlyIs(marked, history);
    }

    /// The script list refuses no scripts and a script nested under `script/`.
    function testScriptNamesRefuseNoScriptsAndNestedScripts() external {
        Vm.DirEntry[] memory entries = new Vm.DirEntry[](2);
        entries[0] =
            VmSafe.DirEntry({errorMessage: "", path: "script/Build.sol", depth: 1, isDir: false, isSymlink: false});
        entries[1] = VmSafe.DirEntry({
            errorMessage: "", path: "script/20990101-top.s.sol", depth: 1, isDir: false, isSymlink: false
        });
        string[] memory names = this.externalScriptNames(entries);
        assertEq(names.length, 1, "one script");
        assertEq(names[0], "20990101-top", "its name");
        Vm.DirEntry[] memory none = new Vm.DirEntry[](1);
        none[0] = entries[0];
        vm.expectRevert(bytes("no scripts"));
        this.externalScriptNames(none);
        entries[1] = VmSafe.DirEntry({
            errorMessage: "", path: "script/x/20990101-nested.s.sol", depth: 2, isDir: false, isSymlink: false
        });
        vm.expectRevert(bytes("nested script script/x/20990101-nested.s.sol"));
        this.externalScriptNames(entries);
    }

    /// A history-only name with no script is refused.
    function testHistoryOnlyNameMustExist() external {
        this.externalAssertHistoryOnlyExists(historyOnly());
        vm.expectRevert(bytes("no script 29990101-gone"));
        this.externalAssertHistoryOnlyExists(one("29990101-gone"));
    }

    /// A marked script missing from the list, and a listed script that is not marked, are refused.
    function testHistoryOnlyMustMatchTheMarkedScripts() external {
        this.externalAssertHistoryOnlyIs(one("a"), one("a"));
        vm.expectRevert(bytes("history-only but not listed: b"));
        this.externalAssertHistoryOnlyIs(one("b"), one("a"));
        string[] memory two = new string[](2);
        two[0] = "a";
        two[1] = "b";
        vm.expectRevert(bytes("listed but no history test: b"));
        this.externalAssertHistoryOnlyIs(one("a"), two);
    }

    function externalMarkedScripts(string[] memory paths, string[] memory texts)
        external
        pure
        returns (string[] memory)
    {
        return markedScripts(paths, texts);
    }

    /// A duplicate marked name cannot hide a listed name that no test marks.
    function testHistoryOnlyRefusesADuplicateMark() external {
        string[] memory marked = new string[](2);
        marked[0] = "a";
        marked[1] = "a";
        vm.expectRevert(bytes("two history tests for a"));
        this.externalAssertHistoryOnlyIs(marked, one("a"));
        string[] memory listed = new string[](2);
        listed[0] = "a";
        listed[1] = "b";
        vm.expectRevert(bytes("two history tests for a"));
        this.externalAssertHistoryOnlyIs(marked, listed);
    }

    /// Only a `.t.sol` that imports the marker counts, named up to its first `.`.
    function testMarkedScriptsReadTheImport() external view {
        string[] memory paths = new string[](4);
        string[] memory texts = new string[](4);
        paths[0] = "test/script/20990101-a.history.t.sol";
        texts[0] = string.concat('import {X} from "', historyMarker(), '";');
        paths[1] = "test/script/20990101-b.t.sol";
        texts[1] = "contract B {}";
        paths[2] = "test/script/Harness.sol";
        texts[2] = string.concat('import {X} from "', historyMarker(), '";');
        paths[3] = "test/script/20990101-c.t.sol";
        texts[3] = string.concat('import {X, Y} from "', historyMarker(), '";');
        string[] memory marked = this.externalMarkedScripts(paths, texts);
        assertEq(marked.length, 2, "two marked");
        assertEq(marked[0], "20990101-a", "name up to the first dot");
        assertEq(marked[1], "20990101-c", "second marked");
    }

    /// The list ends at a key level with `options:`, and a trailing comment is stripped after any spaces.
    function testChoicesStopAtASiblingKeyAndStripSpacedComments() external view {
        string[] memory found = this.externalChoicesIn(
            "inputs:\n  network:\n    options:\n      - base  # two spaces\n      - 'bsc'  # quoted\n    default: base\n"
            "  sig: x\n",
            "network"
        );
        assertEq(found.length, 2, "two networks");
        assertEq(found[0], "base", "comment after two spaces");
        assertEq(found[1], "bsc", "quoted, comment after two spaces");
    }

    /// A line in the options block that does not start with a dash is refused.
    function testChoicesRefuseALineWithoutADash() external {
        vm.expectRevert(bytes("fixture input network has a line that is not a choice"));
        this.externalChoicesIn("inputs:\n  network:\n    options:\n      - base\n      x bsc\n", "network");
    }

    /// Only an input directly under the first `inputs:` is read, not a key of the same name elsewhere.
    function testChoicesReadTheDispatchInput() external view {
        string[] memory found = this.externalChoicesIn(
            "jobs:\n  script:\n    options:\n      - wrong\non:\n  workflow_dispatch:\n    inputs:\n      script:\n"
            "        options:\n          - right\n",
            "script"
        );
        assertEq(found.length, 1, "one choice");
        assertEq(found[0], "right", "the dispatch input");
    }

    /// A workflow without `inputs:`, or whose inputs end before the input, is refused.
    function testChoicesRefuseAnInputOutsideInputs() external {
        vm.expectRevert(bytes("fixture has no inputs"));
        this.externalChoicesIn("jobs:\n  script:\n    options:\n      - a\n", "script");
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn(
            "on:\n  inputs:\n    network:\n      options:\n        - base\njobs:\n  script:\n", "script"
        );
    }

    function externalAssertRefusingIsHistoryOnly(string[] memory names, string[] memory texts, string[] memory history)
        external
        pure
    {
        assertRefusingIsHistoryOnly(names, texts, history);
    }

    /// A refusing script must be history-only, and a history-only script must refuse; an error declaration alone is
    /// not a refusal.
    function testRefusingScriptsAreExactlyHistoryOnly() external {
        string[] memory texts = new string[](1);
        texts[0] = "error XRecordedByBackfill(uint256 chainId);\nrevert XRecordedByBackfill(block.chainid);";
        this.externalAssertRefusingIsHistoryOnly(one("a"), texts, one("a"));
        vm.expectRevert(bytes("refuses but not history-only: a"));
        this.externalAssertRefusingIsHistoryOnly(one("a"), texts, new string[](0));
        texts[0] = "error XRecordedByBackfill(uint256 chainId);";
        vm.expectRevert(bytes("history-only but runs: a"));
        this.externalAssertRefusingIsHistoryOnly(one("a"), texts, one("a"));
    }

    /// Only the `../lib/` import of `BackfilledHistoryScriptTest.sol` marks a test, not the file name from another path.
    function testMarkedScriptsNeedTheLibImport() external view {
        string[] memory paths = new string[](2);
        string[] memory texts = new string[](2);
        paths[0] = "test/script/20990101-a.t.sol";
        texts[0] = 'import {BackfilledHistoryScriptTest} from "./Backfilled' 'HistoryScriptTest.sol";';
        paths[1] = "test/script/20990101-b.t.sol";
        texts[1] = 'import {BackfilledHistoryScriptTest} from "../lib/Backfilled' 'HistoryScriptTest.sol";';
        string[] memory marked = this.externalMarkedScripts(paths, texts);
        assertEq(marked.length, 1, "one marked");
        assertEq(marked[0], "20990101-b", "the lib import");
    }

    /// The input search skips blank lines and comments, and ends at the first key at or above the level of `inputs:`.
    function testChoicesSearchOnlyTheInputsBlock() external {
        string[] memory found = this.externalChoicesIn(
            "on:\n  workflow_dispatch:\n    inputs:\n\n# a comment\n      script:\n        options:\n          - right\n",
            "script"
        );
        assertEq(found.length, 1, "one choice");
        assertEq(found[0], "right", "past a blank line and a comment");
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn(
            "on:\n  workflow_call:\n    inputs:\n      network:\n        options:\n          - base\n"
            "    secrets:\n      script:\n        options:\n          - wrong\n",
            "script"
        );
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn(
            "on:\n  workflow_dispatch:\n    inputs:\n      network:\n        options:\n          - base\n"
            "  workflow_call:\n    inputs:\n      script:\n        options:\n          - wrong\n",
            "script"
        );
    }

    /// A key of the input's name that ends the `inputs:` block, or follows an empty block, is not the input.
    function testChoicesRefuseTheKeyThatEndsTheBlock() external {
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn(
            "on:\n  workflow_dispatch:\n    inputs:\n      network:\n        options:\n          - base\n"
            "    script:\n      options:\n        - wrong\n",
            "script"
        );
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn(
            "inputs:\n  network:\n    options:\n      - base\nscript:\n  options:\n    - wrong\n", "script"
        );
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn("inputs:\nscript:\n  options:\n    - wrong\n", "script");
    }

    /// A key of the input's name nested under another input is not the input.
    function testChoicesReadOnlyAChildOfInputs() external {
        vm.expectRevert(bytes("fixture has no input script"));
        this.externalChoicesIn("inputs:\n  network:\n    script:\n      options:\n        - x\n", "script");
    }

    /// The parser trims an item's value, keeps an unterminated quote, and refuses an item that is not `- <value>`.
    function testChoicesReadEdgeItems() external {
        string[] memory found = this.externalChoicesIn(
            "inputs:\n  network:\n    options:\n      -   base\n      - 'bsc\n      - \"eth\n  sig: x\n", "network"
        );
        assertEq(found.length, 3, "three items");
        assertEq(found[0], "base", "trimmed");
        assertEq(found[1], "'bsc", "unterminated single quote kept");
        assertEq(found[2], "\"eth", "unterminated double quote kept");
        vm.expectRevert(bytes("fixture input network has a line that is not a choice"));
        this.externalChoicesIn("inputs:\n  network:\n    options:\n      - base\n      -xethereum\n", "network");
        vm.expectRevert(bytes("fixture input network has a line that is not a choice"));
        this.externalChoicesIn("inputs:\n  network:\n    options:\n      - base\n      -\n      - bsc\n", "network");
    }

    /// A script no workflow offers is refused unless it is history-only.
    function testAScriptNoWorkflowOffersIsRefused() external {
        string[] memory none = new string[](0);
        this.externalAssertOffered(one("20260813-execute-timelock-operations"), none, none);
        this.externalAssertOffered(
            one("20261030-backfill-migration-registry-v5"), one("20261030-backfill-migration-registry-v5"), none
        );
        this.externalAssertOffered(
            one("20261109-execute-revoke-service-signer-deposit-withdraw"),
            none,
            one("20261109-execute-revoke-service-signer-deposit-withdraw")
        );
        vm.expectRevert(bytes("no workflow offers 20261030-backfill-migration-registry-v5"));
        this.externalAssertOffered(one("20261030-backfill-migration-registry-v5"), none, none);
    }
}
