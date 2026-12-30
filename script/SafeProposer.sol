// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.62/src/lib/LibSafeTxBuilderJson.sol";

import {LibPendingBundles, Touched} from "../src/lib/LibPendingBundles.sol";
import {LibProposerSignature} from "../src/lib/LibProposerSignature.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibSafeQueue, SafeQueue} from "../src/lib/LibSafeQueue.sol";
import {LibStoxMigrations} from "../src/lib/LibStoxMigrations.sol";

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

/// @notice A proposal's gas estimate is over the budget.
/// @param part The proposal's index.
/// @param estimate The summary's estimate.
/// @param budget The budget.
error ProposalOverGasBudget(uint256 part, uint256 estimate, uint256 budget);

/// @notice A proposal carries more data than one Safe transaction may.
/// @param part The proposal's index.
/// @param length The proposal's data length, in bytes.
/// @param limit The limit.
error ProposalOverDataLimit(uint256 part, uint256 length, uint256 limit);

/// @title SafeProposer
/// @notice The forge half of `script/propose-pending-bundles.sh`: checks the Safe transactions it is given, whoever
/// authored them, and converts what the proposer's KMS key returns. The input, a directory with a `summary.json` and
/// one Safe Transaction Builder JSON per transaction, is specified in that script's header.
contract SafeProposer is Script {
    /// @notice Reverts unless the summary in `dir` still holds on the live chain: the chain and its Safe, the Safe's
    /// nonce and the root line's head as they were at authoring, the queue at `SAFE_QUEUE` the one the summary was
    /// authored on, and each proposal at the next nonce after the queue, hashed by the Safe as the summary says,
    /// carrying its Transaction Builder JSON's transactions and within the chain's gas and data limits. Run right
    /// before proposing, after the author's `verify(string)`, which re-executes the proposals and checks the Safe's
    /// policy.
    /// @param dir The input's directory.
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
            checkLimits(summary, k);
        }
        console2.log("Proposals still hold on the live chain:", partNonces.length);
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

    /// @return The gas a Safe transaction may use on the selected chain.
    function txGasBudget() internal view virtual returns (uint256) {
        return LibPendingBundles.txGasBudget(block.chainid, block.gaslimit);
    }

    /// @return The most bytes of `data` a Safe transaction may carry.
    function txDataLimit() internal view virtual returns (uint256) {
        return LibPendingBundles.TX_DATA_LIMIT;
    }

    /// @return The Safe's queue file.
    function queueFile() internal view virtual returns (string memory) {
        return vm.envString("SAFE_QUEUE");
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

    /// @notice Reverts unless the summary's proposal `k` carries at most `txDataLimit()` bytes of data and its gas
    /// estimate is at most `txGasBudget()`. The estimate is the author's, whose `verify(string)` must refuse one below
    /// what it measures itself while the Safe's nonce is `liveNonce`; one below what the proposal's `partData` alone
    /// costs is refused here.
    function checkLimits(string memory summary, uint256 k) internal view {
        uint256 length = vm.parseJsonBytesArray(summary, ".partData")[k].length;
        if (length > txDataLimit()) revert ProposalOverDataLimit(k, length, txDataLimit());
        uint256 gas = vm.parseJsonUintArray(summary, ".partGas")[k];
        if (gas < LibPendingBundles.txGasEstimate(0, length, Touched(0, 0, 0, 0), 0)) {
            revert ProposalMismatch(k, "gas");
        }
        if (gas > txGasBudget()) revert ProposalOverGasBudget(k, gas, txGasBudget());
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
}
