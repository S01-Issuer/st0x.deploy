// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {MIGRATION_HEAD_GENESIS} from "rain-deploy-0.1.56/src/interface/IMigrationRegistryV5.sol";
import {SupportedNetwork} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";

import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";

/// @title BuildMigrationsDeclaredTest
/// @notice Every migration the scripts declare, read from `migrations.json`
/// (git-clean regenerates it from `script/` and fails on any drift).
contract BuildMigrationsDeclaredTest is Test {
    string internal constant MANIFEST = "migrations.json";

    function networks() internal pure returns (SupportedNetwork[] memory) {
        return LibStoxMigrations.lineNetworks();
    }

    function index(string memory at, uint256 i) internal pure returns (string memory) {
        return string.concat(at, "[", vm.toString(i), "]");
    }

    function row(uint256 i) internal pure returns (string memory) {
        return index(".migrations", i);
    }

    function chain(uint256 i, uint256 chainId) internal pure returns (string memory) {
        return string.concat(row(i), ".chains.", vm.toString(chainId));
    }

    function idOf(string memory json, uint256 i) internal pure returns (bytes32) {
        return vm.parseJsonBytes32(json, string.concat(row(i), ".id"));
    }

    function ontoOf(string memory json, uint256 i, uint256 chainId) internal pure returns (bytes32) {
        return vm.parseJsonBytes32(json, string.concat(chain(i, chainId), ".onto"));
    }

    function executedAtOf(string memory json, uint256 i, uint256 chainId) internal pure returns (uint256) {
        return vm.parseJsonUint(json, string.concat(chain(i, chainId), ".executedAt"));
    }

    function manifest() internal view returns (string memory, uint256) {
        string memory json = vm.readFile(MANIFEST);
        uint256 rows = 0;
        while (vm.keyExistsJson(json, row(rows))) rows++;
        assertGt(rows, 0);
        return (json, rows);
    }

    /// @dev Each chain's rows in line order, walked from genesis; fails unless
    /// every row is on the one line.
    function line(string memory json, uint256 rows, uint256 chainId) internal pure returns (uint256[] memory) {
        uint256[] memory order = new uint256[](rows);
        bool[] memory seen = new bool[](rows);
        bytes32 head = MIGRATION_HEAD_GENESIS;
        for (uint256 step = 0; step < rows; step++) {
            uint256 found = type(uint256).max;
            for (uint256 i = 0; i < rows; i++) {
                if (ontoOf(json, i, chainId) != head) continue;
                assertEq(found, type(uint256).max, chain(i, chainId));
                found = i;
            }
            assertNotEq(found, type(uint256).max, string.concat(vm.toString(chainId), ": line ends early"));
            assertFalse(seen[found], chain(found, chainId));
            seen[found] = true;
            order[step] = found;
            head = idOf(json, found);
        }
        return order;
    }

    function testTheManifestIsTheRootLine() external view {
        (string memory json,) = manifest();
        assertEq(vm.parseJsonUint(json, ".version"), 2);
        assertEq(vm.parseJsonBytes32(json, ".genesis"), MIGRATION_HEAD_GENESIS);
        assertEq(vm.parseJsonAddress(json, ".writer"), LibRegistryAuthority.ROOT_AUTHORITY);
        assertEq(vm.parseJsonBytes32(json, ".namespace"), LibStoxMigrations.NAMESPACE);
    }

    function testEveryRowIsAScriptKeyedByItsPath() external view {
        (string memory json, uint256 rows) = manifest();
        for (uint256 i = 0; i < rows; i++) {
            string memory script = vm.parseJsonString(json, string.concat(row(i), ".script"));
            assertTrue(vm.exists(script), script);
            assertEq(idOf(json, i), keccak256(bytes(script)), script);
        }
    }

    function testTheNetworksAreEveryChainWithALine() external view {
        (string memory json,) = manifest();
        SupportedNetwork[] memory nets = networks();
        assertEq(vm.parseJsonKeys(json, ".networks").length, nets.length);
        for (uint256 n = 0; n < nets.length; n++) {
            string memory at = string.concat(".networks.", vm.toString(nets[n].chainId));
            assertEq(vm.parseJsonString(json, string.concat(at, ".network")), nets[n].name, at);
        }
    }

    function testEveryRowIsDeclaredOnEveryChainWithALine() external view {
        (string memory json, uint256 rows) = manifest();
        SupportedNetwork[] memory nets = networks();
        for (uint256 i = 0; i < rows; i++) {
            assertEq(vm.parseJsonKeys(json, string.concat(row(i), ".chains")).length, nets.length, row(i));
            for (uint256 n = 0; n < nets.length; n++) {
                assertTrue(vm.keyExistsJson(json, chain(i, nets[n].chainId)), chain(i, nets[n].chainId));
            }
        }
    }

    function testEachChainIsOneLineFromGenesis() external view {
        (string memory json, uint256 rows) = manifest();
        SupportedNetwork[] memory nets = networks();
        for (uint256 n = 0; n < nets.length; n++) {
            line(json, rows, nets[n].chainId);
        }
    }

    /// @notice The registry refuses a history moment before its head's, and a
    /// record written now is after every pinned moment, so on each chain's line
    /// every history row precedes every record and the moments never fall.
    function testHistoryPrecedesEveryRecordAndMomentsNeverFall() external view {
        (string memory json, uint256 rows) = manifest();
        SupportedNetwork[] memory nets = networks();
        for (uint256 n = 0; n < nets.length; n++) {
            uint256 chainId = nets[n].chainId;
            uint256[] memory order = line(json, rows, chainId);
            bool recorded = false;
            uint256 last = 0;
            for (uint256 step = 0; step < order.length; step++) {
                uint256 moment = executedAtOf(json, order[step], chainId);
                string memory at = chain(order[step], chainId);
                if (moment == 0) {
                    recorded = true;
                    continue;
                }
                assertFalse(recorded, at);
                assertGe(moment, last, at);
                last = moment;
            }
        }
    }

    /// @dev The manifest row of `id`.
    function rowOf(string memory json, uint256 rows, bytes32 id) internal pure returns (uint256) {
        for (uint256 i = 0; i < rows; i++) {
            if (idOf(json, i) == id) return i;
        }
        revert("no row");
    }

    /// @notice The 0G token creation is recorded right after the backfill on
    /// every chain, the 0G orchestrator roles' schedule follows it, the tQSEP
    /// record follows that, then the 0G orchestrator roles' execution, then the
    /// beacon initial owner bind. The beacon upgrade's schedule follows the 0G
    /// tANT and tZSTK creation and its execution follows the schedule; the
    /// service-signer revoke's schedule follows the beacon upgrade's execution,
    /// and its execution follows the schedule.
    function testEveryChainRecordsTheTokenCreationRightAfterTheBackfill() external view {
        (string memory json, uint256 rows) = manifest();
        uint256 creation = rowOf(json, rows, LibStoxMigrations.CREATE_ZEROG_TOKENS);
        uint256 schedule = rowOf(json, rows, LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES);
        uint256 qsep = rowOf(json, rows, LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER);
        uint256 execution = rowOf(json, rows, LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES);
        uint256 bind = rowOf(json, rows, LibStoxMigrations.BIND_BEACON_INITIAL_OWNER);
        uint256 beaconSchedule = rowOf(json, rows, LibStoxMigrations.SCHEDULE_BEACON_UPGRADE);
        uint256 beaconExecution = rowOf(json, rows, LibStoxMigrations.EXECUTE_BEACON_UPGRADE);
        uint256 revokeSchedule = rowOf(json, rows, LibStoxMigrations.SCHEDULE_REVOKE_SERVICE_SIGNER);
        uint256 revokeExecution = rowOf(json, rows, LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER);
        SupportedNetwork[] memory nets = networks();
        for (uint256 n = 0; n < nets.length; n++) {
            uint256 chainId = nets[n].chainId;
            assertEq(
                ontoOf(json, creation, chainId),
                LibStoxMigrations.BACKFILL_MIGRATION_REGISTRY_V5,
                chain(creation, chainId)
            );
            assertEq(executedAtOf(json, creation, chainId), 0, chain(creation, chainId));
            assertEq(ontoOf(json, schedule, chainId), LibStoxMigrations.CREATE_ZEROG_TOKENS, chain(schedule, chainId));
            assertEq(executedAtOf(json, schedule, chainId), 0, chain(schedule, chainId));
            assertEq(
                ontoOf(json, qsep, chainId), LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES, chain(qsep, chainId)
            );
            assertEq(executedAtOf(json, qsep, chainId), 0, chain(qsep, chainId));
            assertEq(
                ontoOf(json, execution, chainId), LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER, chain(execution, chainId)
            );
            assertEq(executedAtOf(json, execution, chainId), 0, chain(execution, chainId));
            assertEq(
                ontoOf(json, bind, chainId), LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES, chain(bind, chainId)
            );
            assertEq(
                ontoOf(json, beaconSchedule, chainId),
                LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK,
                chain(beaconSchedule, chainId)
            );
            assertEq(executedAtOf(json, beaconSchedule, chainId), 0, chain(beaconSchedule, chainId));
            assertEq(
                ontoOf(json, beaconExecution, chainId),
                LibStoxMigrations.SCHEDULE_BEACON_UPGRADE,
                chain(beaconExecution, chainId)
            );
            assertEq(executedAtOf(json, beaconExecution, chainId), 0, chain(beaconExecution, chainId));
            assertEq(
                ontoOf(json, revokeSchedule, chainId),
                LibStoxMigrations.EXECUTE_BEACON_UPGRADE,
                chain(revokeSchedule, chainId)
            );
            assertEq(executedAtOf(json, revokeSchedule, chainId), 0, chain(revokeSchedule, chainId));
            assertEq(
                ontoOf(json, revokeExecution, chainId),
                LibStoxMigrations.SCHEDULE_REVOKE_SERVICE_SIGNER,
                chain(revokeExecution, chainId)
            );
            assertEq(executedAtOf(json, revokeExecution, chainId), 0, chain(revokeExecution, chainId));
        }
    }

    /// @notice 0G's line holds every record, each record-only, in the order
    /// of every other chain off Base: 0G ran none of the history.
    function testZerogsLineIsTheOffBaseLineRecordOnly() external view {
        (string memory json, uint256 rows) = manifest();
        uint256 zerog = LibSafeInvariants.ZEROG_CHAIN_ID;
        uint256 ethereum = LibSafeInvariants.ETHEREUM_CHAIN_ID;
        for (uint256 i = 0; i < rows; i++) {
            assertEq(ontoOf(json, i, zerog), ontoOf(json, i, ethereum), chain(i, zerog));
            assertEq(executedAtOf(json, i, zerog), 0, chain(i, zerog));
        }
    }

    /// @notice The service-signer revoke stays last on the line until it
    /// executes, as it waits for the dividend bot: no migration is declared
    /// onto its execution, so a new migration is inserted before the first
    /// unrecorded migration of the revoke pair, under the CLAUDE.md insert
    /// rule. `executedAt` stays 0 after the record lands, so this test does
    /// not expire: once that rule forbids an insert before the revoke's
    /// execution, the PR that declares the next migration onto it deletes this
    /// test.
    function testNothingFollowsTheServiceSignerRevoke() external view {
        (string memory json, uint256 rows) = manifest();
        SupportedNetwork[] memory nets = networks();
        for (uint256 i = 0; i < rows; i++) {
            for (uint256 n = 0; n < nets.length; n++) {
                assertNotEq(
                    ontoOf(json, i, nets[n].chainId),
                    LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER,
                    string.concat(
                        chain(i, nets[n].chainId),
                        ": insert a new migration before the first unrecorded migration of the service-signer revoke;",
                        " once the insert rule forbids that, declare onto the revoke and delete this test"
                    )
                );
            }
        }
    }
}
