// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {Vm, VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {SafeBundleScript} from "rain-deploy-0.1.61/src/abstract/SafeBundleScript.sol";
import {LibSafeFork} from "rain-deploy-0.1.61/src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.61/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.61/src/lib/LibSafeTxBuilderJson.sol";

import {ScriptDeclaration} from "../src/interface/IStoxScript.sol";
import {LibPendingBundles, Touched} from "../src/lib/LibPendingBundles.sol";
import {LibProposerSignature} from "../src/lib/LibProposerSignature.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibSafeQueue, SafeQueue} from "../src/lib/LibSafeQueue.sol";
import {LibStoxMigrations, LineHeadMismatch, RecordMismatch} from "../src/lib/LibStoxMigrations.sol";
import {BuildMigrations} from "./BuildMigrations.sol";

/// @notice A pending script's `run()` failed in a way that is not a refusal from its pre-flight: it reverted after its
/// Safe transaction executed (its post-state does not hold), with a Panic, a reason string or no revert data, or the
/// script has no `run()`. A migration that fails like this is broken, so nothing is proposed for the chain.
/// @param script The script's path.
/// @param reason The revert data.
error ScriptFailed(string script, bytes reason);

/// @notice A script's `run()` returned without the Safe executing a transaction.
/// @param script The script's path.
error NoBundleExecuted(string script);

/// @notice The hash a script's `run()` returned is not the hash of the transaction the Safe executed.
/// @param script The script's path.
/// @param returned The returned hash.
/// @param executed The executed transaction's hash.
error RunHashMismatch(string script, bytes32 returned, bytes32 executed);

/// @notice One script's bundle alone does not fit the gas budget, so no split can carry it.
/// @param script The script's path.
/// @param estimate The bundle's gas estimate.
/// @param budget The budget.
error BundleOverGasBudget(string script, uint256 estimate, uint256 budget);

/// @notice One script's bundle alone carries more data than one Safe transaction may (`txDataLimit()`), so no split
/// can carry it.
/// @param script The script's path.
/// @param length The bundle's data length, in bytes.
/// @param limit The limit.
error BundleOverDataLimit(string script, uint256 length, uint256 limit);

/// @notice After the combined transactions, the Safe's nonce is not past the last of them.
/// @param expected The nonce after the last transaction.
/// @param actual The Safe's nonce.
error CombinedNonceMismatch(uint256 expected, uint256 actual);

/// @notice The summary is for another chain.
/// @param expected This chain.
/// @param actual The summary's chain.
error SummaryChainMismatch(uint256 expected, uint256 actual);

/// @notice The summary is for another Safe than the chain's token-owner Safe.
/// @param expected The chain's token-owner Safe.
/// @param actual The summary's Safe.
error SummarySafeMismatch(address expected, address actual);

/// @notice The Safe's nonce moved since the summary was authored.
/// @param expected The nonce at authoring.
/// @param actual The live nonce.
error LiveNonceMoved(uint256 expected, uint256 actual);

/// @notice The root line's head moved since the summary was authored.
/// @param expected The head at authoring.
/// @param actual The live head.
error LiveHeadMoved(bytes32 expected, bytes32 actual);

/// @notice The Safe's queue differs from the one the summary was authored on.
/// @param index The first differing entry, or the shorter length.
error QueueChanged(uint256 index);

/// @notice A proposal in the summary does not match what it is derived from.
/// @param part The proposal's index.
/// @param field The first mismatching field.
error ProposalMismatch(uint256 part, string field);

/// @notice The Safe's queue does not reach the nonce of the first proposal.
/// @param expected The first proposal's nonce.
/// @param actual The Safe's nonce after the queue below it.
error QueueBelowProposalsMissing(uint256 expected, uint256 actual);

/// @notice The Safe's queue holds another transaction at a proposal's nonce.
/// @param nonce The nonce.
/// @param queued The queued transaction's hash.
/// @param proposed The proposal's hash.
error CompetingProposal(uint256 nonce, bytes32 queued, bytes32 proposed);

/// @notice The migrations authored now are not the ones the summary holds.
/// @param index The first differing migration.
error AuthoredMigrationsMismatch(uint256 index);

/// @notice Where the summary says authoring stopped, or why, is not what authoring finds now.
/// @param field The mismatching field: `stoppedAt` or `stopReason`.
error SummaryStopMismatch(string field);

/// @notice The fork could not be returned to a state snapshot, so what follows would run on the wrong state.
/// @param snapshot The snapshot.
error SnapshotNotReverted(uint256 snapshot);

/// @notice The bundles authored for the pending migrations, in line order, up to the first whose pre-flight refuses.
struct Authored {
    string[] paths;
    bytes32[] ids;
    SafeTx[][] bundles;
    string stoppedAt;
    bytes stopReason;
}

/// @notice One Safe transaction of consecutive bundles.
struct Part {
    uint256 from;
    uint256 to;
    uint256 nonce;
    SafeTx outer;
    SafeTx[] inner;
    bytes32 safeTxHash;
    uint256 gas;
}

