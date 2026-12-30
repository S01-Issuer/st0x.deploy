// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.62/src/lib/LibSafeTxBuilderJson.sol";

import {createZerogTokensDeclaration} from "../../../script/20261119-create-zerog-tokens.s.sol";
import {
    scheduleZerogOrchestratorRolesDeclaration
} from "../../../script/20261123-schedule-zerog-orchestrator-roles.s.sol";
import {
    VAULT_DEPLOYER_0_1_1_FIRST_NONCE,
    WRAPPER_DEPLOYER_0_1_1_FIRST_NONCE,
    ZEROG_NEW_TOKEN_COUNT,
    ZEROG_NEW_TOKENS_FIRST_SLOT
} from "../../../script/20261208-create-zerog-ant-zerostack.s.sol";
import {LibProdDeployV4} from "../../../src/generated/LibProdDeployV4.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {
    LibSafeQueue,
    SafeQueue,
    SafeQueueHashMismatch,
    SafeQueueMalformed,
    SafeQueueNonceMismatch,
    SafeQueueNonceMoved
} from "../../../src/lib/LibSafeQueue.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations, UnexpectedMigrationLine} from "../../../src/lib/LibStoxMigrations.sol";
import {SafeNonceWriter} from "../../concrete/SafeNonceWriter.sol";
import {StoxSafeBundleScriptHarness} from "../../concrete/StoxSafeBundleScriptHarness.sol";
import {LibLocalProdState} from "../../lib/LibLocalProdState.sol";
import {LibTestSafeOwnerRoster} from "../../lib/LibTestSafeOwnerRoster.sol";
import {CreateZerogAntZerostackHarness} from "../../script/CreateZerogAntZerostackHarness.sol";
import {FillZerogTokenSlotsHarness} from "../../script/FillZerogTokenSlotsHarness.sol";
import {SafeProposerHarness} from "../../script/SafeProposerHarness.sol";
import {ScheduleZerogOrchestratorRolesHarness} from "../../script/ScheduleZerogOrchestratorRolesHarness.sol";
import {ZerogRootLineFixture} from "../../script/ZerogRootLineFixture.sol";

struct QueueEntry {
    SafeTx txn;
    uint256 nonce;
    bytes32 safeTxHash;
}

/// @dev Each field holds its entries JSON-encoded as the Safe Transaction Service returns them.
struct QueueFile {
    string[] to;
    string[] value;
    string[] data;
    string[] operation;
    string[] nonce;
    string[] safeTxHash;
}

