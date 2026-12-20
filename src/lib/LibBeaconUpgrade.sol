// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {IBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/IBeacon.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";

import {LibBeaconInvariants} from "./LibBeaconInvariants.sol";
import {LibSafeInvariants} from "./LibSafeInvariants.sol";
import {LibTimelockInvariants} from "./LibTimelockInvariants.sol";
import {LibTokenInvariants, TokenInstance} from "./LibTokenInvariants.sol";
import {LibStoxMigrations} from "./LibStoxMigrations.sol";
import {ScriptDeclaration} from "../interface/IStoxScript.sol";

/// @notice The implementations a repoint names are not a frozen, audited
/// release yet, so nothing may deploy them or schedule a beacon onto them.
error BeaconUpgradeReleaseNotFrozen();

/// @notice An account a repoint needs does not carry its pinned code.
/// @param implementation The account.
/// @param expected The pinned codehash.
/// @param actual The codehash on chain.
error ImplementationNotDeployed(address implementation, bytes32 expected, bytes32 actual);

/// @notice A beacon the repoint moves already points at its target.
/// @param beacon The beacon.
error BeaconAlreadyUpgraded(address beacon);

/// @notice The repoint's operation is already registered on the timelock.
/// @param id The operation id.
error OperationAlreadyScheduled(bytes32 id);

/// @notice After execution a beacon does not point at its target.
/// @param beacon The beacon.
/// @param expected The target implementation.
/// @param actual The beacon's implementation.
error BeaconNotUpgraded(address beacon, address expected, address actual);

/// @notice After execution a vault's or wrapper's name or symbol does not
/// match the expected value.
/// @param token The vault or wrapper.
/// @param expected The expected value.
/// @param actual The value after execution.
error BeaconUpgradeMetadataMismatch(address token, string expected, string actual);

/// @notice The expected metadata does not have one value per value
/// `metadata(tokens)` returns.
/// @param expected The number of expected values.
/// @param actual The number of values `metadata(tokens)` returns.
error BeaconUpgradeMetadataLengthMismatch(uint256 expected, uint256 actual);

/// @notice One beacon's move.
/// @param beacon The beacon.
/// @param beaconCodehash The beacon's own runtime codehash.
/// @param from The implementation it serves before the repoint.
/// @param to The implementation it serves after.
/// @param toCodehash `to`'s runtime codehash.
struct BeaconMove {
    address beacon;
    bytes32 beaconCodehash;
    address from;
    address to;
    bytes32 toCodehash;
}

/// @notice A call the batch makes after the moves.
/// @param target The callee.
/// @param payload The calldata.
struct TimelockCall {
    address target;
    bytes payload;
}

/// @notice An account the batch needs on chain with pinned code.
/// @param account The account.
/// @param codehash Its runtime codehash.
struct CodePin {
    address account;
    bytes32 codehash;
}

/// @notice A timelock batch that repoints beacons on one chain: every move's
/// `upgradeTo`, then every probe, then the root-line record.
/// @param salt The batch's timelock salt.
/// @param moves The beacon moves, in batch order.
/// @param probes The calls after the moves; one reverting rolls the batch back.
/// @param requiredCode Accounts beyond the targets that must carry pinned code.
/// @param record The batch's root-line record, written by the timelock.
struct BeaconRepoint {
    bytes32 salt;
    BeaconMove[] moves;
    TimelockCall[] probes;
    CodePin[] requiredCode;
    ScriptDeclaration record;
}

