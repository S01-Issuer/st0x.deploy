// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {LibSafeFork} from "rain-deploy-0.1.58/src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.58/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.58/src/lib/LibSafeTxBuilderJson.sol";

import {IStoxScriptTool, ScriptDeclaration} from "../src/interface/IStoxScript.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibScriptPath} from "../src/lib/LibScriptPath.sol";
import {LibStoxSafeQueue, QueuedSafeTx} from "../src/lib/LibStoxSafeQueue.sol";
import {LibStoxMigrations} from "../src/lib/LibStoxMigrations.sol";
import {IChainedScript, LibMigrationChainScripts} from "./MigrationChainScripts.sol";

/// @notice The chain authored nothing: the first migration after the head could not be pre-simulated, or no
/// migration follows the head.
/// @param head The root line's head.
/// @param script The migration that refused, or empty when none follows the head.
/// @param reason Its revert data.
error MigrationChainAuthoredNothing(bytes32 head, string script, bytes reason);

/// @notice The target is already behind the head, or the chain ended without reaching it. An unknown target reverts
/// `MigrationChainUnknownScript` instead.
/// @param target The target script.
error MigrationChainTargetNotAhead(string target);

/// @notice Two chainable scripts are applied onto the same head.
/// @param head The head.
error MigrationChainAmbiguousSuccessor(bytes32 head);

/// @notice A summary names a script the chain does not know.
/// @param script The script.
error MigrationChainUnknownScript(string script);

/// @notice A summary is empty, its arrays differ in length, its nonces are not consecutive, or it is for another
/// chain or Safe.
error MigrationChainSummaryMalformed();

/// @notice The Safe has passed an artifact's nonce, but the live chain does not record its migration: something else
/// executed at that nonce.
/// @param index The artifact's position, from 1.
/// @param nonce The artifact's nonce.
error MigrationChainNonceTaken(uint256 index, uint256 nonce);

/// @notice A transaction queued in the Safe at an artifact's nonce is not that artifact.
/// @param nonce The nonce.
/// @param queued The queued transaction's `safeTxHash`.
/// @param artifact The artifact's `safeTxHash`.
error MigrationChainQueuedProposalMismatch(uint256 nonce, bytes32 queued, bytes32 artifact);

/// @notice A migration's bundle ran but did not write its record (a migration that lands in several bundles), so the
/// next migration cannot be authored on top of it.
/// @param migration The migration.
error MigrationChainNotRecorded(bytes32 migration);

/// @notice A migration in `migrations.json` follows the head, but the chain has no script for it.
/// @param script The migration's script.
error MigrationChainNotChainable(string script);

/// @notice An artifact's Safe nonce is not the Safe's nonce when its turn comes.
/// @param index The artifact's position, from 1.
/// @param expected The Safe's nonce.
/// @param actual The artifact's nonce.
error MigrationChainNonceMismatch(uint256 index, uint256 expected, uint256 actual);

/// @notice An artifact's `safeTxHash` is not the one its script derives, or not the one the summary lists.
/// @param index The artifact's position, from 1.
/// @param expected The hash its script derives.
/// @param actual The hash the run or the summary gave.
error MigrationChainHashMismatch(uint256 index, bytes32 expected, bytes32 actual);

/// @notice After a migration's bundle was applied, the Safe's nonce did not move by one.
/// @param index The migration's position, from 1.
/// @param nonce The Safe's nonce after the bundle.
error MigrationChainNonceNotAdvanced(uint256 index, uint256 nonce);

/// @notice `verify` was given a queue path with no file there.
/// @param path The queue path.
error MigrationChainQueueMissing(string path);

/// @notice An artifact is for another chain or Safe.
/// @param index The artifact's position, from 1.
error MigrationChainArtifactForeign(uint256 index);

/// @notice One authored migration: its place in the chain and the Safe transaction signers sign for it.
struct ChainLink {
    string script;
    bytes32 id;
    uint256 nonce;
    bytes32 safeTxHash;
    uint256 transactions;
    bool recordOnly;
    string artifact;
}