/// @title ProposePendingBundles
/// @notice Combines every migration still to be recorded on the selected chain into the fewest Safe transactions
/// that fit its gas limit, so the owners sign once per transaction instead of once per migration.
///
/// `run()` reads the Safe's queue from the file at `SAFE_QUEUE` (the format of `rainix-static safe-queue`), executes it
/// on the fork and only then checks the Safe on its pinned policy, so a migration that is recorded or queued is never
/// authored again and a queued owner change is judged by the state it leaves. It then runs each pending script's own
/// `run()` in line order, keeps the Safe transaction it executed and executes only that on the state before it, so
/// each script authors on what the bundles before it leave and nothing else. It stops at the first script whose
/// pre-flight refuses with a custom error before its Safe transaction executes; any other failure reverts
/// `ScriptFailed`, so nothing is proposed for the chain. From the same state it executes the captured bundles again,
/// concatenated into consecutive `MultiSendCallOnly` transactions from the Safe's next free nonce, starting a new
/// transaction only where the next bundle would take one past `txGasBudget()` or `txDataLimit()`, and requires the
/// line to end at the last migration, each recorded, the nonce past the last transaction and the Safe on its pinned
/// policy. It writes, under `outDir()`, one Safe Transaction Builder JSON per transaction (`part-<k>.json`), named
/// with the migrations it holds (`partName`), and `summary.json`.
///
/// `verify(dir)` re-derives the same transactions from the scripts at this commit, the live chain and the queue
/// below the first proposal, and refuses any difference. `checkProposal(dir)` refuses a summary whose chain, Safe,
/// nonce, line head or queue moved since it was authored; it is the last check before proposing, after `verify`.
///
/// Do not run `run-script` on a chain while these transactions are queued there: it reads the queue from another Safe
/// service and can author the same migration again.
contract ProposePendingBundles is Script {
    string internal constant SCRIPTS = "script";

    mapping(bytes32 => uint256) private sSeen;
    uint256 private sGeneration;

    /// @dev The slots that executions earlier in this forge transaction changed: dirty on the fork, where a write
    /// costs 100, and clean on chain. Kept in this contract's storage, so that a snapshot revert, which makes the
    /// fork's slots clean again, also forgets these.
    mapping(bytes32 => bool) private sWrittenEarlier;

    /// @return The Safe the transactions are for: the chain's pinned token-owner Safe.
    function queueSafe() external view returns (address) {
        return LibSafeInvariants.safeForChainId(block.chainid);
    }

    /// @notice Authors, combines, simulates and writes the chain's pending migrations.
    function run() external {
        // Everything this forge transaction touches is recorded from here, for the gas estimate (`checkpoint`).
        vm.startStateDiffRecording();
        // The owner policy is checked once the queue has executed, as each script's pre-flight checks it: a queued
        // owner change would otherwise fail it before or after the queue.
        Safe chainSafe = Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
        uint256 liveNonce = chainSafe.nonce();
        bytes32 liveHead = LibStoxMigrations.head();
        string memory dir = outDir();
        if (vm.isDir(dir)) vm.removeDir(dir, true);
        vm.createDir(dir, true);

        SafeQueue memory queue = LibSafeQueue.read(vm, queueFile());
        LibSafeQueue.replay(vm, chainSafe, queue);
        LibSafeInvariants.assertTokenOwnerSafePolicy(chainSafe);

        Authored memory authored = authorPending(chainSafe);
        Part[] memory parts = combine(chainSafe, authored);
        assertCombined(chainSafe, authored, parts);

        vm.stopAndReturnStateDiff();

        writeParts(dir, chainSafe, authored, parts);
        writeSummary(dir, chainSafe, liveNonce, liveHead, queue, authored, parts);
        logParts(chainSafe, authored, parts);
    }

    /// @notice Re-derives the transactions in `dir` from the scripts at this commit, the live chain and the Safe's
    /// queue below the first of them, and reverts on any difference; then logs each transaction's nonce and
    /// `safeTxHash`, the hash a signer's device shows. The queue is read from the file at `SAFE_QUEUE`; queued
    /// transactions at the proposals' nonces must be the proposals.
    /// @param dir The directory `run()` wrote.
    function verify(string calldata dir) external {
        vm.startStateDiffRecording();
        string memory summary = vm.readFile(string.concat(dir, "/summary.json"));
        Safe chainSafe = summarySafe(summary);
        uint256[] memory partNonces = vm.parseJsonUintArray(summary, ".partNonces");
        bytes32[] memory partHashes = vm.parseJsonBytes32Array(summary, ".partSafeTxHashes");
        uint256 firstNonce = vm.parseJsonUint(summary, ".firstNonce");

        SafeQueue memory queue = LibSafeQueue.read(vm, queueFile());
        LibSafeQueue.replay(vm, chainSafe, queue, firstNonce);
        assertNoCompetingProposal(queue, firstNonce, partHashes);
        if (chainSafe.nonce() != firstNonce) revert QueueBelowProposalsMissing(firstNonce, chainSafe.nonce());
        LibSafeInvariants.assertTokenOwnerSafePolicy(chainSafe);

        Authored memory authored = summaryMigrations(summary, authorPending(chainSafe));
        Part[] memory parts = regroup(chainSafe, authored, vm.parseJsonUintArray(summary, ".migrationParts"));
        for (uint256 k = 0; k < parts.length; k++) {
            if (parts[k].nonce != partNonces[k]) revert ProposalMismatch(k, "nonce");
            if (parts[k].safeTxHash != partHashes[k]) revert ProposalMismatch(k, "safeTxHash");
            string memory json = vm.readFile(partPath(dir, k));
            LibSafeTxBuilderJson.requireMatches(vm, json, address(chainSafe), parts[k].inner);
            if (
                keccak256(bytes(vm.parseJsonString(json, ".meta.name")))
                    != keccak256(bytes(partName(authored, parts, k)))
            ) {
                revert ProposalMismatch(k, "name");
            }
        }
        if (partNonces.length != parts.length) revert ProposalMismatch(parts.length, "count");
        assertCombined(chainSafe, authored, parts);
        vm.stopAndReturnStateDiff();
        console2.log("Transactions verified against the scripts, the live chain and the Safe's queue.");
        logParts(chainSafe, authored, parts);
    }

    /// @notice Reverts unless the summary in `dir` still holds on the live chain: the chain and its Safe, the Safe's
    /// nonce and the root line's head as they were at authoring, the queue at `SAFE_QUEUE` the one the summary was
    /// authored on, and each proposal at the next nonce after the queue, hashed by the Safe as the summary says,
    /// carrying its Transaction Builder JSON's transactions. Run right before proposing, after `verify`, which
    /// re-executes the proposals and checks the Safe's policy.
    /// @param dir The directory `run()` wrote.
    function checkProposal(string calldata dir) external view {
        string memory summary = vm.readFile(string.concat(dir, "/summary.json"));
        Safe chainSafe = summarySafe(summary);
        uint256 liveNonce = vm.parseJsonUint(summary, ".liveNonce");
        if (chainSafe.nonce() != liveNonce) revert LiveNonceMoved(liveNonce, chainSafe.nonce());
        bytes32 liveHead = vm.parseJsonBytes32(summary, ".liveHead");
        if (LibStoxMigrations.head() != liveHead) revert LiveHeadMoved(liveHead, LibStoxMigrations.head());
        assertSameQueue(summary, LibSafeQueue.read(vm, queueFile()));

        uint256[] memory partNonces = vm.parseJsonUintArray(summary, ".partNonces");
        bytes32[] memory partHashes = vm.parseJsonBytes32Array(summary, ".partSafeTxHashes");
        uint256 queueLength = vm.parseJsonUintArray(summary, ".queueNonces").length;
        for (uint256 k = 0; k < partNonces.length; k++) {
            if (partNonces[k] != liveNonce + queueLength + k) revert ProposalMismatch(k, "nonce");
            checkPart(chainSafe, summary, dir, k, partNonces[k], partHashes[k]);
        }
        console2.log("Proposals still hold on the live chain:", partNonces.length);
    }

    /// @notice Reverts unless the summary's proposal `k` hashes to `safeTxHash` at `nonce` on the Safe and carries
    /// its Transaction Builder JSON's transactions, and that JSON is for this chain and this Safe.
    function checkPart(
        Safe chainSafe,
        string memory summary,
        string memory dir,
        uint256 k,
        uint256 nonce,
        bytes32 safeTxHash
    ) internal view {
        SafeTx memory outer = summaryOuter(summary, k);
        if (LibSafeTx.safeTxHash(chainSafe, outer, nonce) != safeTxHash) revert ProposalMismatch(k, "safeTxHash");
        (uint256 chainId, address partSafe, SafeTx[] memory inner) =
            LibSafeTxBuilderJson.fromJson(vm, vm.readFile(partPath(dir, k)));
        if (chainId != block.chainid) revert ProposalMismatch(k, "chainId");
        if (partSafe != address(chainSafe)) revert ProposalMismatch(k, "safe");
        SafeTx memory bundled = LibSafeTx.bundleTx(inner);
        if (bundled.to != outer.to || bundled.value != outer.value || bundled.operation != outer.operation) {
            revert ProposalMismatch(k, "outer");
        }
        if (keccak256(bundled.data) != keccak256(outer.data)) revert ProposalMismatch(k, "data");
    }

    /// @notice Executes `outer` through `chainSafe` with `signatures` and measures it. This contract calls it on
    /// itself, so that the measured call starts from a frame whose memory is empty, as a transaction's first frame
    /// does, and not from the caller's grown memory.
    /// @param chainSafe The Safe.
    /// @param outer The Safe transaction.
    /// @param signatures The signatures.
    /// @return used The gas `execTransaction` used; the gas limit it needs can be higher.
    function measureExecution(Safe chainSafe, SafeTx calldata outer, bytes calldata signatures)
        external
        returns (uint256 used)
    {
        SafeTx memory txn = outer;
        bytes memory sigs = signatures;
        uint256 before = gasleft();
        bool ok = LibSafeFork.exec(chainSafe, txn, sigs);
        used = before - gasleft();
        if (!ok) revert LibSafeFork.ExecFailed(address(chainSafe));
    }

    /// @notice The proposer's address, from the public key of its KMS key version, reverting unless it is `expected`,
    /// so that no grant is asked for and nothing is signed with another key.
    /// @param publicKey The DER SubjectPublicKeyInfo in the PEM KMS returns for the key version.
    /// @param expected The proposer the run is configured with.
    /// @return The proposer.
    function proposerAddress(bytes calldata publicKey, address expected) external pure returns (address) {
        return LibProposerSignature.checkProposer(publicKey, expected);
    }

    /// @notice The proposer's signature of `safeTxHash` as the Safe Queue Service takes a delegate's, `r || s || v`,
    /// from the DER signature KMS made over the hash itself: `s` low and `v` the one that recovers `proposer`. The
    /// signature, with the hash and the proposer, is what `proposals.json` records for a watcher to verify offline.
    /// @param safeTxHash The proposal's hash.
    /// @param der The DER signature.
    /// @param proposer The proposer.
    /// @return The signature.
    function proposerSignature(bytes32 safeTxHash, bytes calldata der, address proposer)
        external
        pure
        returns (bytes memory)
    {
        return LibProposerSignature.toSafeSignature(safeTxHash, der, proposer);
    }

    /// @notice Every script under `script/` with its declaration on `chainId` and its declaring contract, deployed.
    /// @param chainId The chain id.
    /// @return paths Each script's path.
    /// @return declared Each script's declaration.
    /// @return instances Each script's declaring contract.
    function scripts(uint256 chainId)
        internal
        virtual
        returns (string[] memory paths, ScriptDeclaration[] memory declared, address[] memory instances)
    {
        return new BuildMigrations().discover(SCRIPTS, chainId);
    }

    /// @return The gas a Safe transaction may use on the selected chain.
    function txGasBudget() internal view virtual returns (uint256) {
        return LibPendingBundles.txGasBudget(block.chainid, block.gaslimit);
    }

    /// @return The most bytes of `data` a Safe transaction may carry.
    function txDataLimit() internal view virtual returns (uint256) {
        return LibPendingBundles.TX_DATA_LIMIT;
    }

    /// @return Where `run()` writes.
    function outDir() internal view virtual returns (string memory) {
        return string.concat("out/pending-bundles/", vm.toString(block.chainid));
    }

    /// @return The Safe's queue file.
    function queueFile() internal view virtual returns (string memory) {
        return vm.envString("SAFE_QUEUE");
    }

    /// @notice The pending migrations' bundles, each authored by its script's `run()` on top of the bundles before it
    /// (`authorOne`), up to the first script that refuses. The fork is left as it was.
    /// @param chainSafe The Safe.
    /// @return authored The bundles.
    function authorPending(Safe chainSafe) internal returns (Authored memory authored) {
        (string[] memory paths, ScriptDeclaration[] memory declared, address[] memory instances) =
            scripts(block.chainid);
        uint256[] memory pending = LibPendingBundles.pendingAfter(declared, LibStoxMigrations.head());
        authored.paths = new string[](pending.length);
        authored.ids = new bytes32[](pending.length);
        authored.bundles = new SafeTx[][](pending.length);

        checkpoint();
        uint256 start = vm.snapshotState();
        uint256 count = 0;
        console2.log("==== PER-SCRIPT AUTHORING BEGIN ====");
        console2.log(
            "Each script below logs its own Bundle SafeTxHash. Those hashes are intermediate: DO NOT SIGN THEM."
        );
        for (; count < pending.length; count++) {
            uint256 at = pending[count];
            (SafeTx[] memory bundle, bytes memory reason) =
                authorOne(chainSafe, paths[at], instances[at], declared[at].id);
            if (bundle.length == 0) {
                authored.stoppedAt = paths[at];
                authored.stopReason = reason;
                break;
            }
            authored.paths[count] = paths[at];
            authored.ids[count] = declared[at].id;
            authored.bundles[count] = bundle;
        }
        console2.log("==== PER-SCRIPT AUTHORING END ====");
        console2.log("The per-script hashes above are intermediate. The transactions to sign are listed at the end.");
        checkpoint();
        if (!vm.revertToStateAndDelete(start)) revert SnapshotNotReverted(start);
        string[] memory authoredPaths = authored.paths;
        bytes32[] memory ids = authored.ids;
        SafeTx[][] memory bundles = authored.bundles;
        assembly ("memory-safe") {
            mstore(authoredPaths, count)
            mstore(ids, count)
            mstore(bundles, count)
        }
    }

    /// @notice Runs `instance`'s `run()`, captures the Safe transaction it executed, returns the fork to the state
    /// before `run()` and executes that transaction alone through the Safe, so the next script sees exactly what the
    /// chain will after it. Reverts `ScriptFailed` unless
    /// a failing `run()` is a refusal from the script's pre-flight (`LibPendingBundles.isCustomError` of its revert
    /// data, with no Safe transaction executed before it).
    /// @return bundle The bundle, empty when the script refused.
    /// @return reason The revert data of a script that refused.
    function authorOne(Safe chainSafe, string memory path, address instance, bytes32 id)
        internal
        returns (SafeTx[] memory bundle, bytes memory reason)
    {
        uint256 nonce = chainSafe.nonce();
        checkpoint();
        uint256 beforeRun = vm.snapshotState();
        try SafeBundleScript(instance).run() returns (bytes32 returned) {
            SafeTx memory executed = executedBy(checkpoint(), chainSafe, path);
            bytes32 executedHash = LibSafeTx.safeTxHash(chainSafe, executed, nonce);
            if (returned != executedHash) revert RunHashMismatch(path, returned, executedHash);
            // The next script authors on what this bundle leaves on chain, not on whatever else `run()` left.
            checkpoint();
            if (!vm.revertToStateAndDelete(beforeRun)) revert SnapshotNotReverted(beforeRun);
            LibSafeFork.execute(vm, chainSafe, executed);
            bytes32 lineHead = LibStoxMigrations.head();
            if (lineHead != id) revert LineHeadMismatch(lineHead);
            bundle = LibPendingBundles.unpack(executed);
            if (bundle.length == 0) revert NoBundleExecuted(path);
        } catch (bytes memory failure) {
            bool executed = safeExecuted(checkpoint(), chainSafe);
            vm.deleteStateSnapshot(beforeRun);
            if (executed || !LibPendingBundles.isCustomError(failure)) revert ScriptFailed(path, failure);
            console2.log("Stopped at", path);
            console2.logBytes(failure);
            reason = failure;
        }
    }

    /// @notice Whether `chainSafe` was called to execute a transaction among `accesses`, reverted or not.
    function safeExecuted(VmSafe.AccountAccess[] memory accesses, Safe chainSafe) internal pure returns (bool) {
        for (uint256 i = 0; i < accesses.length; i++) {
            if (isExecTransaction(accesses[i], chainSafe)) return true;
        }
        return false;
    }

    /// @notice Whether `access` is a call to `chainSafe`'s `execTransaction`.
    function isExecTransaction(VmSafe.AccountAccess memory access, Safe chainSafe) internal pure returns (bool) {
        return access.account == address(chainSafe) && access.kind == VmSafe.AccountAccessKind.Call
            && access.data.length >= 4 && LibPendingBundles.selector(access.data) == Safe.execTransaction.selector;
    }

    /// @notice The first Safe transaction `chainSafe` executed among `accesses`.
    function executedBy(VmSafe.AccountAccess[] memory accesses, Safe chainSafe, string memory path)
        internal
        pure
        returns (SafeTx memory)
    {
        for (uint256 i = 0; i < accesses.length; i++) {
            if (!accesses[i].reverted && isExecTransaction(accesses[i], chainSafe)) {
                return LibPendingBundles.decodeExecTransaction(accesses[i].data);
            }
        }
        revert NoBundleExecuted(path);
    }

    /// @notice Executes `authored`'s bundles through the Safe from its nonce, in the fewest consecutive transactions
    /// each within `txGasBudget()` and `txDataLimit()`: a transaction takes the next bundle while its data and its
    /// estimate with that bundle fit.
    /// @return parts The transactions, executed.
    function combine(Safe chainSafe, Authored memory authored) internal returns (Part[] memory parts) {
        uint256 count = authored.bundles.length;
        parts = new Part[](count);
        uint256 partCount = 0;
        uint256 from = 0;
        uint256 budget = txGasBudget();
        while (from < count) {
            uint256 to = from + 1;
            assertWithinDataLimit(authored, from, to);
            uint256 gas = measured(chainSafe, authored.bundles, from, to);
            if (gas > budget) revert BundleOverGasBudget(authored.paths[from], gas, budget);
            while (to < count) {
                if (dataLength(authored.bundles, from, to + 1) > txDataLimit()) break;
                uint256 more = measured(chainSafe, authored.bundles, from, to + 1);
                if (more > budget) break;
                gas = more;
                to++;
            }
            parts[partCount++] = execute(chainSafe, authored.bundles, from, to, gas);
            from = to;
        }
        assembly ("memory-safe") {
            mstore(parts, partCount)
        }
    }

    /// @notice Executes `authored`'s bundles through the Safe in the transactions `migrationParts` assigns them to, and
    /// reverts unless each transaction fits `txGasBudget()` and `txDataLimit()`.
    /// @param migrationParts Each bundle's transaction, non-decreasing from zero without a gap.
    /// @return parts The transactions, executed.
    function regroup(Safe chainSafe, Authored memory authored, uint256[] memory migrationParts)
        internal
        returns (Part[] memory parts)
    {
        uint256 count = authored.bundles.length;
        if (migrationParts.length != count) revert AuthoredMigrationsMismatch(migrationParts.length);
        parts = new Part[](count);
        uint256 partCount = 0;
        uint256 from = 0;
        uint256 budget = txGasBudget();
        while (from < count) {
            if (migrationParts[from] != partCount) revert ProposalMismatch(partCount, "grouping");
            uint256 to = from + 1;
            while (to < count && migrationParts[to] == partCount) {
                to++;
            }
            assertWithinDataLimit(authored, from, to);
            uint256 gas = measured(chainSafe, authored.bundles, from, to);
            if (gas > budget) revert BundleOverGasBudget(authored.paths[from], gas, budget);
            parts[partCount++] = execute(chainSafe, authored.bundles, from, to, gas);
            from = to;
        }
        assembly ("memory-safe") {
            mstore(parts, partCount)
        }
    }

    /// @notice Reverts unless `authored.bundles[from..to)` as one Safe transaction carries at most `txDataLimit()`
    /// bytes of data.
    function assertWithinDataLimit(Authored memory authored, uint256 from, uint256 to) internal view {
        uint256 length = dataLength(authored.bundles, from, to);
        if (length > txDataLimit()) revert BundleOverDataLimit(authored.paths[from], length, txDataLimit());
    }

    /// @notice The data length of `bundles[from..to)` as one Safe transaction.
    function dataLength(SafeTx[][] memory bundles, uint256 from, uint256 to) internal view returns (uint256) {
        return LibSafeTx.bundleTx(LibPendingBundles.concat(bundles, from, to)).data.length;
    }

    /// @notice The gas estimate of `bundles[from..to)` as one Safe transaction at the Safe's nonce. The fork is left
    /// as it was.
    function measured(Safe chainSafe, SafeTx[][] memory bundles, uint256 from, uint256 to)
        internal
        returns (uint256 gas)
    {
        checkpoint();
        uint256 snapshot = vm.snapshotState();
        SafeTx memory outer = LibSafeTx.bundleTx(LibPendingBundles.concat(bundles, from, to));
        uint256 threshold = chainSafe.getThreshold();
        address[] memory approvers =
            LibSafeFork.approve(vm, chainSafe, LibSafeTx.safeTxHash(chainSafe, outer, chainSafe.nonce()), threshold);
        bytes memory signatures = LibSafeTx.approvedHashSignatures(approvers);
        checkpoint();
        uint256 used = this.measureExecution(chainSafe, outer, signatures);
        VmSafe.AccountAccess[] memory accesses = vm.stopAndReturnStateDiff();
        vm.startStateDiffRecording();
        Touched memory touchedState = touched(accesses);
        bytes memory execCalldata = abi.encodeCall(
            Safe.execTransaction,
            (outer.to, outer.value, outer.data, outer.operation, 0, 0, 0, address(0), payable(address(0)), signatures)
        );
        gas = LibPendingBundles.txGasEstimate(used, execCalldata.length, touchedState, threshold);
        if (!vm.revertToStateAndDelete(snapshot)) revert SnapshotNotReverted(snapshot);
    }

    /// @notice The distinct accounts and storage slots among `accesses`, all charged their cold access on top: with
    /// state diff recording on, the fork may charge an account or slot first touched as warm, depending on the forge
    /// version, and this covers the warm case and errs high in the cold one. And the slots they change
    /// that an earlier execution in this forge transaction changed (`checkpoint`), dirty on the fork, split by whether
    /// the slot held zero before; a slot first changed in `accesses` is clean on the fork as on chain, and its first
    /// write was charged in full. A slot that any access saw at zero counts as set from zero, the dearer write, as the
    /// order of storage accesses across call frames in a state diff is not the order they ran in. This contract's own
    /// account and storage are not counted: it stands in for the sender, and its writes are its bookkeeping.
    function touched(VmSafe.AccountAccess[] memory accesses) internal returns (Touched memory result) {
        uint256 generation = ++sGeneration;
        for (uint256 i = 0; i < accesses.length; i++) {
            address account = accesses[i].account;
            if (account != address(this) && firstSeen(keccak256(abi.encode(account)), generation)) result.accounts++;
            VmSafe.StorageAccess[] memory storageAccesses = accesses[i].storageAccesses;
            for (uint256 j = 0; j < storageAccesses.length; j++) {
                VmSafe.StorageAccess memory access = storageAccesses[j];
                if (access.account == address(this)) continue;
                bytes32 key = keccak256(abi.encode(access.account, access.slot));
                if (firstSeen(key, generation)) result.slots++;
                if (access.previousValue == 0) firstSeen(keccak256(abi.encode(key, "zero")), generation);
                if (access.isWrite && access.previousValue != access.newValue) {
                    firstSeen(keccak256(abi.encode(key, "changed")), generation);
                }
            }
        }
        for (uint256 i = 0; i < accesses.length; i++) {
            VmSafe.StorageAccess[] memory storageAccesses = accesses[i].storageAccesses;
            for (uint256 j = 0; j < storageAccesses.length; j++) {
                bytes32 key = keccak256(abi.encode(storageAccesses[j].account, storageAccesses[j].slot));
                if (sSeen[keccak256(abi.encode(key, "changed"))] != generation) continue;
                if (!sWrittenEarlier[key]) continue;
                if (!firstSeen(keccak256(abi.encode(key, "counted")), generation)) continue;
                if (sSeen[keccak256(abi.encode(key, "zero"))] == generation) result.slotsSetFromZero++;
                else result.slotsReset++;
            }
        }
    }

    /// @notice Records the slots this forge transaction changed since the last checkpoint as written earlier
    /// (`sWrittenEarlier`), and returns everything it touched since. Recording runs from the start of `run()` and
    /// `verify()`. A checkpoint comes before every snapshot is taken, so that the writes before it are marked in the
    /// snapshot and a revert to it keeps them, and before every snapshot revert, so that a write the revert takes off
    /// the fork is forgotten with it. A write reverted with its call frame is still recorded, which only raises the
    /// estimate.
    /// @return accesses What was touched since the last checkpoint.
    function checkpoint() internal returns (VmSafe.AccountAccess[] memory accesses) {
        accesses = vm.stopAndReturnStateDiff();
        vm.startStateDiffRecording();
        for (uint256 i = 0; i < accesses.length; i++) {
            VmSafe.StorageAccess[] memory storageAccesses = accesses[i].storageAccesses;
            for (uint256 j = 0; j < storageAccesses.length; j++) {
                VmSafe.StorageAccess memory access = storageAccesses[j];
                if (access.account == address(this) || !access.isWrite || access.previousValue == access.newValue) {
                    continue;
                }
                sWrittenEarlier[keccak256(abi.encode(access.account, access.slot))] = true;
            }
        }
    }

    function firstSeen(bytes32 key, uint256 generation) internal returns (bool) {
        if (sSeen[key] == generation) return false;
        sSeen[key] = generation;
        return true;
    }

    /// @notice Executes `bundles[from..to)` through the Safe as one transaction at its nonce.
    function execute(Safe chainSafe, SafeTx[][] memory bundles, uint256 from, uint256 to, uint256 gas)
        internal
        returns (Part memory part)
    {
        part.from = from;
        part.to = to;
        part.inner = LibPendingBundles.concat(bundles, from, to);
        part.outer = LibSafeTx.bundleTx(part.inner);
        part.nonce = chainSafe.nonce();
        part.safeTxHash = LibSafeTx.safeTxHash(chainSafe, part.outer, part.nonce);
        part.gas = gas;
        LibSafeFork.execute(vm, chainSafe, part.outer);
    }

    /// @notice Reverts unless, after `parts`, every authored migration is recorded in this block, the line ends at
    /// the last of them, the Safe's nonce is past the last transaction and the Safe is on its pinned policy.
    function assertCombined(Safe chainSafe, Authored memory authored, Part[] memory parts) internal view {
        for (uint256 i = 0; i < authored.ids.length; i++) {
            uint256 record = LibStoxMigrations.applied(authored.ids[i]);
            // forge-lint: disable-next-line(block-timestamp)
            if (record != block.timestamp) revert RecordMismatch(authored.ids[i], block.timestamp, record);
        }
        if (authored.ids.length > 0) {
            bytes32 lineHead = LibStoxMigrations.head();
            if (lineHead != authored.ids[authored.ids.length - 1]) revert LineHeadMismatch(lineHead);
        }
        if (parts.length > 0) {
            uint256 expected = parts[parts.length - 1].nonce + 1;
            if (chainSafe.nonce() != expected) revert CombinedNonceMismatch(expected, chainSafe.nonce());
        }
        LibSafeInvariants.assertTokenOwnerSafePolicy(chainSafe);
    }

    /// @notice Reverts if the queue holds, at a proposal's nonce, a transaction that is not that proposal.
    function assertNoCompetingProposal(SafeQueue memory queue, uint256 firstNonce, bytes32[] memory partHashes)
        internal
        pure
    {
        for (uint256 i = 0; i < queue.nonces.length; i++) {
            if (queue.nonces[i] < firstNonce || queue.nonces[i] >= firstNonce + partHashes.length) continue;
            bytes32 proposed = partHashes[queue.nonces[i] - firstNonce];
            if (queue.safeTxHashes[i] != proposed) {
                revert CompetingProposal(queue.nonces[i], queue.safeTxHashes[i], proposed);
            }
        }
    }

    /// @notice Reverts unless `queue` holds the nonces and hashes the summary was authored on.
    function assertSameQueue(string memory summary, SafeQueue memory queue) internal pure {
        uint256[] memory nonces = vm.parseJsonUintArray(summary, ".queueNonces");
        bytes32[] memory hashes = vm.parseJsonBytes32Array(summary, ".queueSafeTxHashes");
        uint256 shorter = nonces.length < queue.nonces.length ? nonces.length : queue.nonces.length;
        for (uint256 i = 0; i < shorter; i++) {
            if (nonces[i] != queue.nonces[i] || hashes[i] != queue.safeTxHashes[i]) revert QueueChanged(i);
        }
        if (nonces.length != queue.nonces.length) revert QueueChanged(shorter);
    }

    /// @notice `authored` cut to the summary's migrations, after checking that they lead it in order. Where the
    /// summary stopped at a script that refused, the line may since have moved past it, so `authored` may go further;
    /// otherwise it must hold exactly the summary's migrations. Authoring that ends where the summary's does must stop
    /// where it says and for the same reason; authoring that goes further must have authored the script the summary
    /// stopped at first.
    function summaryMigrations(string memory summary, Authored memory authored)
        internal
        pure
        returns (Authored memory)
    {
        string[] memory migrations = vm.parseJsonStringArray(summary, ".migrations");
        string memory stoppedAt = vm.parseJsonString(summary, ".stoppedAt");
        if (authored.paths.length < migrations.length) revert AuthoredMigrationsMismatch(authored.paths.length);
        if (bytes(stoppedAt).length == 0 && authored.paths.length != migrations.length) {
            revert AuthoredMigrationsMismatch(migrations.length);
        }
        for (uint256 i = 0; i < migrations.length; i++) {
            if (keccak256(bytes(migrations[i])) != keccak256(bytes(authored.paths[i]))) {
                revert AuthoredMigrationsMismatch(i);
            }
        }
        string memory stoppedNow =
            authored.paths.length == migrations.length ? authored.stoppedAt : authored.paths[migrations.length];
        if (keccak256(bytes(stoppedAt)) != keccak256(bytes(stoppedNow))) revert SummaryStopMismatch("stoppedAt");
        if (
            authored.paths.length == migrations.length
                && keccak256(vm.parseJsonBytes(summary, ".stopReason")) != keccak256(authored.stopReason)
        ) revert SummaryStopMismatch("stopReason");
        uint256 count = migrations.length;
        string[] memory paths = authored.paths;
        bytes32[] memory ids = authored.ids;
        SafeTx[][] memory bundles = authored.bundles;
        assembly ("memory-safe") {
            mstore(paths, count)
            mstore(ids, count)
            mstore(bundles, count)
        }
        return authored;
    }

    /// @notice The summary's Safe, after checking that the summary is for this chain and its token-owner Safe. The
    /// Safe's policy is checked by the caller once the queue has executed.
    function summarySafe(string memory summary) internal view returns (Safe) {
        uint256 chainId = vm.parseJsonUint(summary, ".chainId");
        if (chainId != block.chainid) revert SummaryChainMismatch(block.chainid, chainId);
        address pinned = LibSafeInvariants.safeForChainId(block.chainid);
        address safe = vm.parseJsonAddress(summary, ".safe");
        if (safe != pinned) revert SummarySafeMismatch(pinned, safe);
        return Safe(payable(safe));
    }

    /// @notice The summary's proposal `k`, after checking that its operation is a CALL or a DELEGATECALL.
    function summaryOuter(string memory summary, uint256 k) internal pure returns (SafeTx memory) {
        uint256 operation = vm.parseJsonUintArray(summary, ".partOperation")[k];
        if (operation > uint256(Enum.Operation.DelegateCall)) revert ProposalMismatch(k, "operation");
        return SafeTx({
            to: vm.parseJsonAddressArray(summary, ".partTo")[k],
            value: vm.parseJsonUintArray(summary, ".partValue")[k],
            data: vm.parseJsonBytesArray(summary, ".partData")[k],
            operation: Enum.Operation(operation)
        });
    }

    function partPath(string memory dir, uint256 k) internal pure returns (string memory) {
        return string.concat(dir, "/part-", vm.toString(k), ".json");
    }

    /// @notice Writes each transaction's Safe Transaction Builder JSON, named by `partName`.
    function writeParts(string memory dir, Safe chainSafe, Authored memory authored, Part[] memory parts) internal {
        for (uint256 k = 0; k < parts.length; k++) {
            vm.writeFile(
                partPath(dir, k),
                LibSafeTxBuilderJson.toJson(
                    vm, address(chainSafe), block.chainid, partName(authored, parts, k), parts[k].inner
                )
            );
        }
    }

    /// @notice The name of transaction `k`, which the Transaction Builder shows as the batch's title and the proposal
    /// carries as its note when it fits the Safe service's 200 characters (`script/propose-pending-bundles.sh`
    /// shortens it otherwise): `ST0x pending migrations <k + 1> of <n>: ` then its migrations in order, each as the
    /// positions of its calls among the transaction's calls, from 1 as the Safe app numbers them, and its script
    /// without `script/` and `.s.sol`, as in `1-3 20261111-qsep-set-fleet-authoriser; 4 20261123-...`.
    function partName(Authored memory authored, Part[] memory parts, uint256 k)
        internal
        pure
        returns (string memory name)
    {
        name = string.concat("ST0x pending migrations ", vm.toString(k + 1), " of ", vm.toString(parts.length), ": ");
        uint256 first = 1;
        for (uint256 i = parts[k].from; i < parts[k].to; i++) {
            uint256 last = first + authored.bundles[i].length - 1;
            name = string.concat(
                name,
                i == parts[k].from ? "" : "; ",
                vm.toString(first),
                last == first ? "" : string.concat("-", vm.toString(last)),
                " ",
                vm.replace(vm.replace(authored.paths[i], "script/", ""), ".s.sol", "")
            );
            first = last + 1;
        }
    }

    /// @notice Writes `summary.json`: the chain, the Safe, its nonce, line head and queue at authoring, each
    /// transaction's nonce, hash, fields and gas estimate, the migrations with the transaction each is in and the
    /// calls each adds to it, and where authoring stopped.
    function writeSummary(
        string memory dir,
        Safe chainSafe,
        uint256 liveNonce,
        bytes32 liveHead,
        SafeQueue memory queue,
        Authored memory authored,
        Part[] memory parts
    ) internal {
        string memory key = "summary";
        vm.serializeUint(key, "chainId", block.chainid);
        vm.serializeAddress(key, "safe", address(chainSafe));
        vm.serializeUint(key, "liveNonce", liveNonce);
        vm.serializeBytes32(key, "liveHead", liveHead);
        vm.serializeUint(key, "queueNonces", queue.nonces);
        vm.serializeBytes32(key, "queueSafeTxHashes", queue.safeTxHashes);
        vm.serializeUint(key, "firstNonce", liveNonce + queue.nonces.length);
        vm.serializeUint(key, "txGasBudget", txGasBudget());
        serializeParts(key, parts);
        uint256[] memory migrationParts = new uint256[](authored.paths.length);
        uint256[] memory migrationCalls = new uint256[](authored.paths.length);
        for (uint256 k = 0; k < parts.length; k++) {
            for (uint256 i = parts[k].from; i < parts[k].to; i++) {
                migrationParts[i] = k;
                migrationCalls[i] = authored.bundles[i].length;
            }
        }
        vm.serializeString(key, "migrations", authored.paths);
        vm.serializeUint(key, "migrationParts", migrationParts);
        vm.serializeUint(key, "migrationCalls", migrationCalls);
        vm.serializeBytes(key, "stopReason", authored.stopReason);
        vm.writeJson(vm.serializeString(key, "stoppedAt", authored.stoppedAt), string.concat(dir, "/summary.json"));
    }

    function serializeParts(string memory key, Part[] memory parts) internal {
        uint256[] memory nonces = new uint256[](parts.length);
        bytes32[] memory hashes = new bytes32[](parts.length);
        address[] memory to = new address[](parts.length);
        uint256[] memory value = new uint256[](parts.length);
        bytes[] memory data = new bytes[](parts.length);
        uint256[] memory operation = new uint256[](parts.length);
        uint256[] memory gas = new uint256[](parts.length);
        for (uint256 k = 0; k < parts.length; k++) {
            nonces[k] = parts[k].nonce;
            hashes[k] = parts[k].safeTxHash;
            to[k] = parts[k].outer.to;
            value[k] = parts[k].outer.value;
            data[k] = parts[k].outer.data;
            operation[k] = uint256(parts[k].outer.operation);
            gas[k] = parts[k].gas;
        }
        vm.serializeUint(key, "partNonces", nonces);
        vm.serializeBytes32(key, "partSafeTxHashes", hashes);
        vm.serializeAddress(key, "partTo", to);
        vm.serializeUint(key, "partValue", value);
        vm.serializeBytes(key, "partData", data);
        vm.serializeUint(key, "partOperation", operation);
        vm.serializeUint(key, "partGas", gas);
    }

    /// @notice Logs the chain's transactions, each with the only `SIGN THIS` line of the run: its nonce and the
    /// `safeTxHash` a signer's device shows.
    function logParts(Safe chainSafe, Authored memory authored, Part[] memory parts) internal view {
        console2.log("==== TRANSACTIONS TO SIGN ====");
        console2.log("Safe:", address(chainSafe));
        console2.log("Chain:", block.chainid);
        console2.log("Gas budget per transaction:", txGasBudget());
        if (parts.length == 0) {
            console2.log(
                bytes(authored.stoppedAt).length > 0
                    ? "Nothing to propose: authoring stopped at the first pending script."
                    : "Nothing pending."
            );
        }
        for (uint256 k = 0; k < parts.length; k++) {
            console2.log(
                string.concat(
                    "SIGN THIS: nonce ", vm.toString(parts[k].nonce), ", SafeTxHash ", vm.toString(parts[k].safeTxHash)
                )
            );
            console2.log("  Gas estimate:", parts[k].gas);
            for (uint256 i = parts[k].from; i < parts[k].to; i++) {
                console2.log("  Migration:", authored.paths[i]);
            }
        }
        if (bytes(authored.stoppedAt).length > 0) console2.log("Stopped at:", authored.stoppedAt);
    }
}