/// @title LibBeaconUpgrade
/// @notice Builds, preflights and proves a `BeaconRepoint` on the chain's
/// governance timelock, so the scripts that schedule and execute it and the
/// tests cannot drift onto a different operation id.
library LibBeaconUpgrade {
    /// @notice The repoint's timelock calls.
    /// @param repoint The repoint.
    /// @return The call targets.
    /// @return The call values, all zero.
    /// @return The calldata.
    function batch(BeaconRepoint memory repoint)
        internal
        view
        returns (address[] memory, uint256[] memory, bytes[] memory)
    {
        uint256 length = repoint.moves.length + repoint.probes.length + 1;
        address[] memory targets = new address[](length);
        uint256[] memory values = new uint256[](length);
        bytes[] memory payloads = new bytes[](length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < repoint.moves.length; i++) {
            targets[cursor] = repoint.moves[i].beacon;
            payloads[cursor] = abi.encodeCall(UpgradeableBeacon.upgradeTo, (repoint.moves[i].to));
            cursor++;
        }
        for (uint256 i = 0; i < repoint.probes.length; i++) {
            targets[cursor] = repoint.probes[i].target;
            payloads[cursor] = repoint.probes[i].payload;
            cursor++;
        }
        (targets[cursor], payloads[cursor]) = LibStoxMigrations.recordCall(repoint.record);
        return (targets, values, payloads);
    }

    /// @notice The repoint's operation id on `timelock`.
    /// @param repoint The repoint.
    /// @param timelock The chain's timelock.
    /// @return The operation id.
    function operationId(BeaconRepoint memory repoint, address timelock) internal view returns (bytes32) {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = batch(repoint);
        return
            TimelockController(payable(timelock))
                .hashOperationBatch(targets, values, payloads, bytes32(0), repoint.salt);
    }

    /// @notice `scheduleBatch` calldata for the repoint at the pinned delay.
    /// @param repoint The repoint.
    /// @return The calldata.
    function scheduleCalldata(BeaconRepoint memory repoint) internal view returns (bytes memory) {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = batch(repoint);
        return abi.encodeCall(
            TimelockController.scheduleBatch,
            (targets, values, payloads, bytes32(0), repoint.salt, LibTimelockInvariants.TIMELOCK_MIN_DELAY)
        );
    }

    /// @notice Reverts unless every required account and target carries its
    /// pinned code, no beacon is on its target yet, every beacon is owned by
    /// `timelock` and serves its `from`, and the operation is not registered.
    /// @param repoint The repoint.
    /// @param timelock The chain's timelock.
    function assertPreflight(BeaconRepoint memory repoint, address timelock) internal view {
        for (uint256 i = 0; i < repoint.requiredCode.length; i++) {
            assertCode(repoint.requiredCode[i].account, repoint.requiredCode[i].codehash);
        }
        for (uint256 i = 0; i < repoint.moves.length; i++) {
            assertCode(repoint.moves[i].to, repoint.moves[i].toCodehash);
        }
        for (uint256 i = 0; i < repoint.moves.length; i++) {
            BeaconMove memory move = repoint.moves[i];
            if (IBeacon(move.beacon).implementation() == move.to) revert BeaconAlreadyUpgraded(move.beacon);
            // Never schedule over an upgrade this repoint does not know about.
            LibBeaconInvariants.assertBeaconInvariants(move.beacon, timelock, move.from, move.beaconCodehash);
        }
        bytes32 id = operationId(repoint, timelock);
        if (TimelockController(payable(timelock)).isOperation(id)) revert OperationAlreadyScheduled(id);
    }

    /// @notice Reverts unless every beacon serves its `to` and
    /// `metadata(tokens)` matches `expected`.
    /// @param repoint The repoint.
    /// @param tokens The tokens whose metadata is checked.
    /// @param expected `metadata(tokens)` expected after execution.
    function assertExecuted(BeaconRepoint memory repoint, TokenInstance[] memory tokens, string[] memory expected)
        internal
        view
    {
        for (uint256 i = 0; i < repoint.moves.length; i++) {
            address implementation = IBeacon(repoint.moves[i].beacon).implementation();
            if (implementation != repoint.moves[i].to) {
                revert BeaconNotUpgraded(repoint.moves[i].beacon, repoint.moves[i].to, implementation);
            }
        }
        string[] memory actual = metadata(tokens);
        if (expected.length != actual.length) {
            revert BeaconUpgradeMetadataLengthMismatch(expected.length, actual.length);
        }
        for (uint256 i = 0; i < actual.length; i++) {
            if (keccak256(bytes(expected[i])) != keccak256(bytes(actual[i]))) {
                revert BeaconUpgradeMetadataMismatch(metadataToken(tokens, i), expected[i], actual[i]);
            }
        }
    }

    /// @notice Reverts unless `account` carries `codehash`.
    /// @param account The account.
    /// @param codehash The pinned codehash.
    function assertCode(address account, bytes32 codehash) internal view {
        if (account.codehash != codehash) revert ImplementationNotDeployed(account, codehash, account.codehash);
    }

    /// @notice Every vault and wrapper behind the chain's in-use beacons:
    /// the chain's token table, then tQSEP on Base, or the pending tokens on 0G.
    /// @param chainId The chain id.
    /// @return The tokens.
    function beaconTokens(uint256 chainId) internal pure returns (TokenInstance[] memory) {
        TokenInstance[] memory table = LibTokenInvariants.productionTokensForChainId(chainId);
        TokenInstance[] memory extra;
        if (chainId == LibSafeInvariants.BASE_CHAIN_ID) {
            extra = new TokenInstance[](1);
            extra[0] = LibTokenInvariants.qsepToken();
        } else if (chainId == LibSafeInvariants.ZEROG_CHAIN_ID) {
            extra = LibTokenInvariants.productionTokensZerogPending();
        } else {
            return table;
        }
        TokenInstance[] memory chainTokens = new TokenInstance[](table.length + extra.length);
        for (uint256 tokenIndex = 0; tokenIndex < table.length; tokenIndex++) {
            chainTokens[tokenIndex] = table[tokenIndex];
        }
        for (uint256 extraIndex = 0; extraIndex < extra.length; extraIndex++) {
            chainTokens[table.length + extraIndex] = extra[extraIndex];
        }
        return chainTokens;
    }

    /// @notice Every vault's and wrapper's name and symbol, in a fixed order:
    /// vault name, vault symbol, wrapper name, wrapper symbol, per token.
    /// @param chainTokens The tokens.
    /// @return The values read.
    function metadata(TokenInstance[] memory chainTokens) internal view returns (string[] memory) {
        string[] memory values = new string[](chainTokens.length * 4);
        for (uint256 tokenIndex = 0; tokenIndex < chainTokens.length; tokenIndex++) {
            values[tokenIndex * 4] = IERC20Metadata(chainTokens[tokenIndex].receiptVault).name();
            values[tokenIndex * 4 + 1] = IERC20Metadata(chainTokens[tokenIndex].receiptVault).symbol();
            values[tokenIndex * 4 + 2] = IERC20Metadata(chainTokens[tokenIndex].wrappedTokenVault).name();
            values[tokenIndex * 4 + 3] = IERC20Metadata(chainTokens[tokenIndex].wrappedTokenVault).symbol();
        }
        return values;
    }

    /// @notice The vault or wrapper `metadata` read at `index`.
    /// @param chainTokens The tokens.
    /// @param index The index into `metadata`.
    /// @return The vault or wrapper.
    function metadataToken(TokenInstance[] memory chainTokens, uint256 index) internal pure returns (address) {
        TokenInstance memory token = chainTokens[index / 4];
        return index % 4 < 2 ? token.receiptVault : token.wrappedTokenVault;
    }

    /// @notice The chain's in-use receipt-vault beacon.
    /// @param chainId The chain id.
    /// @return The beacon.
    function receiptVaultBeacon(uint256 chainId) internal view returns (address) {
        return LibBeaconInvariants.prodBeaconsForChainId(chainId)[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX];
    }

    /// @notice The chain's in-use wrapped-token-vault beacon.
    /// @param chainId The chain id.
    /// @return The beacon.
    function wrappedTokenVaultBeacon(uint256 chainId) internal view returns (address) {
        return LibBeaconInvariants.prodBeaconsForChainId(chainId)[LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX];
    }
}