/// @title AuthorMigrationChain
/// @notice Authors the Safe bundles of consecutive pending migrations in one run, so all of them can be proposed at
/// consecutive Safe nonces and signed in one sitting, instead of one signing round per migration.
///
/// On the selected fork, after the Safe queue (the `SAFE_QUEUE` file the dispatcher writes), from the
/// root line's head: finds the chainable script applied onto the head (`LibMigrationChainScripts`), runs that script's
/// own `run()` (its pre-flight, its bundle executed through the Safe, its post-state, its reversal proof, its
/// artifact), then rewinds the fork to before the run and applies only the bundle the artifact holds, so a reversal
/// proof's extra Safe transaction or clock move does not leak into the next migration. The next migration then sees
/// the simulated head and the next Safe nonce. Each hash is at the nonce the Safe will have when that bundle executes.
///
/// The chain stops at the first migration whose `run()` reverts (for example a timelock execute whose delay has not
/// passed at fork time, or a binding the registry root has not yet allowed the Safe to write), at a migration whose
/// bundle does not write its record, at a migration in `migrations.json` the chain has no script for, at the target,
/// or when no migration follows the head. Everything before the stop is written; the stop and its revert data are
/// logged and written to the summary.
///
/// Writes to `outDir()`:
/// - `<NN>-<script>-<chainId>-nonce<N>.json`: each migration's Safe Transaction Builder JSON, NN its place from 01;
/// - `migration-chain-<chainId>.json`: the summary, with each artifact's script, nonce, `safeTxHash` and whether it is
///   the record alone, and where the chain stopped.
///
/// A signer checks every artifact with `verify(<summary>)`: on a fork of the live chain it replays the artifacts in
/// order, each checked by its own script's `verify(string)` against the state the earlier ones leave, and requires
/// each transaction queued in the Safe at an artifact's nonce to be that artifact. Once the
/// artifacts before artifact k have executed on chain, artifact k also passes its own script's `verify(string)`
/// against the live chain, as every single-script artifact does.
///
/// @dev Dispatch via `Actions → run-script` with `script = 20261213-author-migration-chain`, `sig = run()`, per
/// network. `runThrough(string)` stops after the named script; run it locally. A target the chain never reaches
/// reverts only after authoring, leaving the artifacts but no summary.
contract AuthorMigrationChain is Script, IStoxScriptTool {
    /// @inheritdoc IStoxScriptTool
    function stoxScriptTool() external pure returns (bool) {
        return true;
    }

    /// @notice The Safe whose queue the dispatcher fetches into `SAFE_QUEUE`.
    /// @return The chain's token-owner Safe.
    function queueSafe() external view returns (address) {
        return address(chainSafe());
    }

    /// @notice The Safe queue file: `SAFE_QUEUE`, which the dispatcher writes for a script with `queueSafe()`.
    /// @return The path, or empty.
    function queuePath() internal view virtual returns (string memory) {
        return LibStoxSafeQueue.path(vm);
    }

    /// @notice The scripts the chain can author.
    /// @return names Each script's file name under `script/`, without `.s.sol`.
    /// @return contractIds Each script's chained contract, as `vm.deployCode` takes it.
    function chainScripts() internal view virtual returns (string[] memory names, string[] memory contractIds) {
        return LibMigrationChainScripts.scripts();
    }

    /// @notice Authors from the head's successor until the chain stops.
    /// @return The authored migrations.
    function run() external returns (ChainLink[] memory) {
        return author("");
    }

    /// @notice Authors from the head's successor through `target`, or until the chain stops before it.
    /// @param target The last script to author, its file name under `script/` without `.s.sol`.
    /// @return The authored migrations.
    function runThrough(string calldata target) external returns (ChainLink[] memory) {
        return author(target);
    }

    /// @notice Replays the summary's artifacts in order on the fork, each checked by its own script's
    /// `verify(string)` against the state the earlier ones leave and against the summary's nonce and hash.
    ///
    /// The artifacts at nonces the live Safe has passed must lead the summary, and the live chain must record each
    /// one's migration; they are skipped. A transaction queued in the Safe (`SAFE_QUEUE`) below the first pending
    /// artifact executes first; one at an artifact's nonce must be that artifact, and is checked, not executed.
    /// @param summaryPath The `migration-chain-<chainId>.json` the chain wrote; the artifacts sit beside it.
    /// @return hashes Each artifact's `safeTxHash`, in order.
    function verify(string calldata summaryPath) external returns (bytes32[] memory hashes) {
        Summary memory summary = readSummary(summaryPath);
        (string[] memory names, IChainedScript[] memory instances,) = deployScripts();
        uint256 executed = executedPrefix(summary, names, instances);
        applyQueueBeside(summary, executed);
        hashes = new bytes32[](summary.scripts.length);
        for (uint256 i = 0; i < summary.scripts.length; i++) {
            if (i < executed) {
                hashes[i] = summary.hashes[i];
                console2.log(string.concat(pad(i + 1), " ", summary.scripts[i], ": executed on chain, skipped"));
                continue;
            }
            hashes[i] = verifyArtifact(i, summary, instances[indexOf(names, summary.scripts[i])]);
        }
        console2.log(
            string.concat(
                vm.toString(summary.scripts.length - executed),
                " artifacts verified, each on top of the ones before it; ",
                vm.toString(executed),
                " already executed."
            )
        );
    }

    /// @notice A summary as `verify` reads it.
    struct Summary {
        string dir;
        string[] scripts;
        uint256[] nonces;
        bytes32[] hashes;
        string[] artifacts;
    }

    function readSummary(string memory summaryPath) internal view returns (Summary memory summary) {
        string memory json = vm.readFile(summaryPath);
        summary.dir = LibScriptPath.dirname(summaryPath);
        summary.scripts = vm.parseJsonStringArray(json, ".scripts");
        summary.nonces = vm.parseJsonUintArray(json, ".nonces");
        summary.hashes = vm.parseJsonBytes32Array(json, ".safeTxHashes");
        summary.artifacts = vm.parseJsonStringArray(json, ".artifacts");
        uint256 length = summary.scripts.length;
        if (
            length == 0 || summary.nonces.length != length || summary.hashes.length != length
                || summary.artifacts.length != length || vm.parseJsonUint(json, ".chainId") != block.chainid
                || vm.parseJsonAddress(json, ".safe") != address(chainSafe())
        ) revert MigrationChainSummaryMalformed();
        for (uint256 i = 1; i < length; i++) {
            if (summary.nonces[i] != summary.nonces[0] + i) revert MigrationChainSummaryMalformed();
        }
    }

    /// @notice How many leading artifacts the live Safe has passed. Each must have its migration recorded on the live
    /// chain, or something else took its nonce.
    function executedPrefix(Summary memory summary, string[] memory names, IChainedScript[] memory instances)
        internal
        view
        returns (uint256 count)
    {
        uint256 liveNonce = chainSafe().nonce();
        while (count < summary.nonces.length && summary.nonces[count] < liveNonce) {
            bytes32 id = instances[indexOf(names, summary.scripts[count])].declaration(block.chainid).id;
            if (LibStoxMigrations.applied(id) == 0) revert MigrationChainNonceTaken(count + 1, summary.nonces[count]);
            count++;
        }
    }

    /// @notice Executes the queued transactions below the first pending artifact, and requires each one queued at a
    /// pending artifact's nonce to be that artifact, by the hash of its own fields. Every queued transaction must run
    /// without gaps from the live nonce and hash to its `safeTxHash`; those after the last artifact are not executed or
    /// compared. A queue path with no file there refuses, so a mistyped path cannot skip the check.
    function applyQueueBeside(Summary memory summary, uint256 executed) internal {
        if (executed == summary.nonces.length) return;
        string memory path = queuePath();
        if (bytes(path).length > 0 && !vm.exists(path)) revert MigrationChainQueueMissing(path);
        QueuedSafeTx[] memory queue = LibStoxSafeQueue.read(vm, path);
        Safe safe = chainSafe();
        LibStoxSafeQueue.check(safe, queue);
        uint256 first = summary.nonces[executed];
        uint256 last = summary.nonces[summary.nonces.length - 1];
        uint256 compared = 0;
        for (uint256 i = 0; i < queue.length; i++) {
            uint256 nonce = queue[i].nonce;
            if (nonce < first) {
                LibSafeFork.execute(vm, safe, queue[i].txn);
                continue;
            }
            if (nonce > last) break;
            // `check` tied this hash to the proposal's own fields.
            bytes32 queued = queue[i].safeTxHash;
            bytes32 artifact = summary.hashes[nonce - summary.nonces[0]];
            if (queued != artifact) revert MigrationChainQueuedProposalMismatch(nonce, queued, artifact);
            compared++;
        }
        console2.log(
            string.concat(
                vm.toString(compared),
                compared == 0
                    ? " queued proposals compared: no proposal of these artifacts is in the queue."
                    : " queued proposals compared with the artifacts at their nonces."
            )
        );
    }

    /// @notice Checks the summary's artifact `i` with its script's `verify(string)` at the Safe's nonce, then applies
    /// it.
    function verifyArtifact(uint256 i, Summary memory summary, IChainedScript script) internal returns (bytes32) {
        ScriptDeclaration memory declared = script.declaration(block.chainid);
        string memory path = string.concat(summary.dir, summary.artifacts[i]);
        uint256 nonce = chainSafe().nonce();
        if (summary.nonces[i] != nonce) revert MigrationChainNonceMismatch(i + 1, nonce, summary.nonces[i]);
        bytes32 hash = script.verify(path);
        if (hash != summary.hashes[i]) revert MigrationChainHashMismatch(i + 1, hash, summary.hashes[i]);
        applyArtifact(i + 1, vm.readFile(path), declared, nonce);
        console2.log(
            string.concat(pad(i + 1), " nonce ", vm.toString(nonce), " ", summary.scripts[i], " ", vm.toString(hash))
        );
        return hash;
    }

    /// @notice Where the artifacts and the summary are written.
    /// @return The directory, without a trailing slash.
    function outDir() internal view virtual returns (string memory) {
        return "out";
    }

    /// @return The chain's token-owner Safe.
    function chainSafe() internal view returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
    }

    /// @notice Every chainable script, deployed, with its declaration on this chain.
    function deployScripts()
        internal
        returns (string[] memory names, IChainedScript[] memory instances, ScriptDeclaration[] memory declarations)
    {
        string[] memory contractIds;
        (names, contractIds) = chainScripts();
        instances = new IChainedScript[](names.length);
        declarations = new ScriptDeclaration[](names.length);
        for (uint256 i = 0; i < names.length; i++) {
            instances[i] = IChainedScript(vm.deployCode(contractIds[i]));
            declarations[i] = instances[i].declaration(block.chainid);
        }
    }

    /// @notice The index of the script applied onto `head`.
    /// @return found Whether one is.
    /// @return index Its index.
    function successor(ScriptDeclaration[] memory declarations, bytes32 head)
        internal
        pure
        returns (bool found, uint256 index)
    {
        for (uint256 i = 0; i < declarations.length; i++) {
            if (declarations[i].onto != head || declarations[i].history) continue;
            if (found) revert MigrationChainAmbiguousSuccessor(head);
            found = true;
            index = i;
        }
    }

    function indexOf(string[] memory names, string memory name) internal pure returns (uint256) {
        for (uint256 i = 0; i < names.length; i++) {
            if (keccak256(bytes(names[i])) == keccak256(bytes(name))) return i;
        }
        revert MigrationChainUnknownScript(name);
    }

    /// @notice Executes the artifact's bundle through the Safe at `nonce`, then requires the Safe's nonce to move by
    /// one and the migration to head the line.
    function applyArtifact(uint256 index, string memory json, ScriptDeclaration memory declared, uint256 nonce)
        internal
        returns (SafeTx[] memory txs)
    {
        Safe safe = chainSafe();
        uint256 chainId;
        address artifactSafe;
        (chainId, artifactSafe, txs) = LibSafeTxBuilderJson.fromJson(vm, json);
        if (chainId != block.chainid || artifactSafe != address(safe)) revert MigrationChainArtifactForeign(index);
        LibSafeFork.executeBundle(vm, safe, txs);
        if (safe.nonce() != nonce + 1) revert MigrationChainNonceNotAdvanced(index, safe.nonce());
        LibStoxMigrations.assertRecorded(declared);
    }

    /// @notice The chain's progress while authoring.
    struct Progress {
        string[] names;
        IChainedScript[] instances;
        ScriptDeclaration[] declarations;
        ChainLink[] links;
        uint256 count;
        bytes32 head;
        string stoppedAt;
        bytes stopReason;
    }

    /// @notice The authoring loop behind `run()` and `runThrough(string)`.
    function author(string memory target) internal returns (ChainLink[] memory) {
        Progress memory progress;
        (progress.names, progress.instances, progress.declarations) = deployScripts();
        bool targeted = bytes(target).length > 0;
        uint256 at = targeted ? indexOf(progress.names, target) : 0;
        // The queue first: a queued transaction can record the target.
        LibStoxSafeQueue.execute(vm, chainSafe(), LibStoxSafeQueue.read(vm, queuePath()));
        if (targeted && LibStoxMigrations.applied(progress.declarations[at].id) != 0) {
            revert MigrationChainTargetNotAhead(target);
        }
        removeStale();

        bytes32 startHead = LibStoxMigrations.head();
        uint256 startNonce = chainSafe().nonce();
        progress.links = new ChainLink[](progress.names.length);
        progress.head = startHead;
        bool reached = false;
        while (true) {
            (bool found, uint256 i) = successor(progress.declarations, progress.head);
            if (!found) {
                stopIfNotChainable(progress);
                break;
            }
            if (!authorNext(progress, i)) break;
            if (targeted && keccak256(bytes(progress.names[i])) == keccak256(bytes(target))) {
                reached = true;
                break;
            }
        }
        ChainLink[] memory links = progress.links;
        uint256 count = progress.count;
        assembly ("memory-safe") {
            mstore(links, count)
        }
        if (count == 0) revert MigrationChainAuthoredNothing(startHead, progress.stoppedAt, progress.stopReason);
        bool stopped = bytes(progress.stoppedAt).length > 0;
        if (targeted && !reached && !stopped) revert MigrationChainTargetNotAhead(target);
        writeSummary(links, startHead, startNonce, progress.stoppedAt, progress.stopReason);
        report(links, startNonce, progress.stoppedAt, progress.stopReason, targeted && !reached ? target : "");
        return links;
    }

    /// @notice Authors script `i` on top of the chain so far: its own `run()`, then the fork rewound and only its
    /// artifact's bundle applied. On a revert, records the stop and returns false.
    function authorNext(Progress memory progress, uint256 i) internal returns (bool) {
        uint256 nonce = chainSafe().nonce();
        string memory artifact = artifactName(progress.count + 1, progress.names[i], nonce);
        string memory path = string.concat(outDir(), "/", artifact);
        progress.instances[i].setChainArtifactPath(path);

        uint256 timestamp = block.timestamp;
        uint256 blockNumber = block.number;
        uint256 snapshot = vm.snapshotState();
        bytes32 hash;
        try progress.instances[i].run() returns (bytes32 runHash) {
            hash = runHash;
        } catch (bytes memory reason) {
            vm.revertToStateAndDelete(snapshot);
            (progress.stoppedAt, progress.stopReason) = (progress.names[i], reason);
            return false;
        }
        if (LibStoxMigrations.head() != progress.declarations[i].id) {
            vm.revertToStateAndDelete(snapshot);
            vm.removeFile(path);
            progress.stoppedAt = progress.names[i];
            progress.stopReason =
                abi.encodeWithSelector(MigrationChainNotRecorded.selector, progress.declarations[i].id);
            return false;
        }
        string memory json = vm.readFile(path);
        // Undo everything the run did past its bundle (a reversal proof's extra Safe transaction, a clock move), then
        // apply exactly the bundle the artifact holds.
        vm.revertToStateAndDelete(snapshot);
        vm.warp(timestamp);
        vm.roll(blockNumber);
        link(progress, i, json, nonce, hash, artifact);
        return true;
    }

    /// @notice Applies the bundle in script `i`'s artifact `json` at `nonce`, checks it hashes to the run's `hash`,
    /// and appends its link.
    function link(
        Progress memory progress,
        uint256 i,
        string memory json,
        uint256 nonce,
        bytes32 hash,
        string memory artifact
    ) internal {
        ScriptDeclaration memory declared = progress.declarations[i];
        SafeTx[] memory txs = applyArtifact(progress.count + 1, json, declared, nonce);
        bytes32 derived = LibSafeTx.bundleSafeTxHash(chainSafe(), txs, nonce);
        if (derived != hash) revert MigrationChainHashMismatch(progress.count + 1, derived, hash);
        bool recordOnly = isRecordOnly(txs, declared);
        progress.links[progress.count++] = ChainLink({
            script: progress.names[i],
            id: declared.id,
            nonce: nonce,
            safeTxHash: hash,
            transactions: txs.length,
            recordOnly: recordOnly,
            artifact: artifact
        });
        progress.head = declared.id;
    }

    /// @notice Whether `txs` is `declared`'s record alone.
    function isRecordOnly(SafeTx[] memory txs, ScriptDeclaration memory declared) internal view returns (bool) {
        return
            txs.length == 1
                && keccak256(abi.encode(txs[0])) == keccak256(abi.encode(LibStoxMigrations.recordTx(declared)));
    }

    /// @notice At the chain's natural end, records a stop if an entry of `migrations.json` follows the head on this
    /// chain and carries no history moment there: the chain has no script for it, so the line has not caught up.
    function stopIfNotChainable(Progress memory progress) internal view {
        string memory json = vm.readFile("migrations.json");
        string memory chain = vm.toString(block.chainid);
        for (uint256 i = 0;; i++) {
            string memory key = string.concat(".migrations[", vm.toString(i), "]");
            if (!vm.keyExistsJson(json, key)) return;
            string memory at = string.concat(key, ".chains.", chain);
            if (!vm.keyExistsJson(json, at)) continue;
            if (vm.parseJsonBytes32(json, string.concat(at, ".onto")) != progress.head) continue;
            if (vm.parseJsonUint(json, string.concat(at, ".executedAt")) != 0) continue;
            string memory script = vm.parseJsonString(json, string.concat(key, ".script"));
            progress.stoppedAt = script;
            progress.stopReason = abi.encodeWithSelector(MigrationChainNotChainable.selector, script);
            return;
        }
    }

    /// @notice `<NN>-<script>-<chainId>-nonce<N>.json`.
    function artifactName(uint256 index, string memory script, uint256 nonce) internal view returns (string memory) {
        return
            string.concat(
                pad(index), "-", script, "-", vm.toString(block.chainid), "-nonce", vm.toString(nonce), ".json"
            );
    }

    /// @notice Removes this chain's artifacts and summary left in `outDir()` by an earlier run, so a shorter chain
    /// leaves no stale artifact beside it.
    function removeStale() internal {
        string memory dir = outDir();
        if (!vm.exists(dir)) {
            vm.createDir(dir, true);
            return;
        }
        string memory chainTag = string.concat("-", vm.toString(block.chainid), "-nonce");
        string memory summaryName = string.concat("migration-chain-", vm.toString(block.chainid), ".json");
        Vm.DirEntry[] memory entries = vm.readDir(dir, 1);
        for (uint256 i = 0; i < entries.length; i++) {
            if (entries[i].isDir) continue;
            string memory name = LibScriptPath.basename(entries[i].path);
            if (vm.contains(name, chainTag) || keccak256(bytes(name)) == keccak256(bytes(summaryName))) {
                vm.removeFile(entries[i].path);
            }
        }
    }

    function writeSummary(
        ChainLink[] memory links,
        bytes32 startHead,
        uint256 startNonce,
        string memory stoppedAt,
        bytes memory stopReason
    ) internal {
        string[] memory scripts = new string[](links.length);
        bytes32[] memory ids = new bytes32[](links.length);
        uint256[] memory nonces = new uint256[](links.length);
        bytes32[] memory hashes = new bytes32[](links.length);
        bool[] memory recordOnly = new bool[](links.length);
        string[] memory artifacts = new string[](links.length);
        for (uint256 i = 0; i < links.length; i++) {
            scripts[i] = links[i].script;
            ids[i] = links[i].id;
            nonces[i] = links[i].nonce;
            hashes[i] = links[i].safeTxHash;
            recordOnly[i] = links[i].recordOnly;
            artifacts[i] = links[i].artifact;
        }
        string memory key = "migration-chain";
        vm.serializeUint(key, "chainId", block.chainid);
        vm.serializeAddress(key, "safe", address(chainSafe()));
        vm.serializeBytes32(key, "head", startHead);
        vm.serializeUint(key, "startNonce", startNonce);
        vm.serializeString(key, "scripts", scripts);
        vm.serializeBytes32(key, "migrations", ids);
        vm.serializeUint(key, "nonces", nonces);
        vm.serializeBytes32(key, "safeTxHashes", hashes);
        vm.serializeBool(key, "recordOnly", recordOnly);
        vm.serializeString(key, "artifacts", artifacts);
        vm.serializeString(key, "stoppedAt", stoppedAt);
        vm.serializeString(key, "stopMessage", describe(stopReason));
        string memory json = vm.serializeBytes(key, "stopReason", stopReason);
        vm.writeJson(json, string.concat(outDir(), "/migration-chain-", vm.toString(block.chainid), ".json"));
    }

    function report(
        ChainLink[] memory links,
        uint256 startNonce,
        string memory stoppedAt,
        bytes memory stopReason,
        string memory missedTarget
    ) internal view {
        console2.log("==== MIGRATION CHAIN ====");
        console2.log("Chain:", block.chainid);
        console2.log("Safe:", address(chainSafe()));
        console2.log("Live nonce (after any queue):", startNonce);
        for (uint256 i = 0; i < links.length; i++) {
            console2.log(
                string.concat(
                    pad(i + 1),
                    " nonce ",
                    vm.toString(links[i].nonce),
                    " ",
                    links[i].recordOnly ? "record-only " : "acting      ",
                    vm.toString(links[i].safeTxHash),
                    " ",
                    links[i].script
                )
            );
            console2.log(string.concat("   artifact: ", outDir(), "/", links[i].artifact));
        }
        if (bytes(stoppedAt).length > 0) {
            console2.log(string.concat("CHAIN STOPPED at ", stoppedAt, ": it cannot be pre-simulated on this fork."));
            console2.log(string.concat("Reason: ", describe(stopReason)));
        } else {
            console2.log(
                "Chain ended: no chainable migration follows the last one authored, or the target was reached."
            );
        }
        if (bytes(missedTarget).length > 0) console2.log(string.concat("TARGET NOT REACHED: ", missedTarget));
        console2.log(string.concat("Summary: ", outDir(), "/migration-chain-", vm.toString(block.chainid), ".json"));
        console2.log("Propose the artifacts in order at the nonces in their names; any prefix can be proposed alone.");
        console2.log(
            "If one fails after later ones are signed: reject its nonce, drop the later proposals, then re-author."
        );
    }

    /// @notice `reason` as text: an `Error(string)` message, or the revert data in hex (its first four bytes are the
    /// custom error's selector).
    function describe(bytes memory reason) internal pure returns (string memory) {
        if (reason.length == 0) return "";
        // casting to bytes4 is safe because only the selector, the first four bytes, is compared
        // forge-lint: disable-next-line(unsafe-typecast)
        if (reason.length >= 68 && bytes4(reason) == bytes4(keccak256("Error(string)"))) {
            bytes memory payload = new bytes(reason.length - 4);
            for (uint256 i = 0; i < payload.length; i++) {
                payload[i] = reason[i + 4];
            }
            return abi.decode(payload, (string));
        }
        return vm.toString(reason);
    }

    /// @notice `index` as at least two digits.
    function pad(uint256 index) internal pure returns (string memory) {
        return index < 10 ? string.concat("0", vm.toString(index)) : vm.toString(index);
    }
}
