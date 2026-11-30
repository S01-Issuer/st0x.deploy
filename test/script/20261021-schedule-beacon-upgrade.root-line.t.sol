// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibRainDeploy} from "rain-deploy-0.1.38/src/lib/LibRainDeploy.sol";

import {ScheduleBeaconUpgradeHarness} from "./ScheduleBeaconUpgradeHarness.sol";
import {BeaconUpgradeFixture} from "./BeaconUpgradeFixture.sol";
import {LibTestPreBackfillFork} from "../lib/LibTestPreBackfillFork.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {IRecordScriptHooks} from "../lib/RootLineRecordScriptTest.sol";
import {RootLineBatchRecordScriptTest} from "../lib/RootLineBatchRecordScriptTest.sol";
import {LibStoxMigrations, UnexpectedMigrationLine} from "../../src/lib/LibStoxMigrations.sol";
import {LibBeaconUpgrade} from "../../src/lib/LibBeaconUpgrade.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";

/// @title ScheduleBeaconUpgradeRootLineTest
/// @notice The beacon schedule on Base, from the line at the Safe-owned Base
/// vault handover with the implementations planted.
contract ScheduleBeaconUpgradeRootLineTest is BeaconUpgradeFixture, RootLineBatchRecordScriptTest {
    uint256 internal sBeforeOnto;

    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new ScheduleBeaconUpgradeHarness("root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.SCHEDULE_BEACON_UPGRADE;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.HAND_SAFE_OWNED_BASE_VAULTS_TO_TIMELOCK;
    }

    /// @dev On 0G the beacon upgrade lands after the orchestrator config bind.
    function declaredOntoOn(uint256 chainId) internal pure override returns (bytes32) {
        return chainId == LibSafeInvariants.ZEROG_CHAIN_ID ? LibStoxMigrations.BIND_ORCHESTRATOR_CONFIG : declaredOnto();
    }

    function landBeforeSchedule() internal override {
        LibTestPreBackfillFork.select(vm, LibRainDeploy.BASE);
        plantImplementations();
        sBeforeOnto = vm.snapshotState();
        advanceRootLineToBeaconSchedule();
    }

    function batch() internal view override returns (address[] memory, uint256[] memory, bytes[] memory) {
        return LibBeaconUpgrade.beaconBatch(block.chainid);
    }

    function scheduleCalldata() internal view override returns (bytes memory) {
        return LibBeaconUpgrade.scheduleBeaconCalldata(block.chainid);
    }

    function operationId() internal view override returns (bytes32) {
        return LibBeaconUpgrade.beaconOperationId(timelock(), block.chainid);
    }

    function executePredecessors() internal override {}

    function executeBatch() internal override {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = batch();
        vm.prank(rolelessExecutor());
        controller().executeBatch(targets, values, payloads, bytes32(0), LibBeaconUpgrade.BEACON_SALT);
    }

    function testPreflightRefusesTheLineBeforeItsOnto() external {
        assertTrue(vm.revertToState(sBeforeOnto), "snapshot before the onto");
        bytes32 lineHead = LibStoxMigrations.head();
        assertTrue(lineHead != declaredOnto(), "line before the onto");
        LibTestRootLine.approve(vm, timelock());
        ScheduleBeaconUpgradeHarness beacons = new ScheduleBeaconUpgradeHarness("before-onto");
        vm.expectRevert(abi.encodeWithSelector(UnexpectedMigrationLine.selector, lineHead));
        beacons.callPreflight();
    }

    function testPreflightRefusesALineMovedPastItsOnto(bytes32 next) external {
        assumeForeign(next);
        sScript.callPreflight();
        LibTestRootLine.write(vm, safeAddress(), next, declaredOnto());
        vm.expectRevert(abi.encodeWithSelector(UnexpectedMigrationLine.selector, next));
        sScript.callPreflight();
    }

    function testPreflightRefusesTheLineAtItsOwnRecord() external {
        sScript.callPreflight();
        LibTestRootLine.write(vm, timelock(), declaredId(), declaredOnto());
        vm.expectRevert(abi.encodeWithSelector(UnexpectedMigrationLine.selector, declaredId()));
        sScript.callPreflight();
    }
}
