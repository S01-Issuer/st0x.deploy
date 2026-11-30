// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {IBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/IBeacon.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";

import {bindBeaconInitialOwnerDeclaration} from "../../script/20261022-bind-beacon-initial-owner.s.sol";
import {orchestratorAdminToTimelockDeclaration} from "../../script/20261006-orchestrator-admin-to-timelock.s.sol";
import {
    handSafeOwnedBaseVaultsToTimelockDeclaration
} from "../../script/20261103-hand-safe-owned-base-vaults-to-timelock.s.sol";
import {executeBeaconUpgradeDeclaration} from "../../script/20261021-execute-beacon-upgrade.s.sol";
import {scheduleBeaconUpgradeDeclaration} from "../../script/20261021-schedule-beacon-upgrade.s.sol";
import {
    scheduleRevokeServiceSignerDeclaration
} from "../../script/20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol";
import {
    executeRevokeServiceSignerDeclaration
} from "../../script/20261109-execute-revoke-service-signer-deposit-withdraw.s.sol";
import {qsepSetFleetAuthoriserDeclaration} from "../../script/20261111-qsep-set-fleet-authoriser.s.sol";
import {bindOrchestratorConfigDeclaration} from "../../script/20261113-bind-orchestrator-config.s.sol";
import {scheduleZerogOrchestratorRolesDeclaration} from "../../script/20261123-schedule-zerog-orchestrator-roles.s.sol";
import {executeZerogOrchestratorRolesDeclaration} from "../../script/20261123-execute-zerog-orchestrator-roles.s.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibBeaconInvariants} from "../../src/lib/LibBeaconInvariants.sol";
import {LibOrchestratorInvariants} from "../../src/lib/LibOrchestratorInvariants.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibServiceSignerRevoke} from "../../src/lib/LibServiceSignerRevoke.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibTokenInvariants} from "../../src/lib/LibTokenInvariants.sol";
import {LibBeaconUpgrade} from "../../src/lib/LibBeaconUpgrade.sol";
import {LibZerogOrchestratorRoles} from "../../src/lib/LibZerogOrchestratorRoles.sol";
import {ZerogRootLineFixture} from "./ZerogRootLineFixture.sol";

