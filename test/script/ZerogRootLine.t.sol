// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {IBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/IBeacon.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";

import {executeBeaconUpgradeDeclaration} from "../../script/20261021-execute-beacon-upgrade.s.sol";
import {
    scheduleBeaconUpgradeDeclaration,
    BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION,
    BEACON_UPGRADE_WRAPPED_TOKEN_VAULT_IMPLEMENTATION
} from "../../script/20261021-schedule-beacon-upgrade.s.sol";
import {bindBeaconInitialOwnerDeclaration} from "../../script/20261022-bind-beacon-initial-owner.s.sol";
import {orchestratorAdminToTimelockDeclaration} from "../../script/20261006-orchestrator-admin-to-timelock.s.sol";
import {
    handSafeOwnedBaseVaultsToTimelockDeclaration
} from "../../script/20261103-hand-safe-owned-base-vaults-to-timelock.s.sol";
import {
    revokeServiceSignerRoles,
    scheduleRevokeServiceSignerDeclaration
} from "../../script/20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol";
import {
    executeRevokeServiceSignerDeclaration
} from "../../script/20261109-execute-revoke-service-signer-deposit-withdraw.s.sol";
import {qsepSetFleetAuthoriserDeclaration} from "../../script/20261111-qsep-set-fleet-authoriser.s.sol";
import {bindOrchestratorConfigDeclaration} from "../../script/20261113-bind-orchestrator-config.s.sol";
import {scheduleZerogOrchestratorRolesDeclaration} from "../../script/20261123-schedule-zerog-orchestrator-roles.s.sol";
import {executeZerogOrchestratorRolesDeclaration} from "../../script/20261123-execute-zerog-orchestrator-roles.s.sol";
import {bindAuthoriserInitialAdminDeclaration} from "../../script/20261130-bind-authoriser-initial-admin.s.sol";
import {fillZerogTokenSlotsDeclaration} from "../../script/20261207-fill-zerog-token-slots.s.sol";
import {
    createZerogAntZerostackDeclaration,
    zerogNewTokens,
    ZerogNewToken
} from "../../script/20261208-create-zerog-ant-zerostack.s.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibBeaconInvariants} from "../../src/lib/LibBeaconInvariants.sol";
import {LibBeaconUpgrade} from "../../src/lib/LibBeaconUpgrade.sol";
import {LibOrchestratorInvariants} from "../../src/lib/LibOrchestratorInvariants.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibTimelockRoleRevoke} from "../../src/lib/LibTimelockRoleRevoke.sol";
import {LibTokenInvariants, TokenInstance} from "../../src/lib/LibTokenInvariants.sol";
import {LibZerogOrchestratorRoles} from "../../src/lib/LibZerogOrchestratorRoles.sol";
import {LibTestOrchestratorConfigBind} from "../lib/LibTestOrchestratorConfigBind.sol";
import {ZerogRootLineFixture} from "./ZerogRootLineFixture.sol";

