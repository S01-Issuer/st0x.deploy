// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IConfigRegistryV5} from "rain-deploy-0.1.61/src/interface/IConfigRegistryV5.sol";
import {LibConfigRegistryDeploy} from "rain-deploy-0.1.61/src/generated/LibConfigRegistryDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.61/src/lib/LibRegistryAuthority.sol";
import {LibSafeFork} from "rain-deploy-0.1.61/src/lib/LibSafeFork.sol";
import {BYTECODE_HASH as CONFIG_REGISTRY_CODEHASH} from "rain-deploy-0.1.61/src/generated/0_1_56/ConfigRegistry.sol";

import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {ExecuteBeaconUpgrade} from "../../script/20261021-execute-beacon-upgrade.s.sol";
import {
    BEACON_UPGRADE_FACET,
    BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION,
    BEACON_UPGRADE_WRAPPED_TOKEN_VAULT_IMPLEMENTATION
} from "../../script/20261021-schedule-beacon-upgrade.s.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {ExecuteBeaconUpgradeHarness} from "./ExecuteBeaconUpgradeHarness.sol";
import {ScheduleBeaconUpgradeHarness} from "./ScheduleBeaconUpgradeHarness.sol";
import {IRecordScriptHooks} from "../lib/RootLineRecordScriptTest.sol";
import {LibTestConfigRegistryDelegates} from "../lib/LibTestConfigRegistryDelegates.sol";
import {BindAuthoriserInitialAdminHarness} from "./BindAuthoriserInitialAdminHarness.sol";
import {BindBeaconInitialOwnerHarness} from "./BindBeaconInitialOwnerHarness.sol";
import {BindOrchestratorConfigHarness} from "./BindOrchestratorConfigHarness.sol";
import {CreateZerogAntZerostackHarness} from "./CreateZerogAntZerostackHarness.sol";
import {ExecuteRevokeServiceSignerDepositWithdrawHarness} from "./ExecuteRevokeServiceSignerDepositWithdrawHarness.sol";
import {ExecuteZerogOrchestratorRolesHarness} from "./ExecuteZerogOrchestratorRolesHarness.sol";
import {FillZerogTokenSlotsHarness} from "./FillZerogTokenSlotsHarness.sol";
import {HandSafeOwnedBaseVaultsToTimelockHarness} from "./HandSafeOwnedBaseVaultsToTimelockHarness.sol";
import {OrchestratorAdminToTimelockHarness} from "./OrchestratorAdminToTimelockHarness.sol";
import {QsepSetFleetAuthoriserHarness} from "./QsepSetFleetAuthoriserHarness.sol";
import {
    ScheduleRevokeServiceSignerDepositWithdrawHarness
} from "./ScheduleRevokeServiceSignerDepositWithdrawHarness.sol";
import {ZerogOrchestratorRolesFixture} from "./ZerogOrchestratorRolesFixture.sol";