/// @title ZerogRootLineTest
/// @notice 0G's root line past the token creation: the fixture's line is the declared one, and the whole line walks
/// through the orchestrator roles, every other 0G arm as the record alone, then the beacon upgrade, changing nothing
/// the roles batch and the beacon upgrade do not.
contract ZerogRootLineTest is ZerogRootLineFixture {
    function setUp() public {
        forkZerogAtTheTokenRecord();
    }

    function declarations() internal view returns (ScriptDeclaration[11] memory) {
        return [
            scheduleZerogOrchestratorRolesDeclaration(),
            executeZerogOrchestratorRolesDeclaration(),
            bindBeaconInitialOwnerDeclaration(),
            orchestratorAdminToTimelockDeclaration(),
            handSafeOwnedBaseVaultsToTimelockDeclaration(),
            scheduleRevokeServiceSignerDeclaration(block.chainid),
            executeRevokeServiceSignerDeclaration(),
            qsepSetFleetAuthoriserDeclaration(),
            bindOrchestratorConfigDeclaration(),
            scheduleBeaconUpgradeDeclaration(block.chainid),
            executeBeaconUpgradeDeclaration()
        ];
    }

    /// `migrations.json` holds every script's declaration, so a migration declared later onto 0G's line, with no 0G
    /// landing here, shows up in it.
    function testZerogLineIsTheManifestsLineAfterTheTokenCreation() external view {
        string memory json = vm.readFile("migrations.json");
        string memory chain = string.concat(".chains.", vm.toString(LibSafeInvariants.ZEROG_CHAIN_ID), ".onto");
        uint256 rows = 0;
        while (vm.keyExistsJson(json, string.concat(".migrations[", vm.toString(rows), "]"))) rows++;
        bytes32[11] memory line = zerogLine();
        bytes32 onto = LibStoxMigrations.CREATE_ZEROG_TOKENS;
        for (uint256 i = 0; i <= line.length; i++) {
            bytes32 next = bytes32(0);
            for (uint256 r = 0; r < rows; r++) {
                string memory at = string.concat(".migrations[", vm.toString(r), "]");
                if (vm.parseJsonBytes32(json, string.concat(at, chain)) == onto) {
                    assertEq(next, bytes32(0), "one migration per onto");
                    next = vm.parseJsonBytes32(json, string.concat(at, ".id"));
                }
            }
            if (i == line.length) {
                assertEq(next, bytes32(0), "nothing after the line's end");
            } else {
                assertEq(next, line[i], "line order");
                onto = next;
            }
        }
    }

    function testZerogLineIsTheDeclaredLine() external view {
        bytes32[11] memory line = zerogLine();
        ScriptDeclaration[11] memory declared = declarations();
        bytes32 onto = LibStoxMigrations.CREATE_ZEROG_TOKENS;
        for (uint256 i = 0; i < line.length; i++) {
            assertEq(declared[i].id, line[i], "id");
            assertEq(declared[i].onto, onto, "onto");
            assertFalse(declared[i].history, "history");
            onto = line[i];
        }
    }

    /// The orchestrator roles land as the signers and a stranger land them, every other later 0G arm as the record
    /// alone, then the beacon upgrade as the Safe and a roleless key land it, one Safe transaction each, and nothing else
    /// changes: the authoriser grants and the orchestrator roles as the batch leaves them, the beacons on the upgrade's
    /// implementations, the vault owners and the unbound config names.
    function testZerogLineWalksPastTheTokenCreation() external {
        Safe safe = zerogSafe();
        uint256 nonce = safe.nonce();
        landZerogLineThrough(LibStoxMigrations.EXECUTE_BEACON_UPGRADE);

        bytes32[11] memory line = zerogLine();
        uint256 recordedAt = block.timestamp;
        for (uint256 i = line.length; i > 0; i--) {
            assertEq(LibStoxMigrations.applied(line[i - 1]), recordedAt, "recorded");
            // An executed batch is recorded after the delay its schedule waited out.
            if (
                line[i - 1] == LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES
                    || line[i - 1] == LibStoxMigrations.SCHEDULE_BEACON_UPGRADE
            ) recordedAt -= LibTimelockInvariants.TIMELOCK_MIN_DELAY;
        }
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.EXECUTE_BEACON_UPGRADE, "line at its end");
        assertEq(safe.nonce(), nonce + line.length, "one Safe transaction per 0G arm");

        assertEq(
            IBeacon(LibBeaconUpgrade.receiptVaultBeacon(block.chainid)).implementation(),
            LibBeaconUpgrade.RECEIPT_VAULT_IMPLEMENTATION,
            "vault beacon on the upgrade's implementation"
        );
        assertEq(
            IBeacon(LibBeaconUpgrade.wrappedTokenVaultBeacon(block.chainid)).implementation(),
            LibBeaconUpgrade.WRAPPED_TOKEN_VAULT_IMPLEMENTATION,
            "wrapper beacon on the upgrade's implementation"
        );

        address us = LibAuthoriserInvariants.authoriserForChainId(block.chainid);
        LibAuthoriserInvariants.assertExpectedGrants(us, address(safe), zerogTimelock());
        LibServiceSignerRevoke.assertRevoked(us);
        LibAuthoriserInvariants.assertExpectedEuGrants(
            LibAuthoriserInvariants.euAuthoriserForChainId(block.chainid),
            zerogTimelock(),
            LibAuthoriserInvariants.GRANTEE_EU_MINTER
        );
        LibBeaconInvariants.assertProdBeaconsOwnedBy(block.chainid, zerogTimelock());
        LibTokenInvariants.assertUniformOwnership(LibTokenInvariants.productionTokensZerog(), zerogTimelock());
        assertFalse(rootBound(LibStoxConfig.BEACON_INITIAL_OWNER_NAME), "beacon initial owner unbound");
        assertFalse(rootBound(LibStoxConfig.ORCHESTRATOR_BEACON_NAME), "orchestrator beacon unbound");
        assertFalse(rootBound(LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME), "orchestrator initial admin unbound");
        LibOrchestratorInvariants.assertBeaconSet();
        LibOrchestratorInvariants.assertInstance();
        LibOrchestratorInvariants.assertExpectedGrants(address(safe), zerogTimelock());
        LibZerogOrchestratorRoles.assertGranted();
        assertFalse(
            IAccessControl(LibOrchestratorInvariants.ST0X_ORCHESTRATOR_INSTANCE).hasRole(bytes32(0), address(safe)),
            "the Safe is not the orchestrator's admin"
        );
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe);
    }
}
