// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";

import {
    AccountStillHoldsRole,
    LibTimelockRoleRevoke,
    NoRolesToRevoke,
    RevokeAlreadyScheduled,
    RevokePending
} from "../../../src/lib/LibTimelockRoleRevoke.sol";
import {LibAuthoriserInvariants} from "../../../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibTimelockInvariants} from "../../../src/lib/LibTimelockInvariants.sol";
import {GrantableAccessControl} from "../../concrete/GrantableAccessControl.sol";
import {LibLocalProdState} from "../../lib/LibLocalProdState.sol";
import {LibTimelockRoleRevokeHarness} from "./LibTimelockRoleRevokeHarness.sol";

/// @title LibTimelockRoleRevokeTest
/// @notice Any account, role set and salt, on every deployment chain's pinned
/// timelock, with the chain's authoriser and an AccessControl that is no
/// chain's authoriser as the target: the batch, its operation id and
/// `scheduleBatch` calldata against `TimelockController`'s own encoding, the
/// scheduled batch revoking every role, the not-scheduled and not-pending
/// checks against each registered state, and the post-check against each
/// still-held role.
contract LibTimelockRoleRevokeTest is Test {
    LibTimelockRoleRevokeHarness internal harness;

    function setUp() external {
        harness = new LibTimelockRoleRevokeHarness();
    }

    function expectedBatch(address target, address account, bytes32[] memory roles)
        internal
        pure
        returns (address[] memory targets, uint256[] memory values, bytes[] memory payloads)
    {
        targets = new address[](roles.length);
        values = new uint256[](roles.length);
        payloads = new bytes[](roles.length);
        for (uint256 i = 0; i < roles.length; i++) {
            targets[i] = target;
            payloads[i] = abi.encodeWithSignature("revokeRole(bytes32,address)", roles[i], account);
        }
    }

    function assertBatch(address target, address account, bytes32[] memory roles) internal pure {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) =
            LibTimelockRoleRevoke.batch(target, account, roles);
        (address[] memory expectedTargets, uint256[] memory expectedValues, bytes[] memory expectedPayloads) =
            expectedBatch(target, account, roles);
        assertEq(targets, expectedTargets, "targets");
        assertEq(values, expectedValues, "values");
        assertEq(payloads.length, expectedPayloads.length, "payloads length");
        for (uint256 i = 0; i < payloads.length; i++) {
            assertEq(payloads[i], expectedPayloads[i], "payload");
        }
    }

    function assertOperationId(address timelock, address target, address account, bytes32[] memory roles, bytes32 salt)
        internal
        pure
    {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) =
            expectedBatch(target, account, roles);
        assertEq(
            LibTimelockRoleRevoke.operationId(timelock, target, account, roles, salt),
            keccak256(abi.encode(targets, values, payloads, bytes32(0), salt)),
            "operation id"
        );
    }

    function assertScheduleCalldata(address target, address account, bytes32[] memory roles, bytes32 salt)
        internal
        pure
    {
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) =
            expectedBatch(target, account, roles);
        assertEq(
            LibTimelockRoleRevoke.scheduleCalldata(target, account, roles, salt),
            abi.encodeWithSignature(
                "scheduleBatch(address[],uint256[],bytes[],bytes32,bytes32,uint256)",
                targets,
                values,
                payloads,
                bytes32(0),
                salt,
                LibTimelockInvariants.TIMELOCK_MIN_DELAY
            ),
            "schedule calldata"
        );
    }

    function assumeNotAuthoriser(address target) internal pure {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 c = 0; c < chainIds.length; c++) {
            vm.assume(target != LibAuthoriserInvariants.authoriserForChainId(chainIds[c]));
        }
    }

    /// @notice A fresh AccessControl at an address no deployment chain uses
    /// as its authoriser.
    function nonAuthoriserTarget() internal returns (GrantableAccessControl target) {
        target = new GrantableAccessControl();
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 c = 0; c < chainIds.length; c++) {
            assertTrue(address(target) != LibAuthoriserInvariants.authoriserForChainId(chainIds[c]), "not authoriser");
        }
    }

    function chainIdAt(uint256 seed) internal pure returns (uint256) {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        return chainIds[seed % chainIds.length];
    }

    /// @notice The chain's pinned timelock and an authoriser at the chain's
    /// pinned address that the timelock administers.
    function localChain(uint256 chainId) internal returns (address timelock, GrantableAccessControl authoriser) {
        timelock = LibLocalProdState.timelock(vm, chainId);
        authoriser = GrantableAccessControl(LibAuthoriserInvariants.authoriserForChainId(chainId));
        vm.etch(address(authoriser), address(new GrantableAccessControl()).code);
        authoriser.grant(authoriser.DEFAULT_ADMIN_ROLE(), timelock);
    }

    function grantAll(GrantableAccessControl authoriser, address account, bytes32[] memory roles) internal {
        for (uint256 i = 0; i < roles.length; i++) {
            authoriser.grant(roles[i], account);
        }
    }

    /// @notice Sends the `scheduleBatch` calldata to the timelock from the
    /// chain's Safe, its proposer.
    function schedule(
        uint256 chainId,
        address timelock,
        address target,
        address account,
        bytes32[] memory roles,
        bytes32 salt
    ) internal {
        vm.prank(LibSafeInvariants.safeForChainId(chainId));
        (bool success,) = timelock.call(LibTimelockRoleRevoke.scheduleCalldata(target, account, roles, salt));
        assertTrue(success, "schedule");
    }

    /// @notice Executes the batch past its delay from a roleless key.
    function execute(address timelock, address target, address account, bytes32[] memory roles, bytes32 salt) internal {
        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) =
            LibTimelockRoleRevoke.batch(target, account, roles);
        vm.prank(address(0xdead));
        TimelockController(payable(timelock)).executeBatch(targets, values, payloads, bytes32(0), salt);
    }

    /// @notice One `revokeRole(role, account)` per role, in order, each on the
    /// chain's authoriser with no value.
    function testBatchIsOneRevokeRolePerRoleOnTheChainAuthoriser(address account, bytes32[] memory roles)
        external
        pure
    {
        vm.assume(roles.length > 0);
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 c = 0; c < chainIds.length; c++) {
            assertBatch(LibAuthoriserInvariants.authoriserForChainId(chainIds[c]), account, roles);
        }
    }

    /// @notice One `revokeRole(role, account)` per role, in order, each on a
    /// target that is no chain's authoriser, with no value.
    function testBatchIsOneRevokeRolePerRoleOnANonAuthoriserTarget(
        address target,
        address account,
        bytes32[] memory roles
    ) external pure {
        vm.assume(roles.length > 0);
        assumeNotAuthoriser(target);
        assertBatch(target, account, roles);
    }

    /// @notice The operation id is `TimelockController`'s batch hash of the
    /// batch with no predecessor and `salt`.
    function testOperationIdHashesTheBatchWithItsSalt(address account, bytes32[] memory roles, bytes32 salt) external {
        vm.assume(roles.length > 0);
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 c = 0; c < chainIds.length; c++) {
            assertOperationId(
                LibLocalProdState.timelock(vm, chainIds[c]),
                LibAuthoriserInvariants.authoriserForChainId(chainIds[c]),
                account,
                roles,
                salt
            );
        }
    }

    /// @notice On a target that is no chain's authoriser, the operation id is
    /// `TimelockController`'s batch hash of the batch on that target with no
    /// predecessor and `salt`.
    function testOperationIdHashesTheBatchOnANonAuthoriserTarget(
        address target,
        address account,
        bytes32[] memory roles,
        bytes32 salt,
        uint256 chainSeed
    ) external {
        vm.assume(roles.length > 0);
        assumeNotAuthoriser(target);
        assertOperationId(LibLocalProdState.timelock(vm, chainIdAt(chainSeed)), target, account, roles, salt);
    }

    /// @notice The calldata is `scheduleBatch` of the batch with no
    /// predecessor, `salt` and the pinned minimum delay.
    function testScheduleCalldataSchedulesTheBatchAtTheMinimumDelay(
        address account,
        bytes32[] memory roles,
        bytes32 salt
    ) external pure {
        vm.assume(roles.length > 0);
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 c = 0; c < chainIds.length; c++) {
            assertScheduleCalldata(LibAuthoriserInvariants.authoriserForChainId(chainIds[c]), account, roles, salt);
        }
    }

    /// @notice On a target that is no chain's authoriser, the calldata is
    /// `scheduleBatch` of the batch on that target with no predecessor, `salt`
    /// and the pinned minimum delay.
    function testScheduleCalldataSchedulesTheBatchOnANonAuthoriserTarget(
        address target,
        address account,
        bytes32[] memory roles,
        bytes32 salt
    ) external pure {
        vm.assume(roles.length > 0);
        assumeNotAuthoriser(target);
        assertScheduleCalldata(target, account, roles, salt);
    }

    /// @notice The calldata sent from the chain's Safe registers the operation
    /// id until the minimum delay, and executing the batch then revokes every
    /// role from the account and nothing from anyone else.
    function testScheduledBatchRevokesEveryRoleFromTheAccount(
        address account,
        address other,
        bytes32[] memory roles,
        bytes32 salt,
        uint256 chainSeed
    ) external {
        uint256 chainId = chainIdAt(chainSeed);
        (address timelock, GrantableAccessControl authoriser) = localChain(chainId);
        vm.assume(roles.length > 0 && account != timelock && other != timelock && other != account);
        grantAll(authoriser, account, roles);
        grantAll(authoriser, other, roles);
        bytes32 id = LibTimelockRoleRevoke.operationId(timelock, address(authoriser), account, roles, salt);

        schedule(chainId, timelock, address(authoriser), account, roles, salt);
        assertTrue(TimelockController(payable(timelock)).isOperationPending(id), "pending");
        assertEq(
            TimelockController(payable(timelock)).getTimestamp(id),
            block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY,
            "ready at the minimum delay"
        );

        execute(timelock, address(authoriser), account, roles, salt);
        assertTrue(TimelockController(payable(timelock)).isOperationDone(id), "done");
        for (uint256 i = 0; i < roles.length; i++) {
            assertFalse(authoriser.hasRole(roles[i], account), "revoked");
            assertTrue(authoriser.hasRole(roles[i], other), "other kept");
        }
        harness.callAssertRevoked(address(authoriser), account, roles);
    }

    /// @notice On a target that is no chain's authoriser, the post-check
    /// passes while the account holds none of the roles, whoever else holds
    /// them and whatever other role the account holds.
    function testAssertRevokedPassesWhenTheAccountHoldsNoneOfTheRoles(
        address account,
        address other,
        bytes32[] memory roles,
        bytes32 otherRole
    ) external {
        vm.assume(roles.length > 0 && other != account);
        for (uint256 i = 0; i < roles.length; i++) {
            vm.assume(roles[i] != otherRole);
        }
        GrantableAccessControl target = nonAuthoriserTarget();
        grantAll(target, other, roles);
        target.grant(otherRole, account);
        harness.callAssertRevoked(address(target), account, roles);
    }

    /// @notice On a target that is no chain's authoriser, the post-check
    /// refuses each role the account still holds, naming the account and the
    /// role.
    function testAssertRevokedRefusesEachStillHeldRole(address account, bytes32[] memory roles) external {
        vm.assume(roles.length > 0);
        GrantableAccessControl target = nonAuthoriserTarget();
        for (uint256 i = 0; i < roles.length; i++) {
            uint256 snapshot = vm.snapshotState();
            target.grant(roles[i], account);
            vm.expectRevert(abi.encodeWithSelector(AccountStillHoldsRole.selector, account, roles[i]));
            harness.callAssertRevoked(address(target), account, roles);
            vm.revertToState(snapshot);
        }
    }

    /// @notice The not-scheduled check passes for a batch the timelock has not
    /// registered.
    function testAssertNotScheduledPassesForAnUnregisteredBatch(
        address account,
        bytes32[] memory roles,
        bytes32 salt,
        uint256 chainSeed
    ) external {
        vm.assume(roles.length > 0);
        uint256 chainId = chainIdAt(chainSeed);
        (address timelock, GrantableAccessControl authoriser) = localChain(chainId);
        harness.callAssertNotScheduled(timelock, address(authoriser), account, roles, salt);
    }

    /// @notice The not-scheduled check refuses the batch while it waits out
    /// its delay, once it is ready, and once it is done.
    function testAssertNotScheduledRefusesARegisteredBatchInEveryState(
        address account,
        bytes32[] memory roles,
        bytes32 salt,
        uint256 chainSeed
    ) external {
        uint256 chainId = chainIdAt(chainSeed);
        (address timelock, GrantableAccessControl authoriser) = localChain(chainId);
        vm.assume(roles.length > 0 && account != timelock);
        grantAll(authoriser, account, roles);
        TimelockController controller = TimelockController(payable(timelock));
        bytes32 id = LibTimelockRoleRevoke.operationId(timelock, address(authoriser), account, roles, salt);
        schedule(chainId, timelock, address(authoriser), account, roles, salt);

        assertTrue(controller.isOperationPending(id) && !controller.isOperationReady(id), "waiting");
        vm.expectRevert(abi.encodeWithSelector(RevokeAlreadyScheduled.selector, id));
        harness.callAssertNotScheduled(timelock, address(authoriser), account, roles, salt);

        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        assertTrue(controller.isOperationReady(id), "ready");
        vm.expectRevert(abi.encodeWithSelector(RevokeAlreadyScheduled.selector, id));
        harness.callAssertNotScheduled(timelock, address(authoriser), account, roles, salt);

        execute(timelock, address(authoriser), account, roles, salt);
        assertTrue(controller.isOperationDone(id), "done");
        vm.expectRevert(abi.encodeWithSelector(RevokeAlreadyScheduled.selector, id));
        harness.callAssertNotScheduled(timelock, address(authoriser), account, roles, salt);
    }

    /// @notice On a target that is no chain's authoriser, the not-scheduled
    /// check passes before the batch is registered and refuses it while it
    /// waits out its delay and once it is ready.
    function testAssertNotScheduledRefusesAPendingOrReadyBatchOnANonAuthoriserTarget(
        address account,
        bytes32[] memory roles,
        bytes32 salt,
        uint256 chainSeed
    ) external {
        vm.assume(roles.length > 0);
        uint256 chainId = chainIdAt(chainSeed);
        address timelock = LibLocalProdState.timelock(vm, chainId);
        address target = address(nonAuthoriserTarget());
        TimelockController controller = TimelockController(payable(timelock));
        bytes32 id = LibTimelockRoleRevoke.operationId(timelock, target, account, roles, salt);
        harness.callAssertNotScheduled(timelock, target, account, roles, salt);
        schedule(chainId, timelock, target, account, roles, salt);

        assertTrue(controller.isOperationPending(id) && !controller.isOperationReady(id), "pending");
        vm.expectRevert(abi.encodeWithSelector(RevokeAlreadyScheduled.selector, id));
        harness.callAssertNotScheduled(timelock, target, account, roles, salt);

        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        assertTrue(controller.isOperationReady(id), "ready");
        vm.expectRevert(abi.encodeWithSelector(RevokeAlreadyScheduled.selector, id));
        harness.callAssertNotScheduled(timelock, target, account, roles, salt);
    }

    /// @notice The not-scheduled check is keyed to its own batch: a registered
    /// batch for another target, account, role set or salt does not refuse it.
    function testAssertNotScheduledIgnoresAnotherRegisteredBatch(
        address account,
        address otherAccount,
        bytes32[] memory roles,
        bytes32 extraRole,
        bytes32 salt,
        bytes32 otherSalt,
        uint256 chainSeed
    ) external {
        vm.assume(roles.length > 0 && otherAccount != account && otherSalt != salt);
        uint256 chainId = chainIdAt(chainSeed);
        (address timelock, GrantableAccessControl authoriser) = localChain(chainId);
        schedule(chainId, timelock, address(authoriser), account, roles, salt);

        harness.callAssertNotScheduled(timelock, address(nonAuthoriserTarget()), account, roles, salt);
        harness.callAssertNotScheduled(timelock, address(authoriser), otherAccount, roles, salt);
        harness.callAssertNotScheduled(timelock, address(authoriser), account, roles, otherSalt);
        bytes32[] memory moreRoles = new bytes32[](roles.length + 1);
        for (uint256 i = 0; i < roles.length; i++) {
            moreRoles[i] = roles[i];
        }
        moreRoles[roles.length] = extraRole;
        harness.callAssertNotScheduled(timelock, address(authoriser), account, moreRoles, salt);
    }

    /// @notice Walks the batch from unregistered through waiting and ready to
    /// done, the timelock administering `target`: the not-pending check passes
    /// unregistered and done, and refuses waiting and ready naming the
    /// operation id.
    function assertNotPendingAcrossTheBatchLifecycle(
        uint256 chainId,
        address timelock,
        GrantableAccessControl target,
        address account,
        bytes32[] memory roles,
        bytes32 salt
    ) internal {
        grantAll(target, account, roles);
        TimelockController controller = TimelockController(payable(timelock));
        bytes32 id = LibTimelockRoleRevoke.operationId(timelock, address(target), account, roles, salt);

        assertFalse(controller.isOperation(id), "unregistered");
        harness.callAssertNotPending(timelock, address(target), account, roles, salt);

        schedule(chainId, timelock, address(target), account, roles, salt);
        assertTrue(controller.isOperationPending(id) && !controller.isOperationReady(id), "waiting");
        vm.expectRevert(abi.encodeWithSelector(RevokePending.selector, id));
        harness.callAssertNotPending(timelock, address(target), account, roles, salt);

        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        assertTrue(controller.isOperationReady(id), "ready");
        vm.expectRevert(abi.encodeWithSelector(RevokePending.selector, id));
        harness.callAssertNotPending(timelock, address(target), account, roles, salt);

        execute(timelock, address(target), account, roles, salt);
        assertTrue(controller.isOperationDone(id), "done");
        harness.callAssertNotPending(timelock, address(target), account, roles, salt);
    }

    /// @notice With the batch on `scheduled` waiting, then ready, the
    /// not-pending check passes the batch for `otherTarget`, another account,
    /// role set or salt. With no role the batch names no target or account,
    /// so the role set is non-empty.
    function assertNotPendingIgnoresAnotherBatch(
        uint256 chainId,
        address timelock,
        address scheduled,
        address otherTarget,
        address account,
        address otherAccount,
        bytes32[] memory roles,
        bytes32 extraRole,
        bytes32 salt,
        bytes32 otherSalt
    ) internal {
        vm.assume(roles.length > 0 && otherAccount != account && otherSalt != salt);
        TimelockController controller = TimelockController(payable(timelock));
        bytes32 id = LibTimelockRoleRevoke.operationId(timelock, scheduled, account, roles, salt);
        bytes32[] memory moreRoles = new bytes32[](roles.length + 1);
        for (uint256 i = 0; i < roles.length; i++) {
            moreRoles[i] = roles[i];
        }
        moreRoles[roles.length] = extraRole;
        schedule(chainId, timelock, scheduled, account, roles, salt);

        assertTrue(controller.isOperationPending(id) && !controller.isOperationReady(id), "waiting");
        harness.callAssertNotPending(timelock, otherTarget, account, roles, salt);
        harness.callAssertNotPending(timelock, scheduled, otherAccount, roles, salt);
        harness.callAssertNotPending(timelock, scheduled, account, roles, otherSalt);
        harness.callAssertNotPending(timelock, scheduled, account, moreRoles, salt);

        // forge-lint: disable-next-line(block-timestamp)
        vm.warp(block.timestamp + LibTimelockInvariants.TIMELOCK_MIN_DELAY);
        assertTrue(controller.isOperationReady(id), "ready");
        harness.callAssertNotPending(timelock, otherTarget, account, roles, salt);
        harness.callAssertNotPending(timelock, scheduled, otherAccount, roles, salt);
        harness.callAssertNotPending(timelock, scheduled, account, roles, otherSalt);
        harness.callAssertNotPending(timelock, scheduled, account, moreRoles, salt);
    }

    /// @notice On the chain's authoriser, the not-pending check passes the
    /// batch before it is registered and once it is done, and refuses it while
    /// it waits out its delay and once it is ready.
    function testAssertNotPendingRefusesOnlyAWaitingOrReadyBatchOnTheChainAuthoriser(
        address account,
        bytes32[] memory roles,
        bytes32 salt,
        uint256 chainSeed
    ) external {
        uint256 chainId = chainIdAt(chainSeed);
        (address timelock, GrantableAccessControl authoriser) = localChain(chainId);
        vm.assume(roles.length > 0 && account != timelock);
        assertNotPendingAcrossTheBatchLifecycle(chainId, timelock, authoriser, account, roles, salt);
    }

    /// @notice On a target that is no chain's authoriser, the not-pending
    /// check passes the batch before it is registered and once it is done, and
    /// refuses it while it waits out its delay and once it is ready.
    function testAssertNotPendingRefusesOnlyAWaitingOrReadyBatchOnANonAuthoriserTarget(
        address account,
        bytes32[] memory roles,
        bytes32 salt,
        uint256 chainSeed
    ) external {
        uint256 chainId = chainIdAt(chainSeed);
        address timelock = LibLocalProdState.timelock(vm, chainId);
        vm.assume(roles.length > 0 && account != timelock);
        GrantableAccessControl target = nonAuthoriserTarget();
        target.grant(target.DEFAULT_ADMIN_ROLE(), timelock);
        assertNotPendingAcrossTheBatchLifecycle(chainId, timelock, target, account, roles, salt);
    }

    /// @notice The not-pending check is keyed to its own batch: a waiting or
    /// ready batch on the chain's authoriser does not refuse the batch on a
    /// target that is no chain's authoriser, or for another account, role set
    /// or salt.
    function testAssertNotPendingIgnoresAnotherBatchOnTheChainAuthoriser(
        address account,
        address otherAccount,
        bytes32[] memory roles,
        bytes32 extraRole,
        bytes32 salt,
        bytes32 otherSalt,
        uint256 chainSeed
    ) external {
        uint256 chainId = chainIdAt(chainSeed);
        (address timelock, GrantableAccessControl authoriser) = localChain(chainId);
        assertNotPendingIgnoresAnotherBatch(
            chainId,
            timelock,
            address(authoriser),
            address(nonAuthoriserTarget()),
            account,
            otherAccount,
            roles,
            extraRole,
            salt,
            otherSalt
        );
    }

    /// @notice The not-pending check is keyed to its own batch: a waiting or
    /// ready batch on a target that is no chain's authoriser does not refuse
    /// the batch on the chain's authoriser, or for another account, role set
    /// or salt.
    function testAssertNotPendingIgnoresAnotherBatchOnANonAuthoriserTarget(
        address account,
        address otherAccount,
        bytes32[] memory roles,
        bytes32 extraRole,
        bytes32 salt,
        bytes32 otherSalt,
        uint256 chainSeed
    ) external {
        uint256 chainId = chainIdAt(chainSeed);
        (address timelock, GrantableAccessControl authoriser) = localChain(chainId);
        assertNotPendingIgnoresAnotherBatch(
            chainId,
            timelock,
            address(nonAuthoriserTarget()),
            address(authoriser),
            account,
            otherAccount,
            roles,
            extraRole,
            salt,
            otherSalt
        );
    }

    /// @notice Every entry point refuses an empty role set.
    function testEveryEntryPointRefusesAnEmptyRoleSet(address account, bytes32 role, bytes32 salt, uint256 chainSeed)
        external
    {
        address timelock = LibLocalProdState.timelock(vm, chainIdAt(chainSeed));
        GrantableAccessControl target = nonAuthoriserTarget();
        target.grant(role, account);
        bytes32[] memory none = new bytes32[](0);

        vm.expectRevert(NoRolesToRevoke.selector);
        harness.callBatch(address(target), account, none);
        vm.expectRevert(NoRolesToRevoke.selector);
        harness.callOperationId(timelock, address(target), account, none, salt);
        vm.expectRevert(NoRolesToRevoke.selector);
        harness.callScheduleCalldata(address(target), account, none, salt);
        vm.expectRevert(NoRolesToRevoke.selector);
        harness.callAssertNotScheduled(timelock, address(target), account, none, salt);
        vm.expectRevert(NoRolesToRevoke.selector);
        harness.callAssertNotPending(timelock, address(target), account, none, salt);
        vm.expectRevert(NoRolesToRevoke.selector);
        harness.callAssertRevoked(address(target), account, none);
    }
}