/// @dev `vm.setEnv` is process-wide, so `SAFE_QUEUE` is set by one test only.
contract StoxSafeBundleScriptTest is ZerogRootLineFixture {
    uint256 internal constant ETHEREUM_BLOCK = 26491000;
    uint256 internal constant FIELD_COUNT = 6;
    uint256 internal constant TRANSFER_VALUE = 1 ether;

    StoxSafeBundleScriptHarness internal sScript;
    uint256 internal sAtFork;

    function ethereumSafe() internal pure returns (Safe) {
        return Safe(payable(LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_ETHEREUM));
    }

    function recipient() internal pure returns (address) {
        return address(uint160(uint256(keccak256("safe-queue-recipient"))));
    }

    function testQueueSafeIsTheChainSafe() external {
        StoxSafeBundleScriptHarness script = new StoxSafeBundleScriptHarness();
        vm.chainId(LibSafeInvariants.ETHEREUM_CHAIN_ID);
        assertEq(script.queueSafe(), LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_ETHEREUM, "Ethereum");
        vm.chainId(LibSafeInvariants.BASE_CHAIN_ID);
        assertEq(script.queueSafe(), LibSafeInvariants.STOX_TOKEN_OWNER_SAFE, "Base");
    }

    function testSetUpExecutesTheSafeQueue() external {
        vm.createSelectFork(LibStoxDeployNetworks.ETHEREUM, ETHEREUM_BLOCK);
        LibTestSafeOwnerRoster.applyPinnedRoster(vm);
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.BACKFILL_MIGRATION_REGISTRY_V5, "line at the backfill");
        assertGt(ethereumSafe().nonce(), 0, "Safe has executed");
        assertEq(recipient().balance, 0, "recipient empty");
        assertEq(recipient().code.length, 0, "recipient has no code");
        sScript = new StoxSafeBundleScriptHarness();
        sAtFork = vm.snapshotState();

        checkNoQueueExecutesNothing();
        checkOneTxQueueExecutes();
        checkTwoTxQueueExecutesInOrder();
        checkMismatchedLengthsRevert();
        checkNonceMismatchReverts();
        checkHashMismatchReverts();
        checkScheduleAuthorsOnTheQueuedTokenRecord();
        checkZerogTokensAuthorOnTheQueuedFill();
    }

    /// On a local Safe, with no fork and no `SAFE_QUEUE`: `setUp` refuses a queue file whose arrays differ in
    /// length, a transaction off the Safe's next nonce and one whose fields do not hash to its `safeTxHash`, executes
    /// nothing for a queue file that does not exist, and executes a queued transaction that passes.
    function testSetUpChecksAndExecutesTheQueueOnALocalSafe() external {
        vm.chainId(LibSafeInvariants.ETHEREUM_CHAIN_ID);
        Safe safe = LibLocalProdState.safe(vm, LibSafeInvariants.ETHEREUM_CHAIN_ID, LibSafeInvariants.expectedOwners());
        StoxSafeBundleScriptHarness script = new StoxSafeBundleScriptHarness();
        uint256 live = safe.nonce();
        vm.deal(address(safe), TRANSFER_VALUE);
        QueueEntry memory signed = entry(transferTx(), live);
        QueueEntry[] memory entries = new QueueEntry[](1);

        entries[0] = signed;
        for (uint256 field = 0; field < FIELD_COUNT; field++) {
            QueueFile memory file = withExtraEntry(queueFile(entries), field);
            script.setQueueFile(writeQueue(string.concat("local-malformed-", vm.toString(field)), file));
            vm.expectRevert(abi.encodeWithSelector(SafeQueueMalformed.selector));
            script.setUp();
        }

        entries[0] = entry(transferTx(), live + 1);
        script.setQueueFile(writeQueue("local-nonce-ahead", queueFile(entries)));
        vm.expectRevert(abi.encodeWithSelector(SafeQueueNonceMismatch.selector, live, live + 1));
        script.setUp();

        entries[0] = QueueEntry({txn: tampered(signed.txn, 2), nonce: live, safeTxHash: signed.safeTxHash});
        script.setQueueFile(writeQueue("local-tampered", queueFile(entries)));
        vm.expectRevert(
            abi.encodeWithSelector(
                SafeQueueHashMismatch.selector, live, signed.safeTxHash, hashOf(entries[0].txn, live)
            )
        );
        script.setUp();

        string memory missing = "out/stox-safe-bundle-script-local-missing.json";
        if (vm.exists(missing)) vm.removeFile(missing);
        script.setQueueFile(missing);
        script.setUp();
        assertEq(safe.nonce(), live, "missing file: nonce");
        assertEq(recipient().balance, 0, "missing file: nothing transferred");

        entries[0] = signed;
        script.setQueueFile(writeQueue("local-one-tx", queueFile(entries)));
        script.setUp();
        assertEq(safe.nonce(), live + 1, "nonce");
        assertEq(recipient().balance, TRANSFER_VALUE, "transferred");
    }

    /// The revert of a queued transaction that left the Safe at `actual`, not at `expected`, the nonce past it.
    function nonceMoved(uint256 expected, uint256 actual) internal pure returns (bytes memory) {
        return abi.encodeWithSelector(SafeQueueNonceMoved.selector, expected, actual);
    }

    /// On a local Safe: `setUp` refuses a queued DELEGATECALL that writes the Safe's nonce, as the last transaction
    /// of the queue and before another, whose hash was checked at a nonce the Safe is no longer at. The writer moves
    /// the nonce forward, or back to `live`, the value before `execTransaction` incremented it.
    function testSetUpRefusesAQueuedTransactionThatMovesTheSafeNonce() external {
        vm.chainId(LibSafeInvariants.ETHEREUM_CHAIN_ID);
        Safe safe = LibLocalProdState.safe(vm, LibSafeInvariants.ETHEREUM_CHAIN_ID, LibSafeInvariants.expectedOwners());
        StoxSafeBundleScriptHarness script = new StoxSafeBundleScriptHarness();
        uint256 live = safe.nonce();
        vm.deal(address(safe), TRANSFER_VALUE);
        address writer = address(new SafeNonceWriter());
        uint256[2] memory movedNonces = [live + 5, live];

        for (uint256 i = 0; i < movedNonces.length; i++) {
            uint256 moved = movedNonces[i];
            SafeTx memory moveNonce = SafeTx({
                to: writer,
                value: 0,
                data: abi.encodeCall(SafeNonceWriter.writeNonce, (moved)),
                operation: Enum.Operation.DelegateCall
            });

            QueueEntry[] memory entries = new QueueEntry[](1);
            entries[0] = entry(moveNonce, live);
            script.setQueueFile(
                writeQueue(string.concat("local-nonce-moved-last-", vm.toString(i)), queueFile(entries))
            );
            vm.expectRevert(nonceMoved(live + 1, moved));
            script.setUp();

            entries = new QueueEntry[](2);
            entries[0] = entry(moveNonce, live);
            entries[1] = entry(transferTx(), live + 1);
            script.setQueueFile(
                writeQueue(string.concat("local-nonce-moved-first-", vm.toString(i)), queueFile(entries))
            );
            vm.expectRevert(nonceMoved(live + 1, moved));
            script.setUp();
            assertEq(safe.nonce(), live, "nonce");
            assertEq(recipient().balance, 0, "nothing transferred");
        }
    }

    /// On a local Safe: the default queue file is the path at `SAFE_QUEUE`, empty while it is unset or empty, and
    /// `setUp` replays the file it names; `SafeProposer` reads its queue there too. The only test that sets `SAFE_QUEUE`,
    /// because `vm.setEnv` is process-wide.
    function testSetUpReplaysTheQueueAtSafeQueue() external {
        assertFalse(vm.envExists("SAFE_QUEUE"), "SAFE_QUEUE unset before the test");
        vm.chainId(LibSafeInvariants.ETHEREUM_CHAIN_ID);
        Safe safe = LibLocalProdState.safe(vm, LibSafeInvariants.ETHEREUM_CHAIN_ID, LibSafeInvariants.expectedOwners());
        StoxSafeBundleScriptHarness script = new StoxSafeBundleScriptHarness();
        SafeProposerHarness proposer = new SafeProposerHarness("");
        uint256 live = safe.nonce();
        vm.deal(address(safe), TRANSFER_VALUE);

        assertEq(script.defaultQueueFile(), "", "unset: path");
        script.setUp();
        assertEq(safe.nonce(), live, "unset: nonce");

        vm.setEnv("SAFE_QUEUE", "");
        assertEq(script.defaultQueueFile(), "", "empty: path");
        script.setUp();
        assertEq(safe.nonce(), live, "empty: nonce");

        QueueEntry[] memory entries = new QueueEntry[](1);
        entries[0] = entry(transferTx(), live);
        string memory path = writeQueue("local-env-one-tx", queueFile(entries));
        vm.setEnv("SAFE_QUEUE", path);
        string memory read = script.defaultQueueFile();
        string memory proposerRead = proposer.defaultQueueFile();
        script.setUp();
        vm.setEnv("SAFE_QUEUE", "");
        assertEq(read, path, "set: path");
        assertEq(proposerRead, path, "set: proposer's path");
        assertEq(safe.nonce(), live + 1, "set: nonce");
        assertEq(recipient().balance, TRANSFER_VALUE, "set: transferred");
    }

    function externalRead(string memory path) external view returns (SafeQueue memory) {
        return LibSafeQueue.read(vm, path);
    }

    /// An operation above DELEGATECALL is refused, also one that a narrowing to `uint8` would read as a CALL.
    function testReadRefusesAnOperationAboveDelegateCall() external {
        QueueFile memory file = QueueFile({
            to: new string[](1),
            value: new string[](1),
            data: new string[](1),
            operation: new string[](1),
            nonce: new string[](1),
            safeTxHash: new string[](1)
        });
        file.to[0] = quoted(vm.toString(recipient()));
        file.value[0] = quoted("0");
        file.data[0] = quoted("0x");
        file.nonce[0] = "0";
        file.safeTxHash[0] = quoted(vm.toString(bytes32(0)));
        string[2] memory operations = ["2", "256"];
        for (uint256 i = 0; i < operations.length; i++) {
            file.operation[0] = operations[i];
            string memory path = writeQueue(string.concat("operation-", operations[i]), file);
            vm.expectRevert(abi.encodeWithSelector(SafeQueueMalformed.selector));
            this.externalRead(path);
        }
        file.operation[0] = "1";
        assertEq(
            uint256(this.externalRead(writeQueue("operation-1", file)).txs[0].operation),
            uint256(Enum.Operation.DelegateCall),
            "DELEGATECALL read"
        );
    }

    function checkNoQueueExecutesNothing() internal {
        vm.revertToState(sAtFork);
        uint256 live = ethereumSafe().nonce();

        string memory missing = "out/stox-safe-bundle-script-missing.json";
        if (vm.exists(missing)) vm.removeFile(missing);
        sScript.setQueueFile(missing);
        sScript.setUp();
        assertEq(ethereumSafe().nonce(), live, "missing file: nonce");

        sScript.setQueueFile(writeQueue("no-entries", queueFile(new QueueEntry[](0))));
        sScript.setUp();
        assertEq(ethereumSafe().nonce(), live, "no entries: nonce");
    }

    function checkOneTxQueueExecutes() internal {
        vm.revertToState(sAtFork);
        uint256 live = ethereumSafe().nonce();
        vm.deal(address(ethereumSafe()), TRANSFER_VALUE);
        QueueEntry[] memory entries = new QueueEntry[](1);
        entries[0] = entry(transferTx(), live);

        sScript.setQueueFile(writeQueue("one-tx", queueFile(entries)));
        sScript.setUp();

        assertEq(ethereumSafe().nonce(), live + 1, "one tx: nonce");
        assertEq(recipient().balance, TRANSFER_VALUE, "one tx: transferred");
    }

    function checkTwoTxQueueExecutesInOrder() internal {
        vm.revertToState(sAtFork);
        uint256 live = ethereumSafe().nonce();

        sScript.setQueueFile(writeQueue("two-tx", queueFile(twoRecords(live))));
        sScript.setUp();

        assertEq(ethereumSafe().nonce(), live + 2, "two tx: nonce");
        assertEq(LibStoxMigrations.applied(LibStoxMigrations.CREATE_ZEROG_TOKENS), block.timestamp, "first record");
        assertEq(
            LibStoxMigrations.applied(LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES),
            block.timestamp,
            "second record"
        );
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES, "two tx: head");
    }

    function checkMismatchedLengthsRevert() internal {
        for (uint256 field = 0; field < FIELD_COUNT; field++) {
            vm.revertToState(sAtFork);
            uint256 live = ethereumSafe().nonce();
            vm.deal(address(ethereumSafe()), TRANSFER_VALUE);
            QueueEntry[] memory entries = new QueueEntry[](1);
            entries[0] = entry(transferTx(), live);
            QueueFile memory file = withExtraEntry(queueFile(entries), field);

            sScript.setQueueFile(writeQueue(string.concat("malformed-", vm.toString(field)), file));
            vm.expectRevert(abi.encodeWithSelector(SafeQueueMalformed.selector));
            sScript.setUp();
        }
    }

    function checkNonceMismatchReverts() internal {
        vm.revertToState(sAtFork);
        uint256 live = ethereumSafe().nonce();
        QueueEntry[] memory entries = new QueueEntry[](1);

        entries[0] = entry(transferTx(), live + 1);
        expectNonceMismatch("nonce-ahead", entries, live, live + 1);

        entries[0] = entry(transferTx(), live - 1);
        expectNonceMismatch("nonce-behind", entries, live, live - 1);

        entries = new QueueEntry[](2);
        entries[0] = entry(transferTx(), live);
        entries[1] = entry(transferTx(), live + 2);
        expectNonceMismatch("nonce-gap", entries, live + 1, live + 2);
    }

    function expectNonceMismatch(string memory name, QueueEntry[] memory entries, uint256 expected, uint256 actual)
        internal
    {
        vm.revertToState(sAtFork);
        vm.deal(address(ethereumSafe()), 2 * TRANSFER_VALUE);
        sScript.setQueueFile(writeQueue(name, queueFile(entries)));
        vm.expectRevert(abi.encodeWithSelector(SafeQueueNonceMismatch.selector, expected, actual));
        sScript.setUp();
    }

    function checkHashMismatchReverts() internal {
        vm.revertToState(sAtFork);
        uint256 live = ethereumSafe().nonce();
        QueueEntry[] memory entries = new QueueEntry[](1);
        string[4] memory fields = ["to", "value", "data", "operation"];
        for (uint256 field = 0; field < fields.length; field++) {
            QueueEntry memory signed = entry(transferTx(), live);
            entries[0] = QueueEntry({txn: tampered(signed.txn, field), nonce: live, safeTxHash: signed.safeTxHash});
            expectHashMismatch(
                string.concat("tampered-", fields[field]),
                entries,
                live,
                signed.safeTxHash,
                hashOf(entries[0].txn, live)
            );
        }

        bytes32 atNextNonce = hashOf(transferTx(), live + 1);
        entries[0] = QueueEntry({txn: transferTx(), nonce: live, safeTxHash: atNextNonce});
        expectHashMismatch("hash-at-next-nonce", entries, live, atNextNonce, hashOf(transferTx(), live));

        entries = twoRecords(live);
        bytes32 secondSigned = entries[1].safeTxHash;
        entries[1].txn = tampered(entries[1].txn, 2);
        expectHashMismatch("tampered-second", entries, live + 1, secondSigned, hashOf(entries[1].txn, live + 1));
    }

    function expectHashMismatch(
        string memory name,
        QueueEntry[] memory entries,
        uint256 nonce,
        bytes32 expected,
        bytes32 actual
    ) internal {
        vm.revertToState(sAtFork);
        vm.deal(address(ethereumSafe()), TRANSFER_VALUE + 1);
        sScript.setQueueFile(writeQueue(name, queueFile(entries)));
        vm.expectRevert(abi.encodeWithSelector(SafeQueueHashMismatch.selector, nonce, expected, actual));
        sScript.setUp();
    }

    function checkScheduleAuthorsOnTheQueuedTokenRecord() internal {
        vm.revertToState(sAtFork);
        Safe safe = ethereumSafe();
        uint256 live = safe.nonce();
        ScheduleZerogOrchestratorRolesHarness schedule = new ScheduleZerogOrchestratorRolesHarness("safe-queue");
        assertEq(schedule.queueSafe(), address(safe), "schedule queue Safe");

        vm.expectRevert(
            abi.encodeWithSelector(UnexpectedMigrationLine.selector, LibStoxMigrations.BACKFILL_MIGRATION_REGISTRY_V5)
        );
        schedule.run();

        SafeTx[] memory tokenRecord = new SafeTx[](1);
        tokenRecord[0] = LibStoxMigrations.recordTx(createZerogTokensDeclaration());
        QueueEntry[] memory entries = new QueueEntry[](1);
        entries[0] = entry(LibSafeTx.multiSendTx(tokenRecord), live);
        schedule.setQueueFile(writeQueue("create-zerog-tokens", queueFile(entries)));
        schedule.setUp();

        assertEq(safe.nonce(), live + 1, "queued record executed");
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.CREATE_ZEROG_TOKENS, "line at the token creation");

        SafeTx[] memory scheduleRecord = new SafeTx[](1);
        scheduleRecord[0] = LibStoxMigrations.recordTx(scheduleZerogOrchestratorRolesDeclaration());
        bytes32 authored = schedule.run();

        assertEq(authored, hashOf(LibSafeTx.bundleTx(scheduleRecord), live + 1), "authored at the next nonce");
        assertEq(safe.nonce(), live + 2, "schedule executed on top");
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES, "line at the schedule");
    }

    /// @notice tANT and tZSTK author on 0G's queued, unexecuted slot fill: `setUp` executes the fill on the fork, and
    /// the creation authors and verifies at the next nonce and lands both tokens. Runs last: it leaves 0G selected.
    function checkZerogTokensAuthorOnTheQueuedFill() internal {
        forkZerogAtTheTokenRecord();
        landZerogLineBefore(LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS);
        Safe safe = zerogSafe();
        uint256 live = safe.nonce();
        FillZerogTokenSlotsHarness fill = new FillZerogTokenSlotsHarness("safe-queue");
        fill.callPreflight();
        SafeTx memory fillTx = LibSafeTx.bundleTx(fill.callAuthorBundle());
        CreateZerogAntZerostackHarness creation = new CreateZerogAntZerostackHarness("safe-queue");
        assertEq(creation.queueSafe(), address(safe), "creation queue Safe");

        vm.expectRevert(
            abi.encodeWithSelector(UnexpectedMigrationLine.selector, LibStoxMigrations.BIND_AUTHORISER_INITIAL_ADMIN)
        );
        creation.run();

        QueueEntry[] memory entries = new QueueEntry[](1);
        entries[0] = QueueEntry({txn: fillTx, nonce: live, safeTxHash: LibSafeTx.safeTxHash(safe, fillTx, live)});
        creation.setQueueFile(writeQueue("fill-zerog-token-slots", queueFile(entries)));
        creation.setUp();

        assertEq(safe.nonce(), live + 1, "queued fill executed");
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS, "line at the fill");
        assertDeployersAt(ZEROG_NEW_TOKENS_FIRST_SLOT);
        uint256 queued = vm.snapshotState();

        bytes32 authored = creation.run();

        (,, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(creation.callArtifactPath()));
        assertEq(txs.length, 7, "probes, two creations and hand-offs, record");
        assertEq(authored, LibSafeTx.bundleSafeTxHash(safe, txs, live + 1), "authored at the next nonce");
        assertEq(safe.nonce(), live + 2, "creation executed on top");
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK, "line at the creation");
        assertDeployersAt(ZEROG_NEW_TOKENS_FIRST_SLOT + ZEROG_NEW_TOKEN_COUNT);
        creation.callAssertPostState();

        vm.revertToState(queued);
        assertEq(creation.verify(creation.callArtifactPath()), authored, "signers verify on the queued fill");
    }

    function assertDeployersAt(uint256 count) internal view {
        assertEq(
            vm.getNonce(LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1),
            VAULT_DEPLOYER_0_1_1_FIRST_NONCE + 2 * count,
            "vault deployer"
        );
        assertEq(
            vm.getNonce(LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1),
            WRAPPER_DEPLOYER_0_1_1_FIRST_NONCE + count,
            "wrapper deployer"
        );
    }

    function transferTx() internal pure returns (SafeTx memory) {
        return SafeTx({to: recipient(), value: TRANSFER_VALUE, data: hex"c0ffee", operation: Enum.Operation.Call});
    }

    function twoRecords(uint256 live) internal view returns (QueueEntry[] memory) {
        QueueEntry[] memory entries = new QueueEntry[](2);
        entries[0] = entry(LibStoxMigrations.recordTx(createZerogTokensDeclaration()), live);
        entries[1] = entry(LibStoxMigrations.recordTx(scheduleZerogOrchestratorRolesDeclaration()), live + 1);
        return entries;
    }

    function tampered(SafeTx memory txn, uint256 field) internal pure returns (SafeTx memory) {
        SafeTx memory changed = SafeTx({to: txn.to, value: txn.value, data: txn.data, operation: txn.operation});
        if (field == 0) changed.to = address(0xdead);
        if (field == 1) changed.value = txn.value + 1;
        if (field == 2) changed.data = bytes.concat(txn.data, hex"00");
        if (field == 3) changed.operation = Enum.Operation.DelegateCall;
        return changed;
    }

    function hashOf(SafeTx memory txn, uint256 nonce) internal view returns (bytes32) {
        return ethereumSafe()
            .getTransactionHash(txn.to, txn.value, txn.data, txn.operation, 0, 0, 0, address(0), address(0), nonce);
    }

    function entry(SafeTx memory txn, uint256 nonce) internal view returns (QueueEntry memory) {
        return QueueEntry({txn: txn, nonce: nonce, safeTxHash: hashOf(txn, nonce)});
    }

    function quoted(string memory raw) internal pure returns (string memory) {
        return string.concat("\"", raw, "\"");
    }

    function queueFile(QueueEntry[] memory entries) internal pure returns (QueueFile memory) {
        QueueFile memory file = QueueFile({
            to: new string[](entries.length),
            value: new string[](entries.length),
            data: new string[](entries.length),
            operation: new string[](entries.length),
            nonce: new string[](entries.length),
            safeTxHash: new string[](entries.length)
        });
        for (uint256 i = 0; i < entries.length; i++) {
            file.to[i] = quoted(vm.toString(entries[i].txn.to));
            file.value[i] = quoted(vm.toString(entries[i].txn.value));
            file.data[i] = quoted(vm.toString(entries[i].txn.data));
            file.operation[i] = vm.toString(uint256(entries[i].txn.operation));
            file.nonce[i] = vm.toString(entries[i].nonce);
            file.safeTxHash[i] = quoted(vm.toString(entries[i].safeTxHash));
        }
        return file;
    }

    function withExtra(string[] memory items) internal pure returns (string[] memory) {
        string[] memory longer = new string[](items.length + 1);
        for (uint256 i = 0; i < items.length; i++) {
            longer[i] = items[i];
        }
        longer[items.length] = items[0];
        return longer;
    }

    function withExtraEntry(QueueFile memory file, uint256 field) internal pure returns (QueueFile memory) {
        if (field == 0) file.to = withExtra(file.to);
        if (field == 1) file.value = withExtra(file.value);
        if (field == 2) file.data = withExtra(file.data);
        if (field == 3) file.operation = withExtra(file.operation);
        if (field == 4) file.nonce = withExtra(file.nonce);
        if (field == 5) file.safeTxHash = withExtra(file.safeTxHash);
        return file;
    }

    function jsonArray(string[] memory items) internal pure returns (string memory) {
        string memory json = "[";
        for (uint256 i = 0; i < items.length; i++) {
            if (i > 0) json = string.concat(json, ",");
            json = string.concat(json, items[i]);
        }
        return string.concat(json, "]");
    }

    function writeQueue(string memory name, QueueFile memory file) internal returns (string memory) {
        string memory path = string.concat("out/stox-safe-bundle-script-", name, ".json");
        vm.writeFile(
            path,
            string.concat(
                "{\"to\":",
                jsonArray(file.to),
                ",\"value\":",
                jsonArray(file.value),
                ",\"data\":",
                jsonArray(file.data),
                ",\"operation\":",
                jsonArray(file.operation),
                ",\"nonce\":",
                jsonArray(file.nonce),
                ",\"safeTxHash\":",
                jsonArray(file.safeTxHash),
                "}"
            )
        );
        return path;
    }
}
