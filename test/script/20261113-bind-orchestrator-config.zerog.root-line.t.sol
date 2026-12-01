// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.43/src/interface/IConfigRegistryV5.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.43/src/lib/LibRegistryAuthority.sol";
import {SafeTx} from "rain-deploy-0.1.43/src/lib/LibSafeTx.sol";
import {ITimelockControllerState, LibTimelockController} from "rain-deploy-0.1.43/src/lib/LibTimelockController.sol";

import {
    OrchestratorBeaconCodehashMismatch,
    OrchestratorConfigBindingMismatch,
    SafeNotOrchestratorConfigDelegate
} from "../../script/20261113-bind-orchestrator-config.s.sol";
import {LibProdDeployCurrent} from "../../src/generated/LibProdDeployCurrent.sol";
import {LibProdOrchestratorParams} from "../../src/lib/LibProdOrchestratorParams.sol";
import {RootNameBoundToOther} from "../../src/lib/LibRootConfigBinding.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibTestBeaconInitialOwnerBind} from "../lib/LibTestBeaconInitialOwnerBind.sol";
import {LibTestConfigRegistryDelegates} from "../lib/LibTestConfigRegistryDelegates.sol";
import {LibTestOrchestratorConfigBind} from "../lib/LibTestOrchestratorConfigBind.sol";
import {IRecordScriptHooks} from "../lib/RootLineRecordScriptTest.sol";
import {BindOrchestratorConfigHarness} from "./BindOrchestratorConfigHarness.sol";
import {ZerogRootLineScriptTest} from "./ZerogRootLineScriptTest.sol";

