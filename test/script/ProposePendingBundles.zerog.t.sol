// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeBundleScript} from "rain-deploy-0.1.62/src/abstract/SafeBundleScript.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.62/src/lib/LibSafeTxBuilderJson.sol";

import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTestSafeOwnerAddition} from "../lib/LibTestSafeOwnerAddition.sol";
import {ProposePendingBundlesHarness} from "./ProposePendingBundlesHarness.sol";

/// @title ProposePendingBundlesZerogTest
/// @notice On 0G at a pinned block, before the nine migrations after the 0G orchestrator roles schedule, with the
/// Safe's pinned added owners, the combiner authors them from the repo's scripts in line order and combines them into
/// one transaction at nonce 8 that reproduces a known `safeTxHash`. With that transaction in the queue file, only what
/// the line declares after them is pending.
contract ProposePendingBundlesZerogTest is Test {
    /// A pinned 0G block at which the Safe's nonce is 8 and the line's head is the orchestrator roles schedule.
    uint256 internal constant ZEROG_BLOCK = 53_155_000;

    /// The Safe's nonce at `ZEROG_BLOCK`.
    uint256 internal constant NONCE = 8;

    /// The known `safeTxHash` at nonce 8 on the 0G token-owner Safe of the nine bundles' 25 calls concatenated,
    /// through `MultiSendCallOnly` v1.4.1.
    bytes32 internal constant KNOWN_SAFE_TX_HASH = 0x9aaaa1a36bb05fb3f933f9f4efa01619743c89fb3135565b31b6aee8d77754fb;

    string internal constant DIR = "out/test-pending-bundles/zerog";

    /// The 0G block that holds, as its first transaction, the execution of the token-owner Safe's MultiSend at
    /// nonce 6 (transaction 0x1b019144cd1433b94daa8b5f1d5e352f2c4dd75201b849c09de6f23b65958f0c).
    uint256 internal constant EXECUTED_BLOCK = 51_349_629;

    /// That MultiSend's `safeTxHash` at nonce 6.
    bytes32 internal constant EXECUTED_SAFE_TX_HASH =
        0xd4f3466aa8807642fcc67efbd0328c1e6155e4a88dae32d411336af4b1a1573c;

    /// The gas its transaction used, from its receipt.
    uint256 internal constant EXECUTED_GAS_USED = 316_653;

    function setUp() public {
        vm.createSelectFork(LibStoxDeployNetworks.ZEROG, ZEROG_BLOCK);
        LibTestSafeOwnerAddition.addPinnedOwner(vm);
    }

    function zerogSafe() internal pure returns (Safe) {
        return Safe(payable(LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_ZEROG));
    }

    function expectedMigrations() internal pure returns (string[] memory names) {
        names = new string[](9);
        names[0] = "script/20261111-qsep-set-fleet-authoriser.s.sol";
        names[1] = "script/20261123-execute-zerog-orchestrator-roles.s.sol";
        names[2] = "script/20261022-bind-beacon-initial-owner.s.sol";
        names[3] = "script/20261006-orchestrator-admin-to-timelock.s.sol";
        names[4] = "script/20261103-hand-safe-owned-base-vaults-to-timelock.s.sol";
        names[5] = "script/20261113-bind-orchestrator-config.s.sol";
        names[6] = "script/20261130-bind-authoriser-initial-admin.s.sol";
        names[7] = "script/20261207-fill-zerog-token-slots.s.sol";
        names[8] = "script/20261208-create-zerog-ant-zerostack.s.sol";
    }

    function writeEmptyQueue(string memory path) internal {
        vm.writeFile(path, '{"to":[],"value":[],"data":[],"operation":[],"nonce":[],"safeTxHash":[]}');
    }

    /// Every part's calls, in order.
    function allCalls(string memory summary) internal view returns (SafeTx[] memory all) {
        uint256 parts = vm.parseJsonUintArray(summary, ".partNonces").length;
        SafeTx[][] memory each = new SafeTx[][](parts);
        uint256 count = 0;
        for (uint256 k = 0; k < parts; k++) {
            (,, each[k]) =
                LibSafeTxBuilderJson.fromJson(vm, vm.readFile(string.concat(DIR, "/part-", vm.toString(k), ".json")));
            count += each[k].length;
        }
        all = new SafeTx[](count);
        uint256 at = 0;
        for (uint256 k = 0; k < parts; k++) {
            for (uint256 i = 0; i < each[k].length; i++) {
                all[at++] = each[k][i];
            }
        }
    }

    /// The calls of the first `migrations` migrations, in order.
    function leadingCalls(string memory summary, uint256 migrations) internal view returns (SafeTx[] memory calls) {
        SafeTx[] memory all = allCalls(summary);
        uint256[] memory perMigration = vm.parseJsonUintArray(summary, ".migrationCalls");
        uint256 count = 0;
        for (uint256 i = 0; i < migrations; i++) {
            count += perMigration[i];
        }
        calls = new SafeTx[](count);
        for (uint256 i = 0; i < count; i++) {
            calls[i] = all[i];
        }
    }

    /// The nine migrations after the schedule lead the pending ones, and their 25 calls at nonce 8 reproduce the known
    /// `safeTxHash`. With that transaction in the queue file, only what the line declares after them is pending. Cut to
    /// the nine, `run()` writes them as that one transaction (`assertTheNineAreOneTransaction`). Each `run()` has every
    /// script write and remove its artifact at the script's own fixed path under `out/`, so all three runs stay in this
    /// one test: runs in parallel tests would remove each other's artifacts.
    function testReproducesTheKnownSafeTxHash() external {
        assertEq(zerogSafe().nonce(), NONCE, "the Safe at nonce 8");
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES, "the line's head");

        vm.createDir(DIR, true);
        string memory queue = string.concat(DIR, "-queue.json");
        writeEmptyQueue(queue);
        ProposePendingBundlesHarness script = new ProposePendingBundlesHarness(DIR, queue, 0);
        uint256 before = vm.snapshotState();
        script.run();

        string memory summary = vm.readFile(string.concat(DIR, "/summary.json"));
        string[] memory migrations = vm.parseJsonStringArray(summary, ".migrations");
        string[] memory expected = expectedMigrations();
        assertGe(migrations.length, expected.length, "the nine at least");
        for (uint256 i = 0; i < expected.length; i++) {
            assertEq(migrations[i], expected[i], "in line order");
        }
        string memory stoppedAt = vm.parseJsonString(summary, ".stoppedAt");
        for (uint256 i = 0; i < expected.length; i++) {
            assertNotEq(stoppedAt, expected[i], "none of the nine refused");
        }
        assertEq(vm.parseJsonUintArray(summary, ".partNonces")[0], NONCE, "from nonce 8");
        uint256[] memory partGas = vm.parseJsonUintArray(summary, ".partGas");
        for (uint256 k = 0; k < partGas.length; k++) {
            assertLe(partGas[k], vm.parseJsonUint(summary, ".txGasBudget"), "within budget");
        }
        SafeTx[] memory nine = leadingCalls(summary, expected.length);
        assertEq(nine.length, 25, "25 calls");
        assertEq(LibSafeTx.multiSendSafeTxHash(zerogSafe(), nine, NONCE), KNOWN_SAFE_TX_HASH, "the known safeTxHash");

        // With that MultiSend in the queue file, the nine are not proposed again.
        SafeTx memory known = LibSafeTx.multiSendTx(nine);
        vm.revertToState(before);
        vm.writeFile(
            queue,
            string.concat(
                '{"to":["',
                vm.toString(known.to),
                '"],"value":["0"],"data":["',
                vm.toString(known.data),
                '"],"operation":[1],"nonce":[8],"safeTxHash":["',
                vm.toString(KNOWN_SAFE_TX_HASH),
                '"]}'
            )
        );
        script.run();
        summary = vm.readFile(string.concat(DIR, "/summary.json"));
        string[] memory after_ = vm.parseJsonStringArray(summary, ".migrations");
        assertEq(after_.length, migrations.length - expected.length, "only what follows the nine");
        for (uint256 i = 0; i < after_.length; i++) {
            assertEq(after_[i], migrations[expected.length + i], "the rest of the line");
        }
        assertEq(vm.parseJsonUint(summary, ".firstNonce"), NONCE + 1, "after the queue");

        vm.revertToState(before);
        assertTheNineAreOneTransaction();
    }

    /// The combiner's gas estimate of a bundle is at least the gas its transaction used on chain: the 0G orchestrator
    /// roles schedule's `bundle()` on the state the block before left is the MultiSend executed at nonce 6.
    function testTheEstimateCoversAnExecutedTransaction() external {
        vm.createSelectFork(LibStoxDeployNetworks.ZEROG, EXECUTED_BLOCK - 1);
        LibTestSafeOwnerAddition.addPinnedOwner(vm);
        assertEq(zerogSafe().nonce(), 6, "before it executed");
        SafeTx[] memory bundle = SafeBundleScript(
                vm.deployCode("script/20261123-schedule-zerog-orchestrator-roles.s.sol:ScheduleZerogOrchestratorRoles")
            ).bundle();
        assertEq(LibSafeTx.bundleSafeTxHash(zerogSafe(), bundle, 6), EXECUTED_SAFE_TX_HASH, "the executed transaction");

        ProposePendingBundlesHarness script = new ProposePendingBundlesHarness("", "", 0);
        assertGe(script.estimate(bundle), EXECUTED_GAS_USED, "at least the gas used");
    }

    /// With the repo's scripts cut to the nine and the head they follow, the summary's single transaction at nonce 8
    /// has the known `safeTxHash`, as `run()` writes it.
    function assertTheNineAreOneTransaction() internal {
        string memory dir = string.concat(DIR, "-nine");
        vm.createDir(dir, true);
        string memory queue = string.concat(dir, "-queue.json");
        writeEmptyQueue(queue);
        ProposePendingBundlesHarness script = new ProposePendingBundlesHarness(dir, queue, 0);
        string[] memory nine = expectedMigrations();
        string[] memory keep = new string[](nine.length + 1);
        keep[0] = "script/20261123-schedule-zerog-orchestrator-roles.s.sol";
        for (uint256 i = 0; i < nine.length; i++) {
            keep[i + 1] = nine[i];
        }
        script.keepOnly(keep);
        script.run();

        string memory summary = vm.readFile(string.concat(dir, "/summary.json"));
        assertEq(vm.parseJsonStringArray(summary, ".migrations").length, nine.length, "the nine");
        assertEq(vm.parseJsonString(summary, ".stoppedAt"), "", "none refused");
        uint256[] memory nonces = vm.parseJsonUintArray(summary, ".partNonces");
        assertEq(nonces.length, 1, "one transaction");
        assertEq(nonces[0], NONCE, "at nonce 8");
        assertEq(vm.parseJsonBytes32Array(summary, ".partSafeTxHashes")[0], KNOWN_SAFE_TX_HASH, "the known safeTxHash");
    }
}
