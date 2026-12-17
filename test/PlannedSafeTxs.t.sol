// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {ModuleManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/ModuleManager.sol";
import {GuardManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/GuardManager.sol";
import {FallbackManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/FallbackManager.sol";
import {MultiSendCallOnly} from "safe-global-safe-smart-account-1.4.1-3/contracts/libraries/MultiSendCallOnly.sol";
import {LibSafe} from "rain-deploy-0.1.61/src/lib/LibSafe.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.61/src/lib/LibSafeTx.sol";

import {LibSafeInvariants, UnsupportedChainForTokenOwnerSafe} from "../src/lib/LibSafeInvariants.sol";
import {LibTestSafeOwnerAddition} from "./lib/LibTestSafeOwnerAddition.sol";

/// @notice The file is not exactly its canonical form: `version`, a `transactions` array, and in each entry its eight
/// keys, numbers as JSON numbers, `value` as a decimal string, hashes and `data` in lower case, addresses checksummed.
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

/// @notice An entry calls the Safe itself, directly or inside its MultiSendCallOnly bundle, with a function that breaks
/// the Safe's lockdown (`LibSafe.assertLockedDown`: no module, no guard, the canonical fallback handler).
/// @param index The entry.
/// @param selector The refused function.
error PlannedSafeTxBreaksLockdown(uint256 index, bytes4 selector);

/// @notice An entry delegate-calls MultiSendCallOnly with data that is not one `multiSend` call over whole packed
/// calls: another function, a head too short or pointing past the end, a call whose data runs past the end, or bytes
/// left after the last call.
/// @param index The entry.
error PlannedSafeTxBundleMalformed(uint256 index);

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
            bytes32 computed = hashOf(entry);
            if (computed != entry.safeTxHash) revert PlannedSafeTxHashMismatch(i, entry.safeTxHash, computed);
            checkLockdown(i, entry);
            checkText(json, i, entry);
            for (uint256 j = 0; j < i; j++) {
                if (entries[j].chainId == entry.chainId && entries[j].nonce == entry.nonce) {
                    revert PlannedSafeTxNonceTaken(i, entry.chainId, entry.nonce);
                }
            }
            entries[i] = entry;
        }
        if (keccak256(vm.parseJson(json)) != keccak256(vm.parseJson(file(entries)))) revert PlannedSafeTxsShape();
        return count;
    }

    /// @dev Refuses a call to the Safe itself that breaks its lockdown: the entry's own call, or each call of its
    /// `multiSend` payload.
    function checkLockdown(uint256 i, Entry memory entry) internal pure {
        if (entry.operation == uint256(Enum.Operation.Call)) {
            if (entry.to == entry.safe) refuseLockdownCall(i, entry.data);
            return;
        }
        if (entry.data.length < 4 || bytes4(entry.data) != MultiSendCallOnly.multiSend.selector) {
            revert PlannedSafeTxBundleMalformed(i);
        }
        // The selector, the payload's offset and its length.
        if (entry.data.length < 68) revert PlannedSafeTxBundleMalformed(i);
        uint256 head = uint256(bytes32(slice(entry.data, 4, 32)));
        if (head > entry.data.length - 36) revert PlannedSafeTxBundleMalformed(i);
        uint256 payloadLength = uint256(bytes32(slice(entry.data, 4 + head, 32)));
        if (payloadLength > entry.data.length - 36 - head) revert PlannedSafeTxBundleMalformed(i);
        bytes memory packed = slice(entry.data, 36 + head, payloadLength);
        // Each call: operation (1 byte), to (20), value (32), data length (32), data.
        uint256 offset = 0;
        while (offset + 85 <= packed.length) {
            address to = address(bytes20(slice(packed, offset + 1, 20)));
            uint256 length = uint256(bytes32(slice(packed, offset + 53, 32)));
            if (length > packed.length - offset - 85) revert PlannedSafeTxBundleMalformed(i);
            bytes memory data = slice(packed, offset + 85, length);
            if (to == entry.safe) refuseLockdownCall(i, data);
            offset += 85 + length;
        }
        if (offset != packed.length) revert PlannedSafeTxBundleMalformed(i);
    }

    function refuseLockdownCall(uint256 i, bytes memory data) internal pure {
        if (data.length < 4) return;
        // casting to 'bytes4' is safe because `data` holds at least four bytes.
        // forge-lint: disable-next-line(unsafe-typecast)
        bytes4 selector = bytes4(data);
        if (
            selector == ModuleManager.enableModule.selector || selector == ModuleManager.disableModule.selector
                || selector == GuardManager.setGuard.selector || selector == FallbackManager.setFallbackHandler.selector
                || selector == Safe.setup.selector
        ) revert PlannedSafeTxBreaksLockdown(i, selector);
    }

    function slice(bytes memory data, uint256 start, uint256 length) internal pure returns (bytes memory out) {
        out = new bytes(length);
        for (uint256 k = 0; k < length; k++) {
            out[k] = data[start + k];
        }
    }

    /// @dev `vm.parseJson*` decodes hex before the canonical comparison, so letter case is compared on the text as
    /// written.
    function checkText(string memory json, uint256 i, Entry memory entry) internal pure {
        if (
            !sameText(vm.parseJsonString(json, at(i, ".safeTxHash")), vm.toString(entry.safeTxHash))
                || !sameText(vm.parseJsonString(json, at(i, ".data")), vm.toString(entry.data))
                || !sameText(vm.parseJsonString(json, at(i, ".safe")), vm.toString(entry.safe))
                || !sameText(vm.parseJsonString(json, at(i, ".to")), vm.toString(entry.to))
        ) revert PlannedSafeTxsShape();
    }

    function sameText(string memory a, string memory b) internal pure returns (bool) {
        return keccak256(bytes(a)) == keccak256(bytes(b));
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
            nonce: LibTestSafeOwnerAddition.ZEROG_OWNER_ADDITION_NONCE,
            to: safe,
            value: 0,
            data: LibTestSafeOwnerAddition.zerogOwnerAdditionData(),
            operation: uint256(Enum.Operation.Call),
            safeTxHash: LibTestSafeOwnerAddition.ZEROG_OWNER_ADDITION_SAFE_TX_HASH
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
        bad.safeTxHash = LibTestSafeOwnerAddition.ZEROG_OWNER_ADDITION_SAFE_TX_HASH;
        vm.expectRevert(
            abi.encodeWithSelector(
                PlannedSafeTxHashMismatch.selector,
                1,
                LibTestSafeOwnerAddition.ZEROG_OWNER_ADDITION_SAFE_TX_HASH,
                computed
            )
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
                PlannedSafeTxNonceTaken.selector,
                1,
                LibSafeInvariants.ZEROG_CHAIN_ID,
                LibTestSafeOwnerAddition.ZEROG_OWNER_ADDITION_NONCE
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

    function testRefusesHexInAnotherCase() external {
        Entry memory entry = zerogOwnerAddition();
        string memory canonical = toJson(entry);
        string memory hash = vm.toString(entry.safeTxHash);
        string memory data = vm.toString(entry.data);
        string memory safe = vm.toString(entry.safe);
        string[3] memory changed = [
            vm.replace(canonical, hash, string.concat("0x", vm.toUppercase(vm.replace(hash, "0x", "")))),
            vm.replace(canonical, data, string.concat("0x", vm.toUppercase(vm.replace(data, "0x", "")))),
            vm.replace(
                canonical, string.concat("\"safe\":\"", safe), string.concat("\"safe\":\"", vm.toLowercase(safe))
            )
        ];
        for (uint256 k = 0; k < changed.length; k++) {
            vm.expectRevert(PlannedSafeTxsShape.selector);
            this.check(string.concat("{\"version\":1,\"transactions\":[", changed[k], "]}"));
        }
    }

    function testRefusesEachLockdownCallDirectlyAndInABundle() external {
        address safe = LibSafeInvariants.safeForChainId(LibSafeInvariants.ZEROG_CHAIN_ID);
        bytes[5] memory calls = [
            abi.encodeCall(ModuleManager.enableModule, (address(0xbeef))),
            abi.encodeCall(ModuleManager.disableModule, (address(0x1), address(0xbeef))),
            abi.encodeCall(GuardManager.setGuard, (address(0xbeef))),
            abi.encodeCall(FallbackManager.setFallbackHandler, (address(0xbeef))),
            abi.encodeWithSelector(Safe.setup.selector)
        ];
        for (uint256 k = 0; k < calls.length; k++) {
            Entry memory direct = nextNonce();
            direct.data = calls[k];
            direct.safeTxHash = hashOf(direct);
            vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxBreaksLockdown.selector, 1, bytes4(calls[k])));
            this.check(secondBad(direct));

            Entry memory bundle = nextNonce();
            bundle.to = LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY;
            bundle.operation = uint256(Enum.Operation.DelegateCall);
            bundle.data = abi.encodeCall(
                MultiSendCallOnly.multiSend,
                (abi.encodePacked(packedCall(address(0xdead), ""), packedCall(safe, calls[k])))
            );
            bundle.safeTxHash = hashOf(bundle);
            vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxBreaksLockdown.selector, 1, bytes4(calls[k])));
            this.check(secondBad(bundle));
        }
    }

    function testAcceptsABundleThatCallsTheSafeOtherwise() external {
        address safe = LibSafeInvariants.safeForChainId(LibSafeInvariants.ZEROG_CHAIN_ID);
        Entry memory bundle = nextNonce();
        bundle.to = LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY;
        bundle.operation = uint256(Enum.Operation.DelegateCall);
        bundle.data = abi.encodeCall(
            MultiSendCallOnly.multiSend, (packedCall(safe, LibTestSafeOwnerAddition.zerogOwnerAdditionData()))
        );
        bundle.safeTxHash = hashOf(bundle);
        assertEq(this.check(secondBad(bundle)), 2);
    }

    function testRefusesALockdownCallAfterACallWithData() external {
        address safe = LibSafeInvariants.safeForChainId(LibSafeInvariants.ZEROG_CHAIN_ID);
        bytes memory enable = abi.encodeCall(ModuleManager.enableModule, (address(0xbeef)));
        bytes4 selector = ModuleManager.enableModule.selector;
        bytes[2] memory firstData = [LibTestSafeOwnerAddition.zerogOwnerAdditionData(), bytes(hex"00")];
        for (uint256 k = 0; k < firstData.length; k++) {
            Entry memory bundle =
                bundleOf(abi.encodePacked(packedCall(address(0xdead), firstData[k]), packedCall(safe, enable)));
            vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxBreaksLockdown.selector, 1, selector));
            this.check(secondBad(bundle));
        }
    }

    function testAcceptsABundleEndingInACallWithoutData() external {
        address safe = LibSafeInvariants.safeForChainId(LibSafeInvariants.ZEROG_CHAIN_ID);
        Entry memory bundle = bundleOf(
            abi.encodePacked(
                packedCall(safe, LibTestSafeOwnerAddition.zerogOwnerAdditionData()), packedCall(address(0xdead), "")
            )
        );
        assertEq(this.check(secondBad(bundle)), 2);
    }

    function testAcceptsACallToMultiSendAsAPlainCall() external {
        address safe = LibSafeInvariants.safeForChainId(LibSafeInvariants.ZEROG_CHAIN_ID);
        Entry memory entry = nextNonce();
        entry.to = LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY;
        entry.data = abi.encodeCall(
            MultiSendCallOnly.multiSend,
            (packedCall(safe, abi.encodeCall(ModuleManager.enableModule, (address(0xbeef)))))
        );
        entry.safeTxHash = hashOf(entry);
        assertEq(this.check(secondBad(entry)), 2);
    }

    function testRefusesAMalformedBundle() external {
        Entry memory bare = nextNonce();
        bare.to = LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY;
        bare.operation = uint256(Enum.Operation.DelegateCall);
        bare.data = abi.encodePacked(MultiSendCallOnly.multiSend.selector);
        bare.safeTxHash = hashOf(bare);
        vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxBundleMalformed.selector, 1));
        this.check(secondBad(bare));

        bytes memory header = abi.encodePacked(uint8(0), address(0xdead), uint256(0), uint256(4));
        bytes[2] memory payloads = [
            abi.encodePacked(packedCall(address(0xdead), ""), header),
            abi.encodePacked(packedCall(address(0xdead), ""), bytes3(0))
        ];
        for (uint256 k = 0; k < payloads.length; k++) {
            string memory json = secondBad(bundleOf(payloads[k]));
            vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxBundleMalformed.selector, 1));
            this.check(json);
        }
    }

    function testRefusesABundleShorterThanItsPayloadHead() external {
        bytes[2] memory short = [
            abi.encodePacked(MultiSendCallOnly.multiSend.selector, uint256(0), bytes31(0)),
            abi.encodePacked(MultiSendCallOnly.multiSend.selector, uint256(0))
        ];
        for (uint256 k = 0; k < short.length; k++) {
            string memory json = secondBad(delegateCallWith(short[k]));
            vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxBundleMalformed.selector, 1));
            this.check(json);
        }
    }

    function testRefusesAPayloadHeadPastTheEnd() external {
        bytes[4] memory overrun = [
            abi.encodePacked(MultiSendCallOnly.multiSend.selector, uint256(0x20), uint256(5)),
            abi.encodePacked(MultiSendCallOnly.multiSend.selector, uint256(0x1000), uint256(0)),
            // An offset one byte past the last whole length word, and a length one byte longer than the data.
            abi.encodePacked(MultiSendCallOnly.multiSend.selector, uint256(33), uint256(0)),
            abi.encodePacked(MultiSendCallOnly.multiSend.selector, uint256(0x20), uint256(1))
        ];
        for (uint256 k = 0; k < overrun.length; k++) {
            string memory json = secondBad(delegateCallWith(overrun[k]));
            vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxBundleMalformed.selector, 1));
            this.check(json);
        }
    }

    function testRefusesADelegateCallThatIsNotMultiSend() external {
        bytes[3] memory other = [
            bytes(""),
            abi.encodePacked(bytes4(0xdeadbeef)),
            abi.encodeWithSelector(bytes4(0xdeadbeef), uint256(0x20), uint256(0))
        ];
        for (uint256 k = 0; k < other.length; k++) {
            string memory json = secondBad(delegateCallWith(other[k]));
            vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxBundleMalformed.selector, 1));
            this.check(json);
        }
    }

    function testAcceptsAnEmptyBundle() external {
        assertEq(this.check(secondBad(bundleOf(""))), 2);
    }

    function testRefusesACallOneByteLongerThanTheRest() external {
        bytes memory header = abi.encodePacked(uint8(0), address(0xdead), uint256(0), uint256(1));
        string memory json = secondBad(bundleOf(abi.encodePacked(packedCall(address(0xdead), ""), header)));
        vm.expectRevert(abi.encodeWithSelector(PlannedSafeTxBundleMalformed.selector, 1));
        this.check(json);
    }

    /// @dev The 0G owner addition one nonce later, as a DELEGATECALL to MultiSendCallOnly with `data`, with its own
    /// hash.
    function delegateCallWith(bytes memory data) internal returns (Entry memory entry) {
        entry = nextNonce();
        entry.to = LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY;
        entry.operation = uint256(Enum.Operation.DelegateCall);
        entry.data = data;
        entry.safeTxHash = hashOf(entry);
    }

    function testRefusesAToNotChecksummed() external {
        Entry memory entry = nextNonce();
        entry.to = address(0xdEad000000000000000000000000000000000000);
        entry.safeTxHash = hashOf(entry);
        string memory to = vm.toString(entry.to);
        string memory json =
            vm.replace(toJson(entry), string.concat("\"to\":\"", to), string.concat("\"to\":\"", vm.toLowercase(to)));
        vm.expectRevert(PlannedSafeTxsShape.selector);
        this.check(string.concat("{\"version\":1,\"transactions\":[", json, "]}"));
    }

    /// @dev The 0G owner addition one nonce later, as a DELEGATECALL to MultiSendCallOnly over `payload`, with its own
    /// hash.
    function bundleOf(bytes memory payload) internal returns (Entry memory bundle) {
        bundle = nextNonce();
        bundle.to = LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY;
        bundle.operation = uint256(Enum.Operation.DelegateCall);
        bundle.data = abi.encodeCall(MultiSendCallOnly.multiSend, (payload));
        bundle.safeTxHash = hashOf(bundle);
    }

    /// @dev One CALL of a `multiSend` payload.
    function packedCall(address to, bytes memory data) internal pure returns (bytes memory) {
        return abi.encodePacked(uint8(0), to, uint256(0), data.length, data);
    }

    /// @dev The 0G owner addition one nonce later, with its own hash.
    function nextNonce() internal returns (Entry memory entry) {
        entry = zerogOwnerAddition();
        entry.nonce = LibTestSafeOwnerAddition.ZEROG_OWNER_ADDITION_NONCE + 1;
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