/// @title ZerogRootLineFixture
/// @notice Live 0G at the token creation's record, then the root line walked past it: the 0G orchestrator roles
/// scheduled as the signers will, the tQSEP record, the roles executed after the delay and recorded, then each later
/// migration through its own 0G bundle. Each bind binds its names as the root's approved delegate: the beacon initial
/// owner, the orchestrator initial admin and the authoriser initial admin to 0G's timelock, and the orchestrator beacon
/// name to 0G's live orchestrator beacon. The token slot fill creates its two placeholders, then tANT and tZSTK follow.
/// The beacon upgrade schedules, executes and records as on every other chain. Every other later migration's 0G bundle
/// is the record alone.
abstract contract ZerogRootLineFixture is ZerogOrchestratorRolesFixture {
    IConfigRegistryV5 internal constant CONFIG_REGISTRY =
        IConfigRegistryV5(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);

    /// @notice The migrations after the 0G token creation, in line order.
    function zerogLine() internal pure returns (bytes32[14] memory) {
        return [
            LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES,
            LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER,
            LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES,
            LibStoxMigrations.BIND_BEACON_INITIAL_OWNER,
            LibStoxMigrations.ORCHESTRATOR_ADMIN_TO_TIMELOCK,
            LibStoxMigrations.HAND_SAFE_OWNED_BASE_VAULTS_TO_TIMELOCK,
            LibStoxMigrations.BIND_ORCHESTRATOR_CONFIG,
            LibStoxMigrations.BIND_AUTHORISER_INITIAL_ADMIN,
            LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS,
            LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK,
            LibStoxMigrations.SCHEDULE_BEACON_UPGRADE,
            LibStoxMigrations.EXECUTE_BEACON_UPGRADE,
            LibStoxMigrations.SCHEDULE_REVOKE_SERVICE_SIGNER,
            LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER
        ];
    }

    /// @notice From a line at or past the token creation, lands each migration after its head through `target`.
    function landZerogLineThrough(bytes32 target) internal {
        bytes32[14] memory line = zerogLine();
        bytes32 onto = LibStoxMigrations.CREATE_ZEROG_TOKENS;
        for (uint256 i = 0; i < line.length; i++) {
            if (LibStoxMigrations.applied(line[i]) == 0) landZerogMigration(line[i], onto);
            if (line[i] == target) {
                assertEq(LibStoxMigrations.head(), target, "line at the target");
                return;
            }
            onto = line[i];
        }
        revert("target is not on 0G's line after the token creation");
    }

    /// @notice From a line at or past the token creation, lands each migration after its head up to the one before
    /// `next`.
    function landZerogLineBefore(bytes32 next) internal {
        bytes32[14] memory line = zerogLine();
        if (line[0] == next) return;
        for (uint256 i = 1; i < line.length; i++) {
            if (line[i] == next) {
                landZerogLineThrough(line[i - 1]);
                return;
            }
        }
        revert("next is not on 0G's line after the token creation");
    }

    /// @notice Lands `migration` onto `onto` on 0G: the orchestrator roles as the signers and a stranger land them,
    /// each bind as the Safe lands it once the root approves it, the token slot fill and tANT and tZSTK through the
    /// Safe, the beacon upgrade as on every other chain, and any other migration's 0G bundle as the record alone.
    function landZerogMigration(bytes32 migration, bytes32 onto) internal {
        assertEq(LibStoxMigrations.head(), onto, "line at the onto");
        if (migration == LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES) {
            scheduleAsSigners();
        } else if (migration == LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES) {
            executeAfterTheDelay();
            runRecordOnly(IRecordScriptHooks(address(new ExecuteZerogOrchestratorRolesHarness("zerog-line"))));
        } else if (migration == LibStoxMigrations.BIND_AUTHORISER_INITIAL_ADMIN) {
            runBind(IRecordScriptHooks(address(new BindAuthoriserInitialAdminHarness("zerog-line"))));
        } else if (migration == LibStoxMigrations.BIND_BEACON_INITIAL_OWNER) {
            runBind(IRecordScriptHooks(address(new BindBeaconInitialOwnerHarness("zerog-line"))));
        } else if (migration == LibStoxMigrations.ORCHESTRATOR_ADMIN_TO_TIMELOCK) {
            runRecordOnly(IRecordScriptHooks(address(new OrchestratorAdminToTimelockHarness("zerog-line"))));
        } else if (migration == LibStoxMigrations.HAND_SAFE_OWNED_BASE_VAULTS_TO_TIMELOCK) {
            runRecordOnly(IRecordScriptHooks(address(new HandSafeOwnedBaseVaultsToTimelockHarness("zerog-line"))));
        } else if (migration == LibStoxMigrations.SCHEDULE_BEACON_UPGRADE) {
            landZerogBeaconUpgrade();
        } else if (migration == LibStoxMigrations.EXECUTE_BEACON_UPGRADE) {
            runRecordOnly(IRecordScriptHooks(address(new ExecuteBeaconUpgradeHarness("zerog-line"))));
        } else if (migration == LibStoxMigrations.SCHEDULE_REVOKE_SERVICE_SIGNER) {
            runRecordOnly(
                IRecordScriptHooks(address(new ScheduleRevokeServiceSignerDepositWithdrawHarness("zerog-line")))
            );
        } else if (migration == LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER) {
            runRecordOnly(
                IRecordScriptHooks(address(new ExecuteRevokeServiceSignerDepositWithdrawHarness("zerog-line")))
            );
        } else if (migration == LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER) {
            runRecordOnly(IRecordScriptHooks(address(new QsepSetFleetAuthoriserHarness("zerog-line"))));
        } else if (migration == LibStoxMigrations.BIND_ORCHESTRATOR_CONFIG) {
            runBind(IRecordScriptHooks(address(new BindOrchestratorConfigHarness("zerog-line"))));
        } else if (migration == LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS) {
            runBundle(IRecordScriptHooks(address(new FillZerogTokenSlotsHarness("zerog-line"))));
        } else if (migration == LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK) {
            runBundle(IRecordScriptHooks(address(new CreateZerogAntZerostackHarness("zerog-line"))));
        } else {
            revert("no 0G landing for the migration");
        }
        assertEq(LibStoxMigrations.head(), migration, "migration heads the line");
    }

    /// @notice The beacon upgrade on 0G, as on every other chain: the implementations planted at their pinned
    /// addresses, the schedule through the 0G Safe, then, past the delay, the batch executed by a roleless key,
    /// which upgrades the vault and wrapper beacons and writes the schedule record as 0G's timelock.
    function landZerogBeaconUpgrade() internal {
        deployCodeTo("src/concrete/StoxCorporateActionsFacet.sol:StoxCorporateActionsFacet", BEACON_UPGRADE_FACET);
        deployCodeTo("src/concrete/StoxReceiptVault.sol:StoxReceiptVault", BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION);
        deployCodeTo(
            "src/concrete/StoxWrappedTokenVault.sol:StoxWrappedTokenVault",
            BEACON_UPGRADE_WRAPPED_TOKEN_VAULT_IMPLEMENTATION
        );
        ScheduleBeaconUpgradeHarness schedule = new ScheduleBeaconUpgradeHarness("zerog-line");
        schedule.callPreflight();
        LibSafeFork.executeBundle(vm, zerogSafe(), schedule.callAuthorBundle());
        LibTestRootLine.approve(vm, zerogTimelock());
        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        new ExecuteBeaconUpgrade().execute();
    }

    /// @notice Pre-flight, the bundle through the 0G Safe, then the post-state, after checking the 0G bundle is the
    /// record alone.
    function runRecordOnly(IRecordScriptHooks script) internal {
        assertEq(script.callAuthorBundle().length, 1, "0G bundle is the record alone");
        runBundle(script);
    }

    /// @notice The root approves the 0G Safe as its delegate, then the bind lands as `runBundle` lands it.
    function runBind(IRecordScriptHooks script) internal {
        LibTestConfigRegistryDelegates.approveUnscoped(vm, address(zerogSafe()));
        runBundle(script);
    }

    /// @notice Pre-flight, the bundle through the 0G Safe, then the post-state.
    function runBundle(IRecordScriptHooks script) internal {
        script.callPreflight();
        LibSafeFork.executeBundle(vm, zerogSafe(), script.callAuthorBundle());
        script.callAssertPostState();
    }

    /// @notice The root binds `name` to `value` on 0G, as it could at any moment.
    function bindAsRoot(bytes32 name, address value) internal {
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        CONFIG_REGISTRY.registerV5(LibRegistryAuthority.ROOT_AUTHORITY, name, "address", abi.encode(value), "");
    }

    /// @notice Whether `name` is bound under the root authority in the ConfigRegistry.
    function rootBound(bytes32 name) internal view returns (bool) {
        assertEq(address(CONFIG_REGISTRY).codehash, CONFIG_REGISTRY_CODEHASH, "ConfigRegistry present");
        // slither-disable-next-line low-level-calls
        (bool ok,) = address(CONFIG_REGISTRY)
            .staticcall(abi.encodeCall(IConfigRegistryV5.getV5, (LibRegistryAuthority.ROOT_AUTHORITY, name)));
        return ok;
    }
}
