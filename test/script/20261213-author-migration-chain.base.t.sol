// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibRainDeploy} from "rain-deploy-0.1.58/src/lib/LibRainDeploy.sol";

import {ChainLink} from "../../script/20261213-author-migration-chain.s.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {RevokePending} from "../../src/lib/LibTimelockRoleRevoke.sol";
import {MigrationChainTest} from "../abstract/MigrationChainTest.sol";
import {AuthorMigrationChainHarness} from "./AuthorMigrationChainHarness.sol";

/// @title AuthorMigrationChainBaseTest
/// @notice The migration chain on live Base with the tQSEP bundle still pending at Safe nonce 711: the tQSEP bundle
/// and the 0G roles' record, each equal to its script's own run once the one before it has executed; and the full
/// chain stopping at the service signer revoke's execute, whose delay starts inside the chain.
contract AuthorMigrationChainBaseTest is MigrationChainTest {
    /// Base with the line at the 0G orchestrator roles' schedule and the tQSEP bundle at Safe nonce 711.
    uint256 internal constant QSEP_PENDING_BLOCK = 69948000;

    string internal constant QSEP = "20261111-qsep-set-fleet-authoriser";
    string internal constant EXECUTE_ROLES = "20261123-execute-zerog-orchestrator-roles";
    string internal constant EXECUTE_REVOKE = "20261109-execute-revoke-service-signer-deposit-withdraw";

    function setUp() external {
        vm.createSelectFork(LibRainDeploy.BASE, QSEP_PENDING_BLOCK);
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES, "line at the schedule");
        assertEq(chainSafe().nonce(), 711, "Safe at nonce 711");
    }

    /// The tQSEP bundle at 711 and the 0G roles' record at 712, each the single run's hash and artifact.
    function testChainsTwoPendingMigrationsAsTheSingleRunsWould() external {
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("base-two");
        uint256 start = vm.snapshotState();
        ChainLink[] memory links = chain.runThrough(EXECUTE_ROLES);
        assertEq(links.length, 2, "two links");
        assertEq(links[0].script, QSEP, "tQSEP first");
        assertFalse(links[0].recordOnly, "tQSEP acts on Base");
        assertEq(links[1].script, EXECUTE_ROLES, "the 0G roles' record second");
        assertTrue(links[1].recordOnly, "the record alone off 0G");
        assertConsecutiveNonces(links, 711);

        assertTrue(vm.revertToState(start), "rewound to the start");
        bytes32[] memory verified = chain.verify(chain.callSummaryPath());
        assertEq(verified[0], links[0].safeTxHash, "verified tQSEP");
        assertEq(verified[1], links[1].safeTxHash, "verified record");

        assertTrue(vm.revertToStateAndDelete(start), "rewound to the start");
        assertEachIsTheSingleRun(chain, links);
    }

    /// The full chain authors through the revoke's schedule at 720, then stops at its execute.
    function testStopsAtTheRevokeExecute() external {
        AuthorMigrationChainHarness chain = new AuthorMigrationChainHarness("base-full");
        ChainLink[] memory links = chain.run();
        assertEq(links.length, 10, "tQSEP through the revoke's schedule");
        assertConsecutiveNonces(links, 711);
        assertEq(links[9].script, "20261109-schedule-revoke-service-signer-deposit-withdraw", "the schedule last");
        string memory summary = vm.readFile(chain.callSummaryPath());
        assertEq(vm.parseJsonString(summary, ".stoppedAt"), EXECUTE_REVOKE, "stopped at the execute");
        assertEq(bytes4(vm.parseJsonBytes(summary, ".stopReason")), RevokePending.selector, "the operation pending");
    }
}
