// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {LibSafe} from "rain-deploy-0.1.58/src/lib/LibSafe.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.58/src/lib/LibSafeTx.sol";

import {LibSafeInvariants, UnsupportedChainForTokenOwnerSafe} from "../src/lib/LibSafeInvariants.sol";

/// @notice The file's top level is not exactly `version` and a `transactions` array.
error PlannedSafeTxsShape();

/// @notice The file's `version` is not one this test reads.
/// @param version The declared version.
error PlannedSafeTxsVersion(uint256 version);

/// @notice An entry names a Safe that is not its chain's token-owner Safe.
/// @param index The entry.
/// @param safe The declared Safe.
error PlannedSafeTxNotTokenOwnerSafe(uint256 index, address safe);

/// @notice An entry's operation is neither CALL (0) nor DELEGATECALL (1).
/// @param index The entry.
/// @param operation The declared operation.
error PlannedSafeTxOperation(uint256 index, uint256 operation);

/// @notice An entry delegate-calls a contract other than MultiSendCallOnly v1.4.1, which would run
/// foreign code in the Safe's storage.
/// @param index The entry.
/// @param to The declared target.
error PlannedSafeTxDelegateCallTarget(uint256 index, address to);

/// @notice An entry's `safeTxHash` is not the hash its Safe computes for its fields.
/// @param index The entry.
/// @param declared The declared hash.
/// @param computed The Safe's hash of the declared fields.
error PlannedSafeTxHashMismatch(uint256 index, bytes32 declared, bytes32 computed);

/// @notice Two entries take the same nonce of the same chain's Safe.
/// @param index The later entry.
/// @param chainId The chain.
/// @param nonce The nonce.
error PlannedSafeTxNonceTaken(uint256 index, uint256 chainId, uint256 nonce);