/// @title BindOrchestratorConfigZerogRootLineTest
/// @notice The orchestrator config bind on 0G, onto the tQSEP record of the walked line, with the root's unscoped
/// approval of the Safe from the walk: binds the orchestrator beacon name to the current-source beacon and the initial
/// admin name to the suite timelock, each unless the root already bound it to that, and refuses either bound to
/// anything else. Neither the beacon nor the suite timelock has code on 0G, so each is checked only once it has.
contract BindOrchestratorConfigZerogRootLineTest is ZerogRootLineScriptTest {
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new BindOrchestratorConfigHarness("zerog-root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.BIND_ORCHESTRATOR_CONFIG;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER;
    }

    function beacon() internal pure returns (address) {
        return LibProdOrchestratorParams.orchestratorParams().beacon;
    }

    function suiteTimelock() internal pure returns (address) {
        return LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK;
    }

    function nameAndValue(bool beaconName) internal pure returns (bytes32, address) {
        return beaconName
            ? (LibStoxConfig.ORCHESTRATOR_BEACON_NAME, beacon())
            : (LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, suiteTimelock());
    }

    function registerTx(bytes32 name, address value) internal pure returns (SafeTx memory) {
        return SafeTx({
            to: address(CONFIG_REGISTRY),
            value: 0,
            data: abi.encodeCall(
                IConfigRegistryV5.registerV5,
                (LibRegistryAuthority.ROOT_AUTHORITY, name, "address", abi.encode(value), "")
            ),
            operation: Enum.Operation.Call
        });
    }

    function expectedZerogBundle() internal view override returns (SafeTx[] memory) {
        SafeTx[] memory txs = new SafeTx[](3);
        txs[0] = registerTx(LibStoxConfig.ORCHESTRATOR_BEACON_NAME, beacon());
        txs[1] = registerTx(LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, suiteTimelock());
        txs[2] = LibStoxMigrations.recordTx(declared());
        return txs;
    }

    function testZerogCurrentSourceOrchestratorHasNoCode() external view {
        assertEq(beacon().code.length, 0, "no current-source orchestrator beacon on 0G");
        assertEq(suiteTimelock().code.length, 0, "no suite timelock on 0G");
    }

    function testZerogBundleBindsTheBeaconAndTheSuiteTimelock() external {
        assertFalse(rootBound(LibStoxConfig.ORCHESTRATOR_BEACON_NAME), "beacon unbound before");
        assertFalse(rootBound(LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME), "initial admin unbound before");
        sScript.callPreflight();
        executeBundle();
        assertEq(LibTestOrchestratorConfigBind.boundBeacon(), beacon(), "beacon bound");
        assertEq(LibStoxConfig.orchestratorInitialAdmin(), suiteTimelock(), "initial admin bound");
        sScript.callAssertPostState();
    }

    /// The root bound one name to its value already: the bundle binds the other then records, and the Safe needs
    /// approval for the other alone.
    function testZerogOneNameBoundIsTheOtherBindThenTheRecord(bool beaconName) external {
        (bytes32 boundName, address boundValue) = nameAndValue(beaconName);
        (bytes32 otherName, address otherValue) = nameAndValue(!beaconName);
        bindAsRoot(boundName, boundValue);
        LibTestConfigRegistryDelegates.revokeUnscoped(vm, safeAddress());
        LibTestConfigRegistryDelegates.approve(vm, otherName, safeAddress());
        sScript.callPreflight();
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 2, "the other bind then the record");
        assertEq(txs[0].data, registerTx(otherName, otherValue).data, "the other bind");
        assertEq(txs[1].data, LibStoxMigrations.recordTx(declared()).data, "record calldata");
        executeBundle();
        sScript.callAssertPostState();
    }

    /// The root bound both names to their values already: the bundle is the record alone and the Safe needs no
    /// approval.
    function testZerogBothNamesBoundIsTheRecordAlone() external {
        bindAsRoot(LibStoxConfig.ORCHESTRATOR_BEACON_NAME, beacon());
        bindAsRoot(LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, suiteTimelock());
        LibTestConfigRegistryDelegates.revokeUnscoped(vm, safeAddress());
        sScript.callPreflight();
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 1, "record alone");
        assertEq(txs[0].data, LibStoxMigrations.recordTx(declared()).data, "record calldata");
        uint256 boundAt = block.timestamp;
        vm.warp(boundAt + 1);
        executeBundle();
        (, uint256 beaconBoundAt,) =
            CONFIG_REGISTRY.getV5(LibRegistryAuthority.ROOT_AUTHORITY, LibStoxConfig.ORCHESTRATOR_BEACON_NAME);
        (, uint256 adminBoundAt,) =
            CONFIG_REGISTRY.getV5(LibRegistryAuthority.ROOT_AUTHORITY, LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME);
        assertEq(beaconBoundAt, boundAt, "beacon binding untouched");
        assertEq(adminBoundAt, boundAt, "initial admin binding untouched");
        assertEq(LibStoxMigrations.head(), declaredId(), "recorded");
        sScript.callAssertPostState();
    }

    function testFuzzZerogEitherNameBoundToAnotherIsRefused(bool beaconName, address other) external {
        (bytes32 name, address value) = nameAndValue(beaconName);
        vm.assume(other != value);
        bindAsRoot(name, other);
        bytes memory refusal =
            abi.encodeWithSelector(RootNameBoundToOther.selector, name, abi.encode(other), block.timestamp);
        vm.expectRevert(refusal);
        sScript.callPreflight();
        vm.expectRevert(refusal);
        sScript.callAuthorBundle();
    }

    function testZerogPreflightRefusesASafeTheRootDoesNotApproveAsBinder() external {
        LibTestConfigRegistryDelegates.revokeUnscoped(vm, safeAddress());
        vm.expectRevert(
            abi.encodeWithSelector(
                SafeNotOrchestratorConfigDelegate.selector, LibStoxConfig.ORCHESTRATOR_BEACON_NAME, safeAddress()
            )
        );
        sScript.callPreflight();
    }

    function testFuzzZerogPostStateRefusesEitherNameReboundToAnother(bool beaconName, address other) external {
        (bytes32 name, address value) = nameAndValue(beaconName);
        vm.assume(other != value);
        executeBundle();
        sScript.callAssertPostState();
        vm.warp(block.timestamp + 1);
        bindAsRoot(name, other);
        vm.expectRevert(
            abi.encodeWithSelector(OrchestratorConfigBindingMismatch.selector, name, abi.encode(other), block.timestamp)
        );
        sScript.callAssertPostState();
    }

    /// Once the beacon has code on 0G, the pre-flight requires its pinned codehash.
    function testZerogPreflightChecksTheBeaconOnceItHasCode() external {
        LibTestOrchestratorConfigBind.deployBeacon(vm);
        assertEq(beacon().codehash, LibProdDeployCurrent.ST0X_ORCHESTRATOR_BEACON_CODEHASH, "pinned beacon");
        sScript.callPreflight();
        vm.etch(beacon(), hex"00");
        vm.expectRevert(
            abi.encodeWithSelector(
                OrchestratorBeaconCodehashMismatch.selector,
                beacon(),
                LibProdDeployCurrent.ST0X_ORCHESTRATOR_BEACON_CODEHASH,
                keccak256(hex"00")
            )
        );
        sScript.callPreflight();
    }

    /// Once the suite timelock has code on 0G, the pre-flight checks its state.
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
