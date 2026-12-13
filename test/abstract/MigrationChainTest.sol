// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {LibSafeFork} from "rain-deploy-0.1.58/src/lib/LibSafeFork.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.58/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.58/src/lib/LibSafeTxBuilderJson.sol";

import {ChainLink} from "../../script/20261213-author-migration-chain.s.sol";
import {IChainedScript, LibMigrationChainScripts} from "../../script/MigrationChainScripts.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {AuthorMigrationChainHarness} from "../script/AuthorMigrationChainHarness.sol";

/// @title MigrationChainTest
/// @notice Proofs shared by the migration chain's fork tests: each chained artifact is what its script's own `run()`
/// writes, alone, once the artifacts before it have executed.
abstract contract MigrationChainTest is Test {
    function chainSafe() internal view returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
    }

    /// @notice The script `name`, deployed alone and writing its artifact to `path`.
    function single(string memory name, string memory path) internal returns (IChainedScript script) {
        (string[] memory names, string[] memory contractIds) = LibMigrationChainScripts.scripts();
        for (uint256 i = 0; i < names.length; i++) {
            if (keccak256(bytes(names[i])) != keccak256(bytes(name))) continue;
            script = IChainedScript(vm.deployCode(contractIds[i]));
            script.setChainArtifactPath(path);
            return script;
        }
        revert("no such script");
    }

    /// @notice The bundle in the artifact at `path`.
    function bundle(string memory path) internal view returns (SafeTx[] memory txs) {
        (,, txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(path));
    }

    /// @notice From the state the chain started from, for each link in order: the script's own `run()`, alone,
    /// gives the link's nonce and hash and writes the same artifact; then the link's artifact executes through the
    /// Safe as its signers would, so the next script runs on top of it.
    function assertEachIsTheSingleRun(AuthorMigrationChainHarness chain, ChainLink[] memory links) internal {
        string memory dir = chain.callOutDir();
        for (uint256 i = 0; i < links.length; i++) {
            string memory chained = string.concat(dir, "/", links[i].artifact);
            string memory alone = string.concat(dir, "/single-", links[i].artifact);
            assertEq(chainSafe().nonce(), links[i].nonce, "Safe at the link's nonce");
            IChainedScript script = single(links[i].script, alone);
            uint256 snapshot = vm.snapshotState();
            bytes32 hash = script.run();
            assertTrue(vm.revertToStateAndDelete(snapshot), "rewound");
            assertEq(hash, links[i].safeTxHash, "the single run's hash");
            assertEq(vm.readFile(alone), vm.readFile(chained), "the single run's artifact");
            assertEq(script.verify(chained), links[i].safeTxHash, "the script's own verify");
            LibSafeFork.executeBundle(vm, chainSafe(), bundle(chained));
        }
    }

    /// @notice Each link's nonce is the start nonce plus its place.
    function assertConsecutiveNonces(ChainLink[] memory links, uint256 startNonce) internal pure {
        for (uint256 i = 0; i < links.length; i++) {
            assertEq(links[i].nonce, startNonce + i, "consecutive nonces");
        }
    }

    /// @notice Writes a summary of `links` for `verify` beside the chain's artifacts, at `name`.
    function writeSummary(AuthorMigrationChainHarness chain, ChainLink[] memory links, string memory name)
        internal
        returns (string memory path)
    {
        string[] memory scripts = new string[](links.length);
        uint256[] memory nonces = new uint256[](links.length);
        bytes32[] memory hashes = new bytes32[](links.length);
        string[] memory artifacts = new string[](links.length);
        for (uint256 i = 0; i < links.length; i++) {
            scripts[i] = links[i].script;
            nonces[i] = links[i].nonce;
            hashes[i] = links[i].safeTxHash;
            artifacts[i] = links[i].artifact;
        }
        string memory key = name;
        vm.serializeUint(key, "chainId", block.chainid);
        vm.serializeAddress(key, "safe", address(chainSafe()));
        vm.serializeString(key, "scripts", scripts);
        vm.serializeUint(key, "nonces", nonces);
        vm.serializeBytes32(key, "safeTxHashes", hashes);
        string memory json = vm.serializeString(key, "artifacts", artifacts);
        vm.createDir(chain.callOutDir(), true);
        path = string.concat(chain.callOutDir(), "/", name, ".json");
        vm.writeJson(json, path);
    }

    /// @notice Writes a Safe queue file holding `txns` at `nonces`, with `hashes` as their `safeTxHash`, beside the
    /// chain's artifacts, at `name`.
    function writeQueue(
        AuthorMigrationChainHarness chain,
        string memory name,
        SafeTx[] memory txns,
        uint256[] memory nonces,
        bytes32[] memory hashes
    ) internal returns (string memory path) {
        address[] memory to = new address[](txns.length);
        uint256[] memory value = new uint256[](txns.length);
        bytes[] memory data = new bytes[](txns.length);
        uint256[] memory operation = new uint256[](txns.length);
        for (uint256 i = 0; i < txns.length; i++) {
            (to[i], value[i], data[i], operation[i]) =
            (txns[i].to, txns[i].value, txns[i].data, uint256(txns[i].operation));
        }
        string memory key = name;
        vm.serializeAddress(key, "to", to);
        vm.serializeUint(key, "value", value);
        vm.serializeBytes(key, "data", data);
        vm.serializeUint(key, "operation", operation);
        vm.serializeUint(key, "nonce", nonces);
        string memory json = vm.serializeBytes32(key, "safeTxHash", hashes);
        vm.createDir(chain.callOutDir(), true);
        path = string.concat(chain.callOutDir(), "/", name, ".json");
        vm.writeJson(json, path);
    }

    /// @notice The links' own artifacts as queue entries, as the signers propose them.
    function linkQueue(AuthorMigrationChainHarness chain, ChainLink[] memory links)
        internal
        view
        returns (SafeTx[] memory txns, uint256[] memory nonces, bytes32[] memory hashes)
    {
        txns = new SafeTx[](links.length);
        nonces = new uint256[](links.length);
        hashes = new bytes32[](links.length);
        for (uint256 i = 0; i < links.length; i++) {
            txns[i] = LibSafeTx.bundleTx(bundle(string.concat(chain.callOutDir(), "/", links[i].artifact)));
            nonces[i] = links[i].nonce;
            hashes[i] = links[i].safeTxHash;
        }
    }

    /// @notice A queue file of the links' own artifacts, as the signers propose them, at `name`.
    function queueOfLinks(AuthorMigrationChainHarness chain, ChainLink[] memory links, string memory name)
        internal
        returns (string memory)
    {
        (SafeTx[] memory txns, uint256[] memory nonces, bytes32[] memory hashes) = linkQueue(chain, links);
        return writeQueue(chain, name, txns, nonces, hashes);
    }
}