/// @title ZerogRootLineTest
/// @notice 0G's root line past the token creation: the fixture's line is the declared one, and the whole line walks
/// through the orchestrator roles, the binds, the token slot fill, tANT and tZSTK and every other migration as the
/// record alone, changing nothing the roles batch, the binds, the fill and the new tokens do not.
contract ZerogRootLineTest is ZerogRootLineFixture {
    function setUp() public {
        forkZerogAtTheTokenRecord();
    }

    function declarations() internal pure returns (ScriptDeclaration[14] memory) {
        return [
            scheduleZerogOrchestratorRolesDeclaration(),
            qsepSetFleetAuthoriserDeclaration(),
            executeZerogOrchestratorRolesDeclaration(),
            bindBeaconInitialOwnerDeclaration(),
            orchestratorAdminToTimelockDeclaration(),
            handSafeOwnedBaseVaultsToTimelockDeclaration(),
            bindOrchestratorConfigDeclaration(),
            bindAuthoriserInitialAdminDeclaration(),
            fillZerogTokenSlotsDeclaration(),
            createZerogAntZerostackDeclaration(),
            scheduleBeaconUpgradeDeclaration(),
            executeBeaconUpgradeDeclaration(),
            scheduleRevokeServiceSignerDeclaration(),
            executeRevokeServiceSignerDeclaration()
        ];
    }

    /// `migrations.json` holds every script's declaration, so a migration declared later onto 0G's line, with no 0G
    /// landing here, shows up in it.
    function testZerogLineIsTheManifestsLineAfterTheTokenCreation() external view {
        string memory json = vm.readFile("migrations.json");
        string memory chain = string.concat(".chains.", vm.toString(LibSafeInvariants.ZEROG_CHAIN_ID), ".onto");
        uint256 rows = 0;
        while (vm.keyExistsJson(json, string.concat(".migrations[", vm.toString(rows), "]"))) rows++;
        bytes32[14] memory line = zerogLine();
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

    function testZerogLineIsTheDeclaredLine() external pure {
        bytes32[14] memory line = zerogLine();
        ScriptDeclaration[14] memory declared = declarations();
        bytes32 onto = LibStoxMigrations.CREATE_ZEROG_TOKENS;
        for (uint256 i = 0; i < line.length; i++) {
            assertEq(declared[i].id, line[i], "id");
            assertEq(declared[i].onto, onto, "onto");
            assertFalse(declared[i].history, "history");
            onto = line[i];
        }
    }

    /// The orchestrator roles land as the signers and a stranger land them, each bind, the token slot fill and the new
    /// tokens as the Safe lands them, the beacon upgrade as on every other chain, every other later migration as the
    /// record alone, one Safe transaction each, and nothing else changes beyond the four created tokens and the beacon
    /// upgrade, which their post-states check: the authoriser grants and the orchestrator roles as the batch leaves
    /// them, the vault and wrapper beacons on release 0.1.34 and the other beacons on the implementations they served,
    /// the vault owners, the beacon initial owner, the orchestrator initial admin and the authoriser initial admin bound
    /// to 0G's timelock, and the orchestrator beacon name to 0G's live orchestrator beacon.
    function testZerogLineWalksPastTheTokenCreation() external {
        Safe safe = zerogSafe();
        uint256 nonce = safe.nonce();
        address[4] memory beacons = LibBeaconInvariants.prodBeaconsForChainId(block.chainid);
        address[4] memory implementations;
        for (uint256 i = 0; i < beacons.length; i++) {
            implementations[i] = IBeacon(beacons[i]).implementation();
        }
        landZerogLineThrough(LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER);

        bytes32[14] memory line = zerogLine();
        uint256 recordedAt = block.timestamp;
        for (uint256 i = line.length; i > 0; i--) {
            assertEq(LibStoxMigrations.applied(line[i - 1]), recordedAt, "recorded");
            // An executed batch is recorded after the delay its schedule waited out.
            if (
                line[i - 1] == LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES
                    || line[i - 1] == LibStoxMigrations.SCHEDULE_BEACON_UPGRADE
            ) {
                recordedAt -= LibTimelockInvariants.TIMELOCK_MIN_DELAY;
            }
        }
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER, "line at its end");
        assertEq(safe.nonce(), nonce + line.length, "one Safe transaction per 0G arm");

        for (uint256 i = 0; i < beacons.length; i++) {
            address expected = implementations[i];
            if (beacons[i] == LibBeaconUpgrade.receiptVaultBeacon(block.chainid)) {
                expected = BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION;
            } else if (beacons[i] == LibBeaconUpgrade.wrappedTokenVaultBeacon(block.chainid)) {
                expected = BEACON_UPGRADE_WRAPPED_TOKEN_VAULT_IMPLEMENTATION;
            }
            assertEq(IBeacon(beacons[i]).implementation(), expected, "beacon on its implementation after the line");
        }

        address us = LibAuthoriserInvariants.authoriserForChainId(block.chainid);
        LibAuthoriserInvariants.assertExpectedGrants(us, address(safe), zerogTimelock());
        LibTimelockRoleRevoke.assertRevoked(
            us, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C, revokeServiceSignerRoles()
        );
        LibAuthoriserInvariants.assertExpectedEuGrants(
            LibAuthoriserInvariants.euAuthoriserForChainId(block.chainid),
            zerogTimelock(),
            LibAuthoriserInvariants.GRANTEE_EU_MINTER
        );
        LibBeaconInvariants.assertProdBeaconsOwnedBy(block.chainid, zerogTimelock());
        LibTokenInvariants.assertUniformOwnership(LibTokenInvariants.productionTokensZerog(), zerogTimelock());
        assertEq(LibStoxConfig.authoriserInitialAdmin(), zerogTimelock(), "authoriser initial admin is 0G's timelock");
        assertEq(LibStoxConfig.beaconInitialOwner(), zerogTimelock(), "beacon initial owner is 0G's timelock");
        assertEq(
            LibTestOrchestratorConfigBind.boundBeacon(),
            LibTestOrchestratorConfigBind.liveBeacon(),
            "orchestrator beacon is 0G's live orchestrator beacon"
        );
        assertEq(
            LibStoxConfig.orchestratorInitialAdmin(), zerogTimelock(), "orchestrator initial admin is 0G's timelock"
        );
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

    /// @notice tANT's and tZSTK's vault and wrapper names and symbols, as created, survive the beacon upgrade's
    /// executed batch, and the batch's own proof reads them.
    function testZerogBeaconUpgradeKeepsTantAndTzstkNamesAndSymbols() external {
        landZerogLineThrough(LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK);
        TokenInstance[] memory pending = LibTokenInvariants.productionTokensZerogPending();
        ZerogNewToken[] memory created = zerogNewTokens();
        assertEq(pending.length, created.length, "one pending row per created token");
        string[] memory expected = new string[](pending.length * 4);
        for (uint256 i = 0; i < created.length; i++) {
            expected[i * 4] = created[i].name;
            expected[i * 4 + 1] = created[i].symbol;
            expected[i * 4 + 2] = string.concat("Wrapped ", created[i].name);
            expected[i * 4 + 3] = string.concat("w", created[i].symbol);
        }
        assertMetadata(pending, expected, "as created");

        TokenInstance[] memory beaconTokens = LibBeaconUpgrade.beaconTokens(block.chainid);
        TokenInstance[] memory table = LibTokenInvariants.productionTokensForChainId(block.chainid);
        assertEq(beaconTokens.length, table.length + pending.length, "the batch's proof covers tANT and tZSTK");
        for (uint256 i = 0; i < pending.length; i++) {
            assertEq(beaconTokens[table.length + i].receiptVault, pending[i].receiptVault, "proof vault");
            assertEq(beaconTokens[table.length + i].wrappedTokenVault, pending[i].wrappedTokenVault, "proof wrapper");
        }

        landZerogLineThrough(LibStoxMigrations.SCHEDULE_BEACON_UPGRADE);
        assertEq(
            IBeacon(LibBeaconUpgrade.receiptVaultBeacon(block.chainid)).implementation(),
            BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION,
            "vault beacon upgraded"
        );
        assertEq(
            IBeacon(LibBeaconUpgrade.wrappedTokenVaultBeacon(block.chainid)).implementation(),
            BEACON_UPGRADE_WRAPPED_TOKEN_VAULT_IMPLEMENTATION,
            "wrapper beacon upgraded"
        );
        assertMetadata(pending, expected, "after the batch");
    }

    function assertMetadata(TokenInstance[] memory tokens, string[] memory expected, string memory stage)
        internal
        view
    {
        string[] memory actual = LibBeaconUpgrade.metadata(tokens);
        assertEq(actual.length, expected.length, stage);
        for (uint256 i = 0; i < actual.length; i++) {
            assertEq(actual[i], expected[i], string.concat(stage, ": ", tokens[i / 4].underlying));
        }
    }
}
