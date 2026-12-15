// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {MultiSendCallOnly} from "safe-global-safe-smart-account-1.4.1-3/contracts/libraries/MultiSendCallOnly.sol";
import {MIGRATION_HEAD_GENESIS} from "rain-deploy-0.1.61/src/interface/IMigrationRegistryV5.sol";
import {LibSafe} from "rain-deploy-0.1.61/src/lib/LibSafe.sol";
import {SafeTx} from "rain-deploy-0.1.61/src/lib/LibSafeTx.sol";

import {ScriptDeclaration} from "../interface/IStoxScript.sol";
import {LibSafeInvariants} from "./LibSafeInvariants.sol";

/// @notice The root line's head is neither genesis nor a declared migration, so the chain holds a record no script in
/// this commit declares.
/// @param head The head.
error HeadNotDeclared(bytes32 head);

/// @notice A migration still to be recorded is history-only: its `run()` refuses, so no bundle can be authored for it.
/// @param id The migration.
error PendingHistoryMigration(bytes32 id);

/// @notice The executed Safe transaction is neither a CALL nor a DELEGATECALL to `MultiSendCallOnly` v1.4.1.
/// @param to The transaction's destination.
/// @param operation The transaction's operation.
error NotABundle(address to, Enum.Operation operation);

/// @notice A `multiSend` payload entry runs past the end of the payload, or is not a CALL.
/// @param offset Where the entry starts in the payload.
error MalformedMultiSend(uint256 offset);

/// @notice The calldata is not an `execTransaction` call.
error NotExecTransaction();

/// @notice What a Safe transaction's execution on the fork touched, for its gas estimate.
/// @param accounts The distinct accounts it touched.
/// @param slots The distinct storage slots it touched.
/// @param slotsSetFromZero The slots it changed that an earlier execution in the same forge transaction changed too,
/// and that held zero before it, or that it read as zero.
/// @param slotsReset The other slots it changed that an earlier execution changed too.
struct Touched {
    uint256 accounts;
    uint256 slots;
    uint256 slotsSetFromZero;
    uint256 slotsReset;
}

