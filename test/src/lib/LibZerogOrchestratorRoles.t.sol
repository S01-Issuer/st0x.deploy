// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";

import {LibAuthoriserInvariants} from "../../../src/lib/LibAuthoriserInvariants.sol";
import {LibOrchestratorInvariants} from "../../../src/lib/LibOrchestratorInvariants.sol";
import {LibSafeInvariants, UnsupportedChainForTokenOwnerSafe} from "../../../src/lib/LibSafeInvariants.sol";
import {LibTimelockInvariants} from "../../../src/lib/LibTimelockInvariants.sol";
import {
    LibZerogOrchestratorRoles,
    ZerogOrchestratorRoleAlreadyGranted,
    ZerogOrchestratorRoleNotGranted
} from "../../../src/lib/LibZerogOrchestratorRoles.sol";
import {RoleGrant} from "../../../src/lib/RoleGrant.sol";
import {GrantableAccessControl} from "../../concrete/GrantableAccessControl.sol";
import {LibLocalProdState} from "../../lib/LibLocalProdState.sol";

/// @title LibZerogOrchestratorRolesTest
/// @notice The five grants on every deployment chain, the 0G batch and its pinned operation id, and the held and
/// not-held checks on local `AccessControl` stand-ins at the orchestrator and the chain's US authoriser.
contract LibZerogOrchestratorRolesTest is Test {
    uint256 internal constant ALL_HELD = (1 << 5) - 1;

    function callGrants() external view returns (address[] memory, RoleGrant[] memory) {
        return LibZerogOrchestratorRoles.grants();
    }

    function callAssertGranted() external view {
        LibZerogOrchestratorRoles.assertGranted();
    }

    function callAssertNoneGranted() external view {
        LibZerogOrchestratorRoles.assertNoneGranted();
    }

    /// @notice The orchestrator's `MINT` and `BURN` to the service signer and `EMERGENCY` to the chain's Safe, then
    /// the chain's US authoriser's `DEPOSIT` and `WITHDRAW` to the orchestrator.
    function expectedGrants(uint256 chainId)
        internal
        pure
        returns (address[] memory targets, RoleGrant[] memory pairs)
    {
        address orchestrator = LibOrchestratorInvariants.ST0X_ORCHESTRATOR_INSTANCE;
        address authoriser = LibAuthoriserInvariants.authoriserForChainId(chainId);
        address service = LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C;
        targets = new address[](5);
        pairs = new RoleGrant[](5);
        targets[0] = orchestrator;
        pairs[0] = RoleGrant(keccak256("MINT"), service);
        targets[1] = orchestrator;
        pairs[1] = RoleGrant(keccak256("BURN"), service);
        targets[2] = orchestrator;
        pairs[2] = RoleGrant(keccak256("EMERGENCY"), LibSafeInvariants.safeForChainId(chainId));
        targets[3] = authoriser;
        pairs[3] = RoleGrant(keccak256("DEPOSIT"), orchestrator);
        targets[4] = authoriser;
        pairs[4] = RoleGrant(keccak256("WITHDRAW"), orchestrator);
    }

    function assertGrants(address[] memory targets, RoleGrant[] memory pairs, uint256 chainId) internal pure {
        (address[] memory expectedTargets, RoleGrant[] memory expectedPairs) = expectedGrants(chainId);
        assertEq(targets, expectedTargets, "targets");
        assertEq(pairs.length, expectedPairs.length, "pair count");
        for (uint256 grantIndex = 0; grantIndex < expectedPairs.length; grantIndex++) {
            assertEq(pairs[grantIndex].role, expectedPairs[grantIndex].role, "role");
            assertEq(pairs[grantIndex].grantee, expectedPairs[grantIndex].grantee, "grantee");
        }
    }

    function contains(RoleGrant[] memory expected, RoleGrant memory pair) internal pure returns (bool) {
        for (uint256 grantIndex = 0; grantIndex < expected.length; grantIndex++) {
            if (expected[grantIndex].role == pair.role && expected[grantIndex].grantee == pair.grantee) return true;
        }
        return false;
    }

    function isDeploymentChain(uint256 chainId) internal pure returns (bool) {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 chainIndex = 0; chainIndex < chainIds.length; chainIndex++) {
            if (chainIds[chainIndex] == chainId) return true;
        }
        return false;
    }

    function deploymentChain(uint256 seed) internal pure returns (uint256) {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        return chainIds[bound(seed, 0, chainIds.length - 1)];
    }

    /// @notice `chainId` active, with an `AccessControl` stand-in at the orchestrator and at the chain's US authoriser.
    function standIns(uint256 chainId) internal returns (address[] memory targets, RoleGrant[] memory pairs) {
        vm.chainId(chainId);
        bytes memory code = address(new GrantableAccessControl()).code;
        vm.etch(LibOrchestratorInvariants.ST0X_ORCHESTRATOR_INSTANCE, code);
        vm.etch(LibAuthoriserInvariants.authoriserForChainId(chainId), code);
        (targets, pairs) = expectedGrants(chainId);
    }

    /// @notice Grants the pairs whose bit is set in `heldMask`, each on its own target.
    function hold(address[] memory targets, RoleGrant[] memory pairs, uint256 heldMask) internal {
        for (uint256 grantIndex = 0; grantIndex < targets.length; grantIndex++) {
            if ((heldMask >> grantIndex) & 1 == 1) {
                GrantableAccessControl(targets[grantIndex]).grant(pairs[grantIndex].role, pairs[grantIndex].grantee);
            }
        }
    }

    function zerogBatch() internal pure returns (address[] memory targets, bytes[] memory payloads) {
        RoleGrant[] memory pairs;
        (targets, pairs) = expectedGrants(LibSafeInvariants.ZEROG_CHAIN_ID);
        payloads = new bytes[](pairs.length);
        for (uint256 grantIndex = 0; grantIndex < pairs.length; grantIndex++) {
            payloads[grantIndex] =
                abi.encodeCall(IAccessControl.grantRole, (pairs[grantIndex].role, pairs[grantIndex].grantee));
        }
    }

    /// @notice On every deployment chain the five grants are the orchestrator's `MINT`, `BURN` and `EMERGENCY` and
    /// that chain's US authoriser's `DEPOSIT` and `WITHDRAW`, with `EMERGENCY` to that chain's Safe.
    function testGrantsAreTheFiveGrantsOfEachDeploymentChain() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        assertGt(chainIds.length, 0, "deployment chains");
        for (uint256 chainIndex = 0; chainIndex < chainIds.length; chainIndex++) {
            vm.chainId(chainIds[chainIndex]);
            (address[] memory targets, RoleGrant[] memory pairs) = LibZerogOrchestratorRoles.grants();
            assertGrants(targets, pairs, chainIds[chainIndex]);
        }
    }

    /// @notice On every deployment chain each grant is a pair the target's expected map carries for that chain's
    /// Safe and timelock.
    function testGrantsAreEachInTheChainsExpectedMaps() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 chainIndex = 0; chainIndex < chainIds.length; chainIndex++) {
            uint256 chainId = chainIds[chainIndex];
            vm.chainId(chainId);
            address safe = LibSafeInvariants.safeForChainId(chainId);
            address timelock = LibTimelockInvariants.timelockForChainId(chainId);
            RoleGrant[] memory orchestratorMap = LibOrchestratorInvariants.expectedGrants(safe, timelock);
            RoleGrant[] memory authoriserMap = LibAuthoriserInvariants.expectedGrants(safe, timelock);
            (, RoleGrant[] memory pairs) = LibZerogOrchestratorRoles.grants();
            for (uint256 grantIndex = 0; grantIndex < 3; grantIndex++) {
                assertTrue(contains(orchestratorMap, pairs[grantIndex]), "in the orchestrator map");
            }
            for (uint256 grantIndex = 3; grantIndex < 5; grantIndex++) {
                assertTrue(contains(authoriserMap, pairs[grantIndex]), "in the US authoriser map");
            }
        }
    }

    /// @notice Off every deployment chain `grants()` refuses, as the chain has no Safe.
    function testGrantsRefuseAChainThatIsNotADeploymentChain(uint64 chainId) external {
        vm.assume(!isDeploymentChain(chainId));
        vm.chainId(chainId);
        vm.expectRevert(abi.encodeWithSelector(UnsupportedChainForTokenOwnerSafe.selector, uint256(chainId)));
        this.callGrants();
    }

    /// @notice On 0G the batch is the five `grantRole` calls, at zero value.
    function testZerogBatchIsTheFiveGrantRoleCalls() external {
        vm.chainId(LibSafeInvariants.ZEROG_CHAIN_ID);
        (address[] memory targets, uint256[] memory values, bytes[] memory payloads) = LibZerogOrchestratorRoles.batch();
        (address[] memory expectedTargets, bytes[] memory expectedPayloads) = zerogBatch();
        assertEq(targets, expectedTargets, "targets");
        assertEq(values, new uint256[](5), "values");
        assertEq(payloads, expectedPayloads, "payloads");
    }

    /// @notice On 0G the operation id is the pinned id the signers check, and the pinned id is the 0G batch's hash
    /// with no predecessor at the roles salt.
    function testZerogOperationIdIsThePinnedId() external {
        vm.chainId(LibSafeInvariants.ZEROG_CHAIN_ID);
        bytes32 pinned = 0x03862515933fa4272c3fa3ad4feebfc1533c8f5347da2b962dd7449304dc4ea3;
        (address[] memory targets, bytes[] memory payloads) = zerogBatch();
        assertEq(
            keccak256(
                abi.encode(targets, new uint256[](5), payloads, bytes32(0), keccak256("st0x.zerog-orchestrator-roles"))
            ),
            pinned,
            "the 0G batch's hash"
        );
        address timelock = LibTimelockInvariants.timelockForChainId(block.chainid);
        vm.etch(timelock, address(new TimelockController(0, new address[](0), new address[](0), address(0))).code);
        assertEq(LibZerogOrchestratorRoles.operationId(timelock), pinned, "operation id");
    }

    /// @notice On 0G the schedule calldata is `scheduleBatch` of the 0G batch with no predecessor, the roles salt and
    /// the 48 hour minimum delay.
    function testZerogScheduleCalldataIsTheBatchAtTheMinimumDelay() external {
        vm.chainId(LibSafeInvariants.ZEROG_CHAIN_ID);
        (address[] memory targets, bytes[] memory payloads) = zerogBatch();
        assertEq(
            LibZerogOrchestratorRoles.scheduleCalldata(),
            abi.encodeCall(
                TimelockController.scheduleBatch,
                (
                    targets,
                    new uint256[](5),
                    payloads,
                    bytes32(0),
                    keccak256("st0x.zerog-orchestrator-roles"),
                    uint256(48 hours)
                )
            ),
            "schedule calldata"
        );
    }

    /// @notice On every deployment chain `assertGranted` passes when all five grants are held.
    function testAssertGrantedPassesWhenAllFiveAreHeld() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 chainIndex = 0; chainIndex < chainIds.length; chainIndex++) {
            uint256 snapshot = vm.snapshotState();
            (address[] memory targets, RoleGrant[] memory pairs) = standIns(chainIds[chainIndex]);
            hold(targets, pairs, ALL_HELD);
            this.callAssertGranted();
            assertTrue(vm.revertToState(snapshot), "snapshot restored");
        }
    }

    /// @notice On every deployment chain `assertGranted` names each grant that alone is missing.
    function testAssertGrantedRefusesEachMissingGrant() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 chainIndex = 0; chainIndex < chainIds.length; chainIndex++) {
            for (uint256 missing = 0; missing < 5; missing++) {
                uint256 snapshot = vm.snapshotState();
                (address[] memory targets, RoleGrant[] memory pairs) = standIns(chainIds[chainIndex]);
                hold(targets, pairs, ALL_HELD & ~(2 ** missing));
                vm.expectRevert(
                    abi.encodeWithSelector(
                        ZerogOrchestratorRoleNotGranted.selector,
                        targets[missing],
                        pairs[missing].role,
                        pairs[missing].grantee
                    )
                );
                this.callAssertGranted();
                assertTrue(vm.revertToState(snapshot), "snapshot restored");
            }
        }
    }

    /// @notice A grant held on the other stand-in, not its own target, is missing.
    function testAssertGrantedRefusesAGrantHeldOnTheOtherContract() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 chainIndex = 0; chainIndex < chainIds.length; chainIndex++) {
            for (uint256 misplaced = 0; misplaced < 5; misplaced++) {
                uint256 snapshot = vm.snapshotState();
                (address[] memory targets, RoleGrant[] memory pairs) = standIns(chainIds[chainIndex]);
                hold(targets, pairs, ALL_HELD & ~(2 ** misplaced));
                address other = misplaced < 3 ? targets[3] : targets[0];
                GrantableAccessControl(other).grant(pairs[misplaced].role, pairs[misplaced].grantee);
                vm.expectRevert(
                    abi.encodeWithSelector(
                        ZerogOrchestratorRoleNotGranted.selector,
                        targets[misplaced],
                        pairs[misplaced].role,
                        pairs[misplaced].grantee
                    )
                );
                this.callAssertGranted();
                assertTrue(vm.revertToState(snapshot), "snapshot restored");
            }
        }
    }

    /// @notice For any held subset on any deployment chain, `assertGranted` passes exactly when all five are held and
    /// otherwise names the first missing grant in batch order.
    function testAssertGrantedNamesTheFirstMissingGrant(uint256 chainSeed, uint256 heldMask) external {
        heldMask = heldMask & ALL_HELD;
        (address[] memory targets, RoleGrant[] memory pairs) = standIns(deploymentChain(chainSeed));
        hold(targets, pairs, heldMask);
        if (heldMask != ALL_HELD) {
            uint256 first = 0;
            while ((heldMask >> first) & 1 == 1) first++;
            vm.expectRevert(
                abi.encodeWithSelector(
                    ZerogOrchestratorRoleNotGranted.selector, targets[first], pairs[first].role, pairs[first].grantee
                )
            );
        }
        this.callAssertGranted();
    }

    /// @notice On every deployment chain `assertNoneGranted` passes when none of the five grants is held.
    function testAssertNoneGrantedPassesWhenNoneIsHeld() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 chainIndex = 0; chainIndex < chainIds.length; chainIndex++) {
            uint256 snapshot = vm.snapshotState();
            standIns(chainIds[chainIndex]);
            this.callAssertNoneGranted();
            assertTrue(vm.revertToState(snapshot), "snapshot restored");
        }
    }

    /// @notice On every deployment chain `assertNoneGranted` names each grant that alone is held.
    function testAssertNoneGrantedRefusesEachHeldGrant() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 chainIndex = 0; chainIndex < chainIds.length; chainIndex++) {
            for (uint256 held = 0; held < 5; held++) {
                uint256 snapshot = vm.snapshotState();
                (address[] memory targets, RoleGrant[] memory pairs) = standIns(chainIds[chainIndex]);
                hold(targets, pairs, 2 ** held);
                vm.expectRevert(
                    abi.encodeWithSelector(
                        ZerogOrchestratorRoleAlreadyGranted.selector,
                        targets[held],
                        pairs[held].role,
                        pairs[held].grantee
                    )
                );
                this.callAssertNoneGranted();
                assertTrue(vm.revertToState(snapshot), "snapshot restored");
            }
        }
    }

    /// @notice A grant held on the other stand-in, not its own target, is not held.
    function testAssertNoneGrantedPassesWhenAGrantIsHeldOnlyOnTheOtherContract() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 chainIndex = 0; chainIndex < chainIds.length; chainIndex++) {
            for (uint256 misplaced = 0; misplaced < 5; misplaced++) {
                uint256 snapshot = vm.snapshotState();
                (address[] memory targets, RoleGrant[] memory pairs) = standIns(chainIds[chainIndex]);
                address other = misplaced < 3 ? targets[3] : targets[0];
                GrantableAccessControl(other).grant(pairs[misplaced].role, pairs[misplaced].grantee);
                this.callAssertNoneGranted();
                assertTrue(vm.revertToState(snapshot), "snapshot restored");
            }
        }
    }

    /// @notice For any held subset on any deployment chain, `assertNoneGranted` passes exactly when none is held and
    /// otherwise names the first held grant in batch order.
    function testAssertNoneGrantedNamesTheFirstHeldGrant(uint256 chainSeed, uint256 heldMask) external {
        heldMask = heldMask & ALL_HELD;
        (address[] memory targets, RoleGrant[] memory pairs) = standIns(deploymentChain(chainSeed));
        hold(targets, pairs, heldMask);
        if (heldMask != 0) {
            uint256 first = 0;
            while ((heldMask >> first) & 1 == 0) first++;
            vm.expectRevert(
                abi.encodeWithSelector(
                    ZerogOrchestratorRoleAlreadyGranted.selector,
                    targets[first],
                    pairs[first].role,
                    pairs[first].grantee
                )
            );
        }
        this.callAssertNoneGranted();
    }
}