/// @title PlannedSafeTxsTest
/// @notice `planned-safe-txs.json` declares each token-owner Safe transaction
/// before it is proposed. The S01 admin-events exporter treats an execution
/// whose `safeTxHash` it finds there as planned, so every entry must be exactly
/// the transaction its Safe will hash: the Safe v1.4.1 code computes each hash
/// here, at the declared Safe address and chain id, with no fork.
contract PlannedSafeTxsTest is Test {
    string internal constant FILE = "planned-safe-txs.json";

    uint256 internal constant VERSION = 1;

    /// @notice The 0G owner addition at Safe nonce 7, as the Safe Transaction
    /// Service holds it (`LibSafeInvariantsZerogTest`).
    uint256 internal constant ZEROG_OWNER_ADDITION_NONCE = 7;
    bytes32 internal constant ZEROG_OWNER_ADDITION_SAFE_TX_HASH =
        0x2b0d8e7ed0d9ac0c7a38b9502bd6e6f0ac63268cb04dcf16fea473c02ccbe5d7;

    struct Entry {
        uint256 chainId;
        address safe;
        uint256 nonce;
        address to;
        uint256 value;
        bytes data;
        uint256 operation;
        bytes32 safeTxHash;
    }

    bytes internal safeCode;

    function setUp() external {
        safeCode = address(new Safe()).code;
    }

    /// @notice Checks every entry of `json` and returns how many there are.
    /// @dev External so a test can expect its revert.
    function check(string memory json) external returns (uint256) {
        if (vm.parseJsonKeys(json, "$").length != 2 || !vm.keyExistsJson(json, ".transactions")) {
            revert PlannedSafeTxsShape();
        }
        uint256 version = vm.parseJsonUint(json, ".version");
        if (version != VERSION) revert PlannedSafeTxsVersion(version);
        uint256 count = 0;
        while (vm.keyExistsJson(json, at(count, ""))) count++;
        Entry[] memory entries = new Entry[](count);
        for (uint256 i = 0; i < count; i++) {
            Entry memory entry = parse(json, i);
            if (entry.safe != LibSafeInvariants.safeForChainId(entry.chainId)) {
                revert PlannedSafeTxNotTokenOwnerSafe(i, entry.safe);
            }
            if (entry.operation > uint256(Enum.Operation.DelegateCall)) {
                revert PlannedSafeTxOperation(i, entry.operation);
            }
            if (
                entry.operation == uint256(Enum.Operation.DelegateCall)
                    && entry.to != LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY
            ) {
                revert PlannedSafeTxDelegateCallTarget(i, entry.to);
            }
            for (uint256 j = 0; j < i; j++) {
                if (entries[j].chainId == entry.chainId && entries[j].nonce == entry.nonce) {
                    revert PlannedSafeTxNonceTaken(i, entry.chainId, entry.nonce);
                }
            }
            bytes32 computed = hashOf(entry);
            if (computed != entry.safeTxHash) revert PlannedSafeTxHashMismatch(i, entry.safeTxHash, computed);
            entries[i] = entry;
        }
        if (keccak256(vm.parseJson(json)) != keccak256(vm.parseJson(file(entries)))) revert PlannedSafeTxsShape();
        return count;
    }

    function at(uint256 i, string memory key) internal pure returns (string memory) {
        return string.concat(".transactions[", vm.toString(i), "]", key);
    }

    function parse(string memory json, uint256 i) internal pure returns (Entry memory) {
        return Entry({
            chainId: vm.parseJsonUint(json, at(i, ".chainId")),
            safe: vm.parseJsonAddress(json, at(i, ".safe")),
            nonce: vm.parseJsonUint(json, at(i, ".nonce")),
            to: vm.parseJsonAddress(json, at(i, ".to")),
            value: vm.parseJsonUint(json, at(i, ".value")),
            data: vm.parseJsonBytes(json, at(i, ".data")),
            operation: vm.parseJsonUint(json, at(i, ".operation")),
            safeTxHash: vm.parseJsonBytes32(json, at(i, ".safeTxHash"))
        });
    }

    /// @dev The hash the Safe at `entry.safe` computes on `entry.chainId`. Its
    /// domain is the chain id and its own address, which `vm.chainId` and
    /// `vm.etch` give the Safe v1.4.1 code here.
    function hashOf(Entry memory entry) internal returns (bytes32) {
        uint256 chainId = block.chainid;
        vm.etch(entry.safe, safeCode);
        vm.chainId(entry.chainId);
        bytes32 hash = LibSafeTx.safeTxHash(
            Safe(payable(entry.safe)),
            SafeTx({to: entry.to, value: entry.value, data: entry.data, operation: Enum.Operation(entry.operation)}),
            entry.nonce
        );
        vm.chainId(chainId);
        return hash;
    }

    function zerogOwnerAddition() internal pure returns (Entry memory) {
        address safe = LibSafeInvariants.safeForChainId(LibSafeInvariants.ZEROG_CHAIN_ID);
        return Entry({
            chainId: LibSafeInvariants.ZEROG_CHAIN_ID,
            safe: safe,
            nonce: ZEROG_OWNER_ADDITION_NONCE,
            to: safe,
            value: 0,
            data: abi.encodeCall(
                OwnerManager.addOwnerWithThreshold,
                (LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_OWNER_7, LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD)
            ),
            operation: uint256(Enum.Operation.Call),
            safeTxHash: ZEROG_OWNER_ADDITION_SAFE_TX_HASH
        });
    }

    function toJson(Entry memory entry) internal pure returns (string memory) {
        return string.concat(
            string.concat(
                "{\"chainId\":",
                vm.toString(entry.chainId),
                ",\"safe\":\"",
                vm.toString(entry.safe),
                "\",\"nonce\":",
                vm.toString(entry.nonce),
                ",\"to\":\"",
                vm.toString(entry.to),
                "\",\"value\":\"",
                vm.toString(entry.value)
            ),
            string.concat(
                "\",\"data\":\"",
                vm.toString(entry.data),
                "\",\"operation\":",
                vm.toString(entry.operation),
                ",\"safeTxHash\":\"",
                vm.toString(entry.safeTxHash),
                "\"}"
            )
        );
    }

    function file(Entry[] memory entries) internal pure returns (string memory) {
        string memory list = "";
        for (uint256 i = 0; i < entries.length; i++) {
            list = string.concat(list, i == 0 ? "" : ",", toJson(entries[i]));
        }
        return string.concat("{\"version\":1,\"transactions\":[", list, "]}");
    }

    function one(Entry memory entry) internal pure returns (string memory) {
        Entry[] memory entries = new Entry[](1);
        entries[0] = entry;
        return file(entries);
    }

    function expectMismatch(Entry memory entry) internal {
        vm.expectPartialRevert(PlannedSafeTxHashMismatch.selector);
        this.check(one(entry));
    }

    function testCommittedFileIsValid() external {
        this.check(vm.readFile(FILE));
    }

    function testAcceptsTheSafeOwnHash() external {
        assertEq(this.check(one(zerogOwnerAddition())), 1);
    }

    function testAcceptsOneNonceOnTwoChains() external {
        Entry[] memory entries = new Entry[](2);
        entries[0] = zerogOwnerAddition();
        entries[1] = zerogOwnerAddition();
        entries[1].chainId = LibSafeInvariants.ETHEREUM_CHAIN_ID;
        entries[1].safeTxHash = hashOf(entries[1]);
        assertEq(this.check(file(entries)), 2);
    }

    function testAcceptsTwoNoncesOnOneChain() external {
        Entry[] memory entries = new Entry[](2);
        entries[0] = zerogOwnerAddition();
        entries[1] = nextNonce();
        assertEq(this.check(file(entries)), 2);
    }

    function testRefusesEachChangedField() external {
        Entry memory entry = zerogOwnerAddition();
        entry.safeTxHash = bytes32(uint256(entry.safeTxHash) ^ 1);
        expectMismatch(entry);

        entry = zerogOwnerAddition();
        entry.nonce += 1;
        expectMismatch(entry);

        entry = zerogOwnerAddition();
        entry.to = address(0xdead);
        expectMismatch(entry);

        entry = zerogOwnerAddition();
        entry.value = 1;
        expectMismatch(entry);

        entry = zerogOwnerAddition();
        entry.data[entry.data.length - 1] ^= 0x01;
        expectMismatch(entry);
    }

    function testRefusesAChangedOperation() external {
        Entry memory entry = zerogOwnerAddition();
        entry.to = LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY;
        entry.safeTxHash = hashOf(entry);
        assertEq(this.check(one(entry)), 1);
        entry.operation = uint256(Enum.Operation.DelegateCall);
        expectMismatch(entry);
    }

    function testRefusesTheSameTransactionOnAnotherChain() external {
        Entry memory entry = zerogOwnerAddition();
        entry.chainId = LibSafeInvariants.ETHEREUM_CHAIN_ID;
        assertEq(entry.safe, LibSafeInvariants.safeForChainId(entry.chainId));
        expectMismatch(entry);
    }

    function testNamesTheMismatchedEntryAndBothHashes() external {
        Entry memory bad = nextNonce();
        bytes32 computed = bad.safeTxHash;
        bad.safeTxHash = ZEROG_OWNER_ADDITION_SAFE_TX_HASH;
        vm.expectRevert(
            abi.encodeWithSelector(PlannedSafeTxHashMismatch.selector, 1, ZEROG_OWNER_ADDITION_SAFE_TX_HASH, computed)
        );
        this.check(secondBad(bad));
    }

    function testRefusesADelegateCallToAnotherContract() external {
        Entry memory bad = nextNonce();
        bad.operation = uint256(Enum.Operation.DelegateCall);
        vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxDelegateCallTarget.selector, 1, bad.to));
        this.check(secondBad(bad));
    }

    function testRefusesAnotherSafe() external {
        Entry memory bad = nextNonce();
        bad.safe = LibSafeInvariants.STOX_TOKEN_OWNER_SAFE;
        vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxNotTokenOwnerSafe.selector, 1, bad.safe));
        this.check(secondBad(bad));
    }

    function testRefusesAnUnsupportedChain() external {
        Entry memory entry = zerogOwnerAddition();
        entry.chainId = 31337;
        vm.expectRevert(abi.encodeWithSelector(UnsupportedChainForTokenOwnerSafe.selector, 31337));
        this.check(one(entry));
    }

    function testRefusesAnOperationAboveDelegateCall() external {
        Entry memory bad = nextNonce();
        bad.operation = 2;
        vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxOperation.selector, 1, 2));
        this.check(secondBad(bad));
    }

    function testRefusesTwoTransactionsAtOneNonce() external {
        Entry memory bad = zerogOwnerAddition();
        bad.value = 1;
        bad.safeTxHash = hashOf(bad);
        vm.expectRevert(
            abi.encodeWithSelector(
                PlannedSafeTxNonceTaken.selector, 1, LibSafeInvariants.ZEROG_CHAIN_ID, ZEROG_OWNER_ADDITION_NONCE
            )
        );
        this.check(secondBad(bad));
    }

    function testRefusesAnotherVersion() external {
        vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxsVersion.selector, 2));
        this.check("{\"version\":2,\"transactions\":[]}");
    }

    function testRefusesAFileWithoutTheTransactionsArray() external {
        vm.expectRevert(PlannedSafeTxsShape.selector);
        this.check("{\"version\":1}");
        vm.expectRevert(PlannedSafeTxsShape.selector);
        this.check("{\"version\":1,\"transaction\":[]}");
        vm.expectRevert(PlannedSafeTxsShape.selector);
        this.check("{\"version\":1,\"transactions\":[],\"other\":0}");
        vm.expectRevert(PlannedSafeTxsShape.selector);
        this.check("{\"transactions\":[]}");
    }

    function testRefusesTransactionsThatAreNotAnArray() external {
        vm.expectRevert(PlannedSafeTxsShape.selector);
        this.check("{\"version\":1,\"transactions\":{}}");
        vm.expectRevert(PlannedSafeTxsShape.selector);
        this.check("{\"version\":1,\"transactions\":null}");
        vm.expectRevert(PlannedSafeTxsShape.selector);
        this.check("{\"version\":1,\"transactions\":\"x\"}");
    }

    function testRefusesAnExtraEntryKey() external {
        string memory entry = toJson(zerogOwnerAddition());
        entry = string.concat(vm.replace(entry, "}", ""), ",\"note\":\"x\"}");
        vm.expectRevert(PlannedSafeTxsShape.selector);
        this.check(string.concat("{\"version\":1,\"transactions\":[", entry, "]}"));
    }

    function testRefusesANumericValue() external {
        string memory entry = vm.replace(toJson(zerogOwnerAddition()), "\"value\":\"0\"", "\"value\":0");
        vm.expectRevert(PlannedSafeTxsShape.selector);
        this.check(string.concat("{\"version\":1,\"transactions\":[", entry, "]}"));
    }

    /// @dev The 0G owner addition one nonce later, with its own hash.
    function nextNonce() internal returns (Entry memory entry) {
        entry = zerogOwnerAddition();
        entry.nonce = ZEROG_OWNER_ADDITION_NONCE + 1;
        entry.safeTxHash = hashOf(entry);
    }

    /// @dev A file whose first entry is valid and whose second is `bad`.
    function secondBad(Entry memory bad) internal pure returns (string memory) {
        Entry[] memory entries = new Entry[](2);
        entries[0] = zerogOwnerAddition();
        entries[1] = bad;
        return file(entries);
    }
}