/// @title LibPendingBundles
/// @notice What is still to be recorded on a chain's root line, and how the bundles that record it combine into Safe
/// transactions.
///
/// A migration is pending on a chain when it is on the line after the head the chain's registry answers once the
/// Safe's queued transactions have executed: every queued bundle ends in its record, so a migration that is recorded
/// or queued is never pending. The pending migrations are the declared ones from that head on, each the one applied
/// onto the one before.
library LibPendingBundles {
    /// @notice The per-transaction gas cap of EIP-7825, the one the token bundles are tested under.
    uint256 internal constant TX_GAS_CAP = 16_777_216;

    /// @notice The gas limit of HyperEVM's small blocks, where an owner's transaction lands unless the owner has opted
    /// into big blocks: https://hyperliquid.gitbook.io/hyperliquid-docs/for-developers/hyperevm/dual-block-architecture
    uint256 internal constant HYPEREVM_SMALL_BLOCK_GAS_LIMIT = 3_000_000;

    /// @notice The share of the per-transaction limit a Safe transaction's estimate may reach, in percent. The rest
    /// covers what the estimate leaves out: the gas limit a transaction needs is above the gas it uses, as the Safe
    /// keeps 2,500 back and each nested call 1/64 of the gas left (EIP-150), and the chain's gas schedule may differ
    /// from the fork's.
    uint256 internal constant TX_GAS_BUDGET_PERCENT = 90;

    /// @notice What the estimate adds for each account the transaction touches: the cold account access cost
    /// (EIP-2929) less the warm one, as the fork, recording the state diff, may charge it warm.
    uint256 internal constant COLD_ACCOUNT_SURCHARGE = 2_500;

    /// @notice What the estimate adds for each storage slot the transaction touches: the cold slot access cost
    /// (EIP-2929). The fork, recording the state diff, may charge a slot's first access warm or cold, depending on the
    /// forge version; this covers the warm case and errs high in the cold one.
    uint256 internal constant COLD_SLOT_SURCHARGE = 2_100;

    /// @notice What the estimate adds for a slot the transaction changes from zero after an earlier write in the same
    /// forge transaction left it dirty: the first write's cost on chain (EIP-2200, 20,000) less the 100 the fork
    /// charges a dirty slot. A slot first written in the transaction is clean on the fork, which charges it in full.
    uint256 internal constant SLOT_SET_SURCHARGE = 19_900;

    /// @notice What the estimate adds for a slot the transaction changes from non-zero after an earlier write in the
    /// same forge transaction left it dirty: the first write's cost on chain (2,900) less the 100 the fork charges.
    uint256 internal constant SLOT_RESET_SURCHARGE = 2_800;

    /// @notice What the estimate adds per signature for the executing owner's ECDSA signatures, which the fork replaces
    /// with approved hashes.
    uint256 internal constant SIGNATURE_SURCHARGE = 6_000;

    /// @notice The most bytes of `data` one Safe transaction may carry. The Safe Queue Service takes a proposal's
    /// `data` up to 262,146 hex characters, 128 KiB (`MultisigTransactionCreate.data` in its OpenAPI schema, version
    /// 0.12.0: https://api.safe.global/queue/openapi.json); half of that leaves room for a lower limit later.
    uint256 internal constant TX_DATA_LIMIT = 65_536;

    /// @notice The gas of a transaction before its execution (EIP-2028).
    uint256 internal constant TX_BASE_GAS = 21_000;

    /// @notice The calldata cost of a non-zero byte (EIP-2028).
    uint256 internal constant CALLDATA_BYTE_GAS = 16;

    /// @notice The calldata floor of a non-zero byte (EIP-7623).
    uint256 internal constant CALLDATA_FLOOR_BYTE_GAS = 40;

    /// @notice The bytes one `multiSend` entry spends before its data: operation, to, value and data length.
    uint256 internal constant MULTI_SEND_ENTRY_HEADER = 85;

    /// @notice The selector of `Error(string)`, a `require` or `revert` with a reason string.
    bytes4 internal constant ERROR_STRING_SELECTOR = 0x08c379a0;

    /// @notice The selector of `Panic(uint256)`.
    bytes4 internal constant PANIC_SELECTOR = 0x4e487b71;

    /// @notice The selector of forge's `CheatcodeError(string)`, a cheatcode that failed.
    bytes4 internal constant CHEATCODE_ERROR_SELECTOR = 0xeeaa9e6f;

    /// @notice The indices in `declared` of the migrations recorded after `head`, in line order.
    /// @param declared Every script's declaration on the chain, valid together (`LibScriptDeclarations.validate`).
    /// @param head The root line's head once the queue has executed.
    /// @return The pending migrations' indices.
    function pendingAfter(ScriptDeclaration[] memory declared, bytes32 head) internal pure returns (uint256[] memory) {
        if (head != MIGRATION_HEAD_GENESIS && indexOf(declared, head) == type(uint256).max) {
            revert HeadNotDeclared(head);
        }
        uint256[] memory pending = new uint256[](declared.length);
        uint256 count = 0;
        bytes32 cursor = head;
        while (true) {
            uint256 next = ontoIndex(declared, cursor);
            if (next == type(uint256).max) break;
            if (declared[next].history) revert PendingHistoryMigration(declared[next].id);
            pending[count++] = next;
            cursor = declared[next].id;
        }
        assembly ("memory-safe") {
            mstore(pending, count)
        }
        return pending;
    }

    /// @notice The bundle a Safe transaction executes: its inner CALLs when it is a DELEGATECALL to
    /// `MultiSendCallOnly` v1.4.1, or the transaction itself when it is a CALL.
    /// @param executed The Safe transaction.
    /// @return The bundle, every entry a CALL.
    function unpack(SafeTx memory executed) internal pure returns (SafeTx[] memory) {
        if (executed.operation == Enum.Operation.Call) {
            SafeTx[] memory single = new SafeTx[](1);
            single[0] = executed;
            return single;
        }
        if (executed.to != LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY || executed.data.length < 4) {
            revert NotABundle(executed.to, executed.operation);
        }
        if (selector(executed.data) != MultiSendCallOnly.multiSend.selector) {
            revert NotABundle(executed.to, executed.operation);
        }
        bytes memory payload = abi.decode(tail(executed.data, 4), (bytes));
        return unpackPayload(payload);
    }

    /// @notice The CALLs of a `multiSend` payload, in order.
    /// @param payload The packed entries: `operation (1) || to (20) || value (32) || dataLength (32) || data`.
    /// @return The entries.
    function unpackPayload(bytes memory payload) internal pure returns (SafeTx[] memory) {
        uint256 count = 0;
        uint256 offset = 0;
        while (offset < payload.length) {
            offset = entryEnd(payload, offset);
            count++;
        }
        SafeTx[] memory txs = new SafeTx[](count);
        offset = 0;
        for (uint256 i = 0; i < count; i++) {
            uint256 end = entryEnd(payload, offset);
            address to;
            uint256 value;
            assembly ("memory-safe") {
                let entry := add(add(payload, 0x20), offset)
                to := shr(96, mload(add(entry, 1)))
                value := mload(add(entry, 21))
            }
            txs[i] = SafeTx({
                to: to,
                value: value,
                data: slice(payload, offset + MULTI_SEND_ENTRY_HEADER, end),
                operation: Enum.Operation.Call
            });
            offset = end;
        }
        return txs;
    }

    /// @notice The Safe transaction an `execTransaction` call executes.
    /// @param data The call's calldata.
    /// @return The transaction.
    function decodeExecTransaction(bytes memory data) internal pure returns (SafeTx memory) {
        if (data.length < 4 || selector(data) != Safe.execTransaction.selector) revert NotExecTransaction();
        (address to, uint256 value, bytes memory txData, Enum.Operation operation) =
            abi.decode(tail(data, 4), (address, uint256, bytes, Enum.Operation));
        return SafeTx({to: to, value: value, data: txData, operation: operation});
    }

    /// @notice `bundles[from..to)` as one bundle, in order.
    /// @param bundles The bundles.
    /// @param from The first bundle.
    /// @param to One past the last bundle.
    /// @return The concatenation.
    function concat(SafeTx[][] memory bundles, uint256 from, uint256 to) internal pure returns (SafeTx[] memory) {
        uint256 count = 0;
        for (uint256 i = from; i < to; i++) {
            count += bundles[i].length;
        }
        SafeTx[] memory txs = new SafeTx[](count);
        uint256 at = 0;
        for (uint256 i = from; i < to; i++) {
            for (uint256 j = 0; j < bundles[i].length; j++) {
                txs[at++] = bundles[i][j];
            }
        }
        return txs;
    }

    /// @notice An estimate, erring high, of the gas the transaction that executes a Safe transaction uses, from its
    /// execution measured on the fork; the gas limit it needs is somewhat higher (`TX_GAS_BUDGET_PERCENT`). The fork
    /// runs every Safe transaction of a run in one forge transaction, with the state diff recorded, where on chain
    /// each Safe transaction starts cold and clean. The fork may charge any account or
    /// slot warm, so every touched account and slot is charged its cold access on top. A slot an earlier execution
    /// wrote is dirty on the fork, so a slot the transaction changes after an earlier execution changed it is charged
    /// the full cost of its first write on chain on top of the 100 the fork charged; a slot it changes first is clean
    /// on the fork, which charged that write in full already. The signatures, approved hashes on the fork, are charged
    /// as ECDSA; the calldata as if no byte were zero, at the greater of its cost and its floor.
    /// @param executionGas The gas `execTransaction` used on the fork.
    /// @param calldataLength The length of the `execTransaction` calldata.
    /// @param touched What the execution touched.
    /// @param signatures The signatures the execution needs: the Safe's threshold.
    /// @return The estimate.
    function txGasEstimate(uint256 executionGas, uint256 calldataLength, Touched memory touched, uint256 signatures)
        internal
        pure
        returns (uint256)
    {
        uint256 standard = calldataLength * CALLDATA_BYTE_GAS + executionGas + touched.accounts * COLD_ACCOUNT_SURCHARGE
            + touched.slots * COLD_SLOT_SURCHARGE + touched.slotsSetFromZero * SLOT_SET_SURCHARGE + touched.slotsReset
            * SLOT_RESET_SURCHARGE + signatures * SIGNATURE_SURCHARGE;
        uint256 floor = calldataLength * CALLDATA_FLOOR_BYTE_GAS;
        return TX_BASE_GAS + (standard > floor ? standard : floor);
    }

    /// @notice The gas a Safe transaction may use on `chainId`, whose blocks hold `blockGasLimit`: the share
    /// `TX_GAS_BUDGET_PERCENT` of the least of `TX_GAS_CAP`, `blockGasLimit` and, on HyperEVM, whose blocks alternate
    /// in size, `HYPEREVM_SMALL_BLOCK_GAS_LIMIT`.
    /// @param chainId The chain id.
    /// @param blockGasLimit The chain's block gas limit.
    /// @return The budget.
    function txGasBudget(uint256 chainId, uint256 blockGasLimit) internal pure returns (uint256) {
        uint256 limit = blockGasLimit < TX_GAS_CAP ? blockGasLimit : TX_GAS_CAP;
        if (chainId == LibSafeInvariants.HYPEREVM_CHAIN_ID && limit > HYPEREVM_SMALL_BLOCK_GAS_LIMIT) {
            limit = HYPEREVM_SMALL_BLOCK_GAS_LIMIT;
        }
        return limit * TX_GAS_BUDGET_PERCENT / 100;
    }

    /// @dev The end of the `multiSend` entry at `offset`; reverts unless it is a whole CALL entry.
    function entryEnd(bytes memory payload, uint256 offset) private pure returns (uint256) {
        if (payload.length < offset + MULTI_SEND_ENTRY_HEADER) revert MalformedMultiSend(offset);
        uint8 operation;
        uint256 dataLength;
        assembly ("memory-safe") {
            let entry := add(add(payload, 0x20), offset)
            operation := byte(0, mload(entry))
            dataLength := mload(add(entry, 53))
        }
        if (operation != uint8(Enum.Operation.Call)) revert MalformedMultiSend(offset);
        if (dataLength > payload.length - offset - MULTI_SEND_ENTRY_HEADER) revert MalformedMultiSend(offset);
        return offset + MULTI_SEND_ENTRY_HEADER + dataLength;
    }

    /// @notice Whether `reason` is a custom error: at least a selector, and not `Error(string)`, `Panic(uint256)` or
    /// forge's `CheatcodeError(string)`. A migration script's pre-flight refuses with a custom error, so empty revert
    /// data, a reason string or a Panic is a failure, not a refusal.
    /// @param reason The revert data.
    /// @return Whether it is a custom error.
    function isCustomError(bytes memory reason) internal pure returns (bool) {
        if (reason.length < 4) return false;
        bytes4 errorSelector = selector(reason);
        return errorSelector != ERROR_STRING_SELECTOR && errorSelector != PANIC_SELECTOR
            && errorSelector != CHEATCODE_ERROR_SELECTOR;
    }

    /// @notice The first four bytes of `data`, which holds at least four.
    /// @param data The calldata.
    /// @return result The selector.
    function selector(bytes memory data) internal pure returns (bytes4 result) {
        assembly ("memory-safe") {
            result := mload(add(data, 0x20))
        }
    }

    /// @dev `data[from..]`.
    function tail(bytes memory data, uint256 from) private pure returns (bytes memory) {
        return slice(data, from, data.length);
    }

    /// @dev `data[from..to)`.
    function slice(bytes memory data, uint256 from, uint256 to) private pure returns (bytes memory) {
        bytes memory out = new bytes(to - from);
        for (uint256 i = 0; i < out.length; i++) {
            out[i] = data[from + i];
        }
        return out;
    }

    /// @dev The declared migration whose id is `id`, or `type(uint256).max`.
    function indexOf(ScriptDeclaration[] memory declared, bytes32 id) private pure returns (uint256) {
        for (uint256 i = 0; i < declared.length; i++) {
            if (declared[i].id == id) return i;
        }
        return type(uint256).max;
    }

    /// @dev The declared migration applied onto `onto`, or `type(uint256).max`.
    function ontoIndex(ScriptDeclaration[] memory declared, bytes32 onto) private pure returns (uint256) {
        for (uint256 i = 0; i < declared.length; i++) {
            if (declared[i].onto == onto) return i;
        }
        return type(uint256).max;
    }
}
