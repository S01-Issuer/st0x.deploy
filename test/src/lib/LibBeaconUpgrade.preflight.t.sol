// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";

import {
    LibBeaconUpgrade,
    BeaconRepoint,
    ImplementationNotDeployed,
    BeaconAlreadyUpgraded,
    OperationAlreadyScheduled
} from "../../../src/lib/LibBeaconUpgrade.sol";
import {
    BeaconCodehashMismatch,
    BeaconImplementationMismatch,
    BeaconOwnerMismatch
} from "../../../src/lib/LibBeaconInvariants.sol";
import {LibTimelockInvariants} from "../../../src/lib/LibTimelockInvariants.sol";
import {MetadataImplementation} from "../../concrete/MetadataImplementation.sol";
import {LocalBeaconRepointFixture} from "./LocalBeaconRepointFixture.sol";

contract LibBeaconUpgradePreflightTest is LocalBeaconRepointFixture {
    function schedule(BeaconRepoint memory beaconRepoint) internal {
        vm.prank(proposer);
        (bool success,) = address(timelock).call(LibBeaconUpgrade.scheduleCalldata(beaconRepoint));
        assertTrue(success, "schedule");
    }

    /// A repoint whose code is in place, whose beacons serve their `from`
    /// under the timelock, and which is not scheduled passes.
    function testPreflightPassesAnUnscheduledRepoint() external view {
        harness.callAssertPreflight(repoint(), address(timelock));
    }

    /// Every beacon is checked to serve its `from`.
    function testPreflightRefusesABeaconOffItsFrom() external {
        address other = address(new MetadataImplementation("Other", "OT"));
        for (uint256 i = 0; i < 4; i++) {
            uint256 snapshot = vm.snapshotState();
            vm.prank(address(timelock));
            UpgradeableBeacon(beacons[i]).upgradeTo(other);
            vm.expectRevert(abi.encodeWithSelector(BeaconImplementationMismatch.selector, beacons[i], froms[i], other));
            harness.callAssertPreflight(repoint(), address(timelock));
            vm.revertToState(snapshot);
        }
    }

    /// Every beacon is checked to be owned by the timelock passed in.
    function testPreflightRefusesABeaconTheTimelockDoesNotOwn() external {
        address stranger = makeAddr("stranger");
        for (uint256 i = 0; i < 4; i++) {
            uint256 snapshot = vm.snapshotState();
            vm.prank(address(timelock));
            UpgradeableBeacon(beacons[i]).transferOwnership(stranger);
            vm.expectRevert(
                abi.encodeWithSelector(BeaconOwnerMismatch.selector, beacons[i], address(timelock), stranger)
            );
            harness.callAssertPreflight(repoint(), address(timelock));
            vm.revertToState(snapshot);
        }
    }

    /// Every beacon is checked against the move's beacon codehash.
    function testPreflightRefusesABeaconWithOtherCode() external view {
        bytes32 pinned = keccak256("test.other-beacon-code");
        for (uint256 i = 0; i < 4; i++) {
            BeaconRepoint memory beaconRepoint = repoint();
            beaconRepoint.moves[i].beaconCodehash = pinned;
            vm.expectRevert(
                abi.encodeWithSelector(BeaconCodehashMismatch.selector, beacons[i], pinned, beacons[i].codehash)
            );
            harness.callAssertPreflight(beaconRepoint, address(timelock));
        }
    }

    /// Every target is checked to have code.
    function testPreflightRefusesATargetWithoutCode() external {
        address undeployed = makeAddr("undeployed target");
        for (uint256 i = 0; i < 4; i++) {
            BeaconRepoint memory beaconRepoint = repoint();
            beaconRepoint.moves[i].to = undeployed;
            vm.expectRevert(
                abi.encodeWithSelector(
                    ImplementationNotDeployed.selector, undeployed, beaconRepoint.moves[i].toCodehash, bytes32(0)
                )
            );
            harness.callAssertPreflight(beaconRepoint, address(timelock));
        }
    }

    /// Every target is checked to carry its pinned code, not just any code.
    function testPreflightRefusesATargetWithOtherCode() external {
        for (uint256 i = 0; i < 4; i++) {
            uint256 snapshot = vm.snapshotState();
            BeaconRepoint memory beaconRepoint = repoint();
            vm.etch(tos[i], hex"00");
            vm.expectRevert(
                abi.encodeWithSelector(
                    ImplementationNotDeployed.selector, tos[i], beaconRepoint.moves[i].toCodehash, keccak256(hex"00")
                )
            );
            harness.callAssertPreflight(beaconRepoint, address(timelock));
            vm.revertToState(snapshot);
        }
    }

    /// Every required account is checked to carry its pinned code.
    function testPreflightRefusesMissingRequiredCode() external {
        address undeployed = makeAddr("undeployed required");
        for (uint256 i = 0; i < 2; i++) {
            BeaconRepoint memory beaconRepoint = repoint();
            beaconRepoint.requiredCode[i].account = undeployed;
            vm.expectRevert(
                abi.encodeWithSelector(
                    ImplementationNotDeployed.selector, undeployed, beaconRepoint.requiredCode[i].codehash, bytes32(0)
                )
            );
            harness.callAssertPreflight(beaconRepoint, address(timelock));
        }
        for (uint256 i = 0; i < 2; i++) {
            uint256 snapshot = vm.snapshotState();
            BeaconRepoint memory beaconRepoint = repoint();
            vm.etch(required[i], hex"00");
            vm.expectRevert(
                abi.encodeWithSelector(
                    ImplementationNotDeployed.selector,
                    required[i],
                    beaconRepoint.requiredCode[i].codehash,
                    keccak256(hex"00")
                )
            );
            harness.callAssertPreflight(beaconRepoint, address(timelock));
            vm.revertToState(snapshot);
        }
    }

    /// Every beacon is checked not to serve its target already.
    function testPreflightRefusesABeaconAlreadyOnItsTarget() external {
        for (uint256 i = 0; i < 4; i++) {
            uint256 snapshot = vm.snapshotState();
            vm.prank(address(timelock));
            UpgradeableBeacon(beacons[i]).upgradeTo(tos[i]);
            vm.expectRevert(abi.encodeWithSelector(BeaconAlreadyUpgraded.selector, beacons[i]));
            harness.callAssertPreflight(repoint(), address(timelock));
            vm.revertToState(snapshot);
        }
    }

    /// The operation is refused once scheduled, pending and ready alike.
    function testPreflightRefusesAScheduledRepoint() external {
        BeaconRepoint memory beaconRepoint = repoint();
        bytes32 id = LibBeaconUpgrade.operationId(beaconRepoint, address(timelock));
        schedule(beaconRepoint);
        vm.expectRevert(abi.encodeWithSelector(OperationAlreadyScheduled.selector, id));
        harness.callAssertPreflight(beaconRepoint, address(timelock));

        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        assertTrue(timelock.isOperationReady(id), "ready");
        vm.expectRevert(abi.encodeWithSelector(OperationAlreadyScheduled.selector, id));
        harness.callAssertPreflight(beaconRepoint, address(timelock));
    }

    /// The same moves under another salt are another operation, so one being
    /// scheduled does not refuse the other.
    function testPreflightPassesTheSameMovesUnderAnotherSalt() external {
        schedule(repoint());
        BeaconRepoint memory other = repoint();
        other.salt = keccak256("test.local-beacon-repoint.other");
        harness.callAssertPreflight(other, address(timelock));
    }
}
