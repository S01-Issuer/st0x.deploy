// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/IBeacon.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {MIGRATION_HEAD_GENESIS} from "rain-deploy-0.1.61/src/interface/IMigrationRegistryV5.sol";
import {LibMigrationRegistryDeploy} from "rain-deploy-0.1.61/src/generated/LibMigrationRegistryDeploy.sol";

import {
    LibBeaconUpgrade,
    BeaconRepoint,
    BeaconMove,
    TimelockCall,
    CodePin
} from "../../../src/lib/LibBeaconUpgrade.sol";
import {ScriptDeclaration} from "../../../src/interface/IStoxScript.sol";
import {LibStoxMigrations} from "../../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../../src/lib/LibTimelockInvariants.sol";
import {LibTestRootLine} from "../../lib/LibTestRootLine.sol";
import {LocalBeaconRepointFixture} from "./LocalBeaconRepointFixture.sol";

contract LibBeaconUpgradeBatchTest is LocalBeaconRepointFixture {
    /// The calls `batch` must produce for the fixture's repoint, built from
    /// the deployed beacons and targets rather than from the repoint.
    function expectedBatch() internal view returns (address[] memory, uint256[] memory, bytes[] memory) {
        address[] memory targets = new address[](7);
        uint256[] memory values = new uint256[](7);
        bytes[] memory payloads = new bytes[](7);
        for (uint256 i = 0; i < 4; i++) {
            targets[i] = beacons[i];
            payloads[i] = abi.encodeCall(UpgradeableBeacon.upgradeTo, (tos[i]));
        }
        targets[4] = proxies[0];
        payloads[4] = abi.encodeCall(IERC20Metadata.name, ());
        targets[5] = proxies[3];
        payloads[5] = abi.encodeCall(IERC20Metadata.symbol, ());
        targets[6] = LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS;
        payloads[6] = LibTestRootLine.recordCalldata(RECORD, MIGRATION_HEAD_GENESIS);
        return (targets, values, payloads);
    }

    /// Every move's `upgradeTo` in move order, then every probe in probe
    /// order, then the record; no call carries value.
    function testBatchIsTheMovesThenTheProbesThenTheRecord() external view {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = LibBeaconUpgrade.batch(repoint());
        (address[] memory expectedTargets, uint256[] memory expectedValues, bytes[] memory expectedPayloads) =
            expectedBatch();
        assertEq(targets, expectedTargets, "targets");
        assertEq(values, expectedValues, "values");
        assertEq(payloads.length, expectedPayloads.length, "payloads length");
        for (uint256 i = 0; i < payloads.length; i++) {
            assertEq(payloads[i], expectedPayloads[i], vm.toString(i));
        }
    }

    /// A repoint with one move and no probes is that move, then the record.
    function testBatchWithoutProbesIsTheMovesThenTheRecord() external view {
        bytes32 id = keccak256("test.single-move");
        bytes32 onto = keccak256("test.single-move.onto");
        BeaconMove[] memory moves = new BeaconMove[](1);
        moves[0] = repoint().moves[2];
        BeaconRepoint memory single = BeaconRepoint({
            salt: keccak256("test.single-move.salt"),
            moves: moves,
            probes: new TimelockCall[](0),
            requiredCode: new CodePin[](0),
            record: ScriptDeclaration({id: id, onto: onto, history: false})
        });
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = LibBeaconUpgrade.batch(single);
        assertEq(targets.length, 2, "targets length");
        assertEq(values.length, 2, "values length");
        assertEq(payloads.length, 2, "payloads length");
        assertEq(targets[0], beacons[2], "beacon");
        assertEq(payloads[0], abi.encodeCall(UpgradeableBeacon.upgradeTo, (tos[2])), "upgrade");
        assertEq(targets[1], LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS, "registry");
        assertEq(payloads[1], LibTestRootLine.recordCalldata(id, onto), "record");
        assertEq(values[0], 0, "upgrade value");
        assertEq(values[1], 0, "record value");
    }

    /// The operation id is the timelock's batch hash of the batch, no
    /// predecessor, and the repoint's salt.
    function testOperationIdIsTheBatchHashUnderTheSalt() external view {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = expectedBatch();
        assertEq(
            LibBeaconUpgrade.operationId(repoint(), address(timelock)),
            keccak256(abi.encode(targets, values, payloads, bytes32(0), SALT))
        );
    }

    /// Two repoints that differ only in salt are different operations.
    function testOperationIdFollowsTheSalt() external view {
        BeaconRepoint memory other = repoint();
        other.salt = keccak256("test.local-beacon-repoint.other");
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = expectedBatch();
        bytes32 id = LibBeaconUpgrade.operationId(other, address(timelock));
        assertEq(id, keccak256(abi.encode(targets, values, payloads, bytes32(0), other.salt)), "other salt");
        assertNotEq(id, LibBeaconUpgrade.operationId(repoint(), address(timelock)), "distinct");
    }

    /// `scheduleCalldata` is `scheduleBatch` of the batch, no predecessor,
    /// the salt and the pinned delay.
    function testScheduleCalldataIsTheBatchAtThePinnedDelay() external view {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = expectedBatch();
        assertEq(
            LibBeaconUpgrade.scheduleCalldata(repoint()),
            abi.encodeCall(
                TimelockController.scheduleBatch,
                (targets, values, payloads, bytes32(0), SALT, LibTimelockInvariants.TIMELOCK_MIN_DELAY)
            )
        );
    }

    /// The proposer sending `scheduleCalldata` schedules `operationId` for
    /// the pinned delay; after it any account executes the batch, every
    /// beacon serves its target, the record lands, and `assertExecuted`
    /// passes.
    function testScheduledRepointExecutesAfterTheDelay() external {
        BeaconRepoint memory beaconRepoint = repoint();
        bytes32 id = LibBeaconUpgrade.operationId(beaconRepoint, address(timelock));
        string[] memory before = LibBeaconUpgrade.metadata(tokens());

        vm.prank(proposer);
        (bool success,) = address(timelock).call(LibBeaconUpgrade.scheduleCalldata(beaconRepoint));
        assertTrue(success, "schedule");
        assertTrue(timelock.isOperationPending(id), "pending");
        assertFalse(timelock.isOperationReady(id), "not ready");
        assertEq(timelock.getTimestamp(id), block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY, "ready at");

        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) =
            LibBeaconUpgrade.batch(beaconRepoint);
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        vm.prank(makeAddr("anyone"));
        timelock.executeBatch(targets, values, payloads, bytes32(0), SALT);

        assertTrue(timelock.isOperationDone(id), "done");
        for (uint256 i = 0; i < 4; i++) {
            assertEq(IBeacon(beacons[i]).implementation(), tos[i], vm.toString(i));
        }
        assertEq(LibStoxMigrations.head(), RECORD, "record");
        harness.callAssertExecuted(beaconRepoint, tokens(), before);
    }
}
