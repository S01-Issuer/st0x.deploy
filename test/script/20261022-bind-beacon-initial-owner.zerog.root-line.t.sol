// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.43/src/interface/IConfigRegistryV5.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.43/src/lib/LibRegistryAuthority.sol";
import {SafeTx} from "rain-deploy-0.1.43/src/lib/LibSafeTx.sol";
import {ITimelockControllerState, LibTimelockController} from "rain-deploy-0.1.43/src/lib/LibTimelockController.sol";

import {
    BeaconInitialOwnerBindingMismatch,
    SafeNotBeaconInitialOwnerDelegate
} from "../../script/20261022-bind-beacon-initial-owner.s.sol";
import {LibProdDeployCurrent} from "../../src/generated/LibProdDeployCurrent.sol";
import {RootNameBoundToOther} from "../../src/lib/LibRootConfigBinding.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibTestBeaconInitialOwnerBind} from "../lib/LibTestBeaconInitialOwnerBind.sol";
import {LibTestConfigRegistryDelegates} from "../lib/LibTestConfigRegistryDelegates.sol";
import {IRecordScriptHooks} from "../lib/RootLineRecordScriptTest.sol";
import {BindBeaconInitialOwnerHarness} from "./BindBeaconInitialOwnerHarness.sol";
import {ZerogRootLineScriptTest} from "./ZerogRootLineScriptTest.sol";

/// @title BindBeaconInitialOwnerZerogRootLineTest
/// @notice The bind on 0G, onto the 0G orchestrator roles' execution record, with the root's unscoped approval of the
/// Safe written on the fork: binds the name to the suite timelock unless the root already bound it to that, and
/// refuses it bound to anything else. The suite timelock has no code on 0G, so its state is checked only once it has.
contract BindBeaconInitialOwnerZerogRootLineTest is ZerogRootLineScriptTest {
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new BindBeaconInitialOwnerHarness("zerog-root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.BIND_BEACON_INITIAL_OWNER;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.EXECUTE_ZEROG_ORCHESTRATOR_ROLES;
    }

    function landBeforeOnto() internal override {
        super.landBeforeOnto();
        LibTestConfigRegistryDelegates.approveUnscoped(vm, safeAddress());
    }

    function suiteTimelock() internal pure returns (address) {
        return LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK;
    }

    function expectedZerogBundle() internal view override returns (SafeTx[] memory) {
        SafeTx[] memory txs = new SafeTx[](2);
        txs[0] = SafeTx({
            to: address(CONFIG_REGISTRY),
            value: 0,
            data: abi.encodeCall(
                IConfigRegistryV5.registerV5,
                (
                    LibRegistryAuthority.ROOT_AUTHORITY,
                    LibStoxConfig.BEACON_INITIAL_OWNER_NAME,
                    "address",
                    abi.encode(suiteTimelock()),
                    ""
                )
            ),
            operation: Enum.Operation.Call
        });
        txs[1] = LibStoxMigrations.recordTx(declared());
        return txs;
    }

    function testZerogSuiteTimelockHasNoCode() external view {
        assertEq(suiteTimelock().code.length, 0, "no suite timelock on 0G");
    }

    function testZerogBundleBindsTheSuiteTimelock() external {
        assertFalse(rootBound(LibStoxConfig.BEACON_INITIAL_OWNER_NAME), "unbound before");
        sScript.callPreflight();
        executeBundle();
        assertEq(LibStoxConfig.beaconInitialOwner(), suiteTimelock(), "bound to the suite timelock");
        sScript.callAssertPostState();
    }

    /// The root bound the suite timelock already, so the bundle is the record alone and the Safe needs no approval.
    function testZerogNameBoundToTheSuiteTimelockIsTheRecordAlone() external {
        bindAsRoot(LibStoxConfig.BEACON_INITIAL_OWNER_NAME, suiteTimelock());
        LibTestConfigRegistryDelegates.revokeUnscoped(vm, safeAddress());
        sScript.callPreflight();
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 1, "record alone");
        assertEq(txs[0].data, LibStoxMigrations.recordTx(declared()).data, "record calldata");
        uint256 boundAt = block.timestamp;
        vm.warp(boundAt + 1);
        executeBundle();
        (, uint256 registeredAt,) =
            CONFIG_REGISTRY.getV5(LibRegistryAuthority.ROOT_AUTHORITY, LibStoxConfig.BEACON_INITIAL_OWNER_NAME);
        assertEq(registeredAt, boundAt, "binding untouched");
        assertEq(LibStoxMigrations.head(), declaredId(), "recorded");
        sScript.callAssertPostState();
    }

    function testFuzzZerogNameBoundToAnotherIsRefused(address other) external {
        vm.assume(other != suiteTimelock());
        bindAsRoot(LibStoxConfig.BEACON_INITIAL_OWNER_NAME, other);
        bytes memory refusal = abi.encodeWithSelector(
            RootNameBoundToOther.selector, LibStoxConfig.BEACON_INITIAL_OWNER_NAME, abi.encode(other), block.timestamp
        );
        vm.expectRevert(refusal);
        sScript.callPreflight();
        vm.expectRevert(refusal);
        sScript.callAuthorBundle();
    }

    function testZerogPreflightRefusesASafeTheRootDoesNotApproveAsBinder() external {
        LibTestConfigRegistryDelegates.revokeUnscoped(vm, safeAddress());
        vm.expectRevert(abi.encodeWithSelector(SafeNotBeaconInitialOwnerDelegate.selector, safeAddress()));
        sScript.callPreflight();
    }

    function testFuzzZerogPostStateRefusesTheNameReboundToAnother(address other) external {
        vm.assume(other != suiteTimelock());
        executeBundle();
        sScript.callAssertPostState();
        vm.warp(block.timestamp + 1);
        bindAsRoot(LibStoxConfig.BEACON_INITIAL_OWNER_NAME, other);
        vm.expectRevert(
            abi.encodeWithSelector(BeaconInitialOwnerBindingMismatch.selector, abi.encode(other), block.timestamp)
        );
        sScript.callAssertPostState();
    }

    /// Once the suite timelock is deployed on 0G, the pre-flight checks its state.
    function testZerogPreflightChecksTheSuiteTimelockOnceItHasCode() external {
        assertEq(
            LibTestBeaconInitialOwnerBind.deployTimelock(vm, safeAddress()), suiteTimelock(), "suite timelock address"
        );
        sScript.callPreflight();
        vm.mockCall(suiteTimelock(), abi.encodeCall(ITimelockControllerState.getMinDelay, ()), abi.encode(uint256(1)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockMinDelayMismatch.selector,
                suiteTimelock(),
                LibTimelockInvariants.TIMELOCK_MIN_DELAY,
                1
            )
        );
        sScript.callPreflight();
    }
}
