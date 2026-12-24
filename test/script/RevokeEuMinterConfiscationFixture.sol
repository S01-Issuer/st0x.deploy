// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {LibRainDeploy} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {LibSafe} from "rain-deploy-0.1.62/src/lib/LibSafe.sol";
import {LibSafeFork} from "rain-deploy-0.1.62/src/lib/LibSafeFork.sol";
import {MIGRATION_HEAD_GENESIS} from "rain-deploy-0.1.62/src/interface/IMigrationRegistryV5.sol";
import {ICloneableV2} from "rain-factory-0.2.40/src/interface/ICloneableV2.sol";
import {REVOKE_EU_MINTER_CONFISCATION_SALT} from "../../script/20261224-schedule-revoke-eu-minter-confiscation.s.sol";
import {LibAuthoriserInvariants, RoleGrant} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {LibEuAuthoriserClone} from "../../src/lib/LibEuAuthoriserClone.sol";
import {LibLocalProdState} from "../lib/LibLocalProdState.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {ScheduleRevokeEuMinterConfiscationHarness} from "./ScheduleRevokeEuMinterConfiscationHarness.sol";
import {ExecuteRevokeEuMinterConfiscationHarness} from "./ExecuteRevokeEuMinterConfiscationHarness.sol";

/// @dev Exercises the deployed implementation's frozen creation code without role-state mocks.
abstract contract RevokeEuMinterConfiscationFixture is Test {
    ScheduleRevokeEuMinterConfiscationHarness internal schedule;
    ExecuteRevokeEuMinterConfiscationHarness internal executor;
    Safe internal chainSafe;
    TimelockController internal controller;
    IAccessControl internal eu;
    address internal minter;
    uint256 internal emptyState;
    bytes32 internal constant SHARES = keccak256("CONFISCATE_SHARES");
    bytes32 internal constant RECEIPT = keccak256("CONFISCATE_RECEIPT");

    function setUp() public virtual {
        emptyState = vm.snapshotState();
        prepareChain(LibSafeInvariants.BASE_CHAIN_ID);
    }

    function prepareChain(uint256 chainId) internal {
        vm.chainId(chainId);
        vm.warp(1_800_000_000);
        chainSafe = LibLocalProdState.safe(vm, chainId, LibSafeInvariants.expectedOwners());
        vm.etch(LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY, LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY_RUNTIME_CODE);
        controller = TimelockController(payable(LibLocalProdState.timelock(vm, chainId)));
        LibRainDeploy.deployZoltu(LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_AUTHORIZER_V1_CREATION_CODE_0_1_1);
        address target = LibAuthoriserInvariants.euAuthoriserForChainId(chainId);
        vm.etch(target, LibEuAuthoriserClone.cloneRuntimeCode());
        ICloneableV2(target).initialize(abi.encode(address(this)));
        eu = IAccessControl(target);
        minter = LibAuthoriserInvariants.GRANTEE_EU_MINTER;
        RoleGrant[] memory grants = LibAuthoriserInvariants.expectedEuGrants(
            address(controller), minter, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C
        );
        for (uint256 i = 0; i < grants.length; i++) {
            eu.grantRole(grants[i].role, grants[i].grantee);
        }
        for (uint256 i = 0; i < 7; i++) {
            eu.renounceRole(grants[i].role, address(this));
        }
        LibTestRootLine.etchRegistry(vm);
        LibTestRootLine.approve(vm, address(chainSafe));
        landPredecessor();
        schedule = new ScheduleRevokeEuMinterConfiscationHarness("rollout");
        executor = new ExecuteRevokeEuMinterConfiscationHarness("rollout");
    }

    function landPredecessor() internal virtual {
        LibTestRootLine.write(
            vm, address(chainSafe), LibStoxMigrations.EXECUTE_REVOKE_SERVICE_SIGNER, MIGRATION_HEAD_GENESIS
        );
    }

    function expectedBatch()
        internal
        view
        returns (address[] memory targets, uint256[] memory values, bytes[] memory payloads)
    {
        targets = new address[](2);
        targets[0] = address(eu);
        targets[1] = address(eu);
        values = new uint256[](2);
        payloads = new bytes[](2);
        payloads[0] = abi.encodeCall(IAccessControl.revokeRole, (SHARES, minter));
        payloads[1] = abi.encodeCall(IAccessControl.revokeRole, (RECEIPT, minter));
    }

    function operationId() internal view returns (bytes32) {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = expectedBatch();
        return
            keccak256(
                abi.encode(targets, values, payloads, bytes32(0), keccak256("st0x.revoke-eu-minter-confiscation"))
            );
    }

    function executeBatch() internal {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = expectedBatch();
        vm.prank(address(0xdead));
        controller.executeBatch(targets, values, payloads, bytes32(0), REVOKE_EU_MINTER_CONFISCATION_SALT);
    }

    function scheduleBatch(uint256 delay) internal {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = expectedBatch();
        vm.prank(address(chainSafe));
        controller.scheduleBatch(targets, values, payloads, bytes32(0), REVOKE_EU_MINTER_CONFISCATION_SALT, delay);
    }

    function landSchedule() internal {
        schedule.callPreflight();
        LibSafeFork.executeBundle(vm, chainSafe, schedule.callAuthorBundle());
        schedule.callAssertPostState();
    }

    function cancelBatch() internal {
        vm.prank(address(chainSafe));
        controller.cancel(operationId());
    }

    function revokeOutsideBatch(bytes32 role) internal {
        vm.prank(address(controller));
        eu.revokeRole(role, minter);
    }

    function grantMatrix(address unrelated) internal view returns (bool[] memory held) {
        string[7] memory names = [
            "DEPOSIT",
            "WITHDRAW",
            "CERTIFY",
            "CONFISCATE_SHARES",
            "CONFISCATE_RECEIPT",
            "SCHEDULE_CORPORATE_ACTION",
            "CANCEL_CORPORATE_ACTION"
        ];
        address[6] memory accounts = [
            address(chainSafe),
            address(controller),
            minter,
            LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C,
            unrelated,
            address(0xdead)
        ];
        held = new bool[](84);
        for (uint256 i = 0; i < 14; i++) {
            bytes32 role = keccak256(bytes(i < 7 ? names[i] : string.concat(names[i - 7], "_ADMIN")));
            for (uint256 j = 0; j < accounts.length; j++) {
                held[i * 6 + j] = eu.hasRole(role, accounts[j]);
            }
        }
    }

    function assertOnlyConfiscationChanged(bool[] memory before, address unrelated) internal view {
        bool[] memory after_ = grantMatrix(unrelated);
        for (uint256 i = 0; i < before.length; i++) {
            if (i == 3 * 6 + 2 || i == 4 * 6 + 2) {
                assertTrue(before[i]);
                assertFalse(after_[i]);
            } else {
                assertEq(after_[i], before[i], "unrelated grant changed");
            }
        }
    }

    function assertFinalMap() internal view {
        assertFalse(eu.hasRole(SHARES, minter));
        assertFalse(eu.hasRole(RECEIPT, minter));
        string[7] memory names = [
            "DEPOSIT",
            "WITHDRAW",
            "CERTIFY",
            "CONFISCATE_SHARES",
            "CONFISCATE_RECEIPT",
            "SCHEDULE_CORPORATE_ACTION",
            "CANCEL_CORPORATE_ACTION"
        ];
        for (uint256 i = 0; i < names.length; i++) {
            assertTrue(eu.hasRole(keccak256(bytes(string.concat(names[i], "_ADMIN"))), address(controller)));
            if (i != 3 && i != 4) assertTrue(eu.hasRole(keccak256(bytes(names[i])), minter));
        }
        assertTrue(eu.hasRole(keccak256("CERTIFY"), LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C));
    }
}
