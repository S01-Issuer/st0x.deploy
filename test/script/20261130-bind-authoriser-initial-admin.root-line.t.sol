// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.43/src/interface/IConfigRegistryV5.sol";
import {LibConfigRegistry} from "rain-deploy-0.1.43/src/lib/LibConfigRegistry.sol";
import {LibConfigRegistryDeploy} from "rain-deploy-0.1.43/src/lib/LibConfigRegistryDeploy.sol";
import {SafeTx} from "rain-deploy-0.1.43/src/lib/LibSafeTx.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.43/src/lib/LibRegistryAuthority.sol";
import {LibSafe} from "rain-deploy-0.1.43/src/lib/LibSafe.sol";
import {ITimelockControllerState, LibTimelockController} from "rain-deploy-0.1.43/src/lib/LibTimelockController.sol";
import {
    INITIAL_ADMIN_VALUE_TYPE_HASH,
    NonCanonicalInitialAdmin
} from "rain-vats-0.2.25/src/concrete/authorize/OffchainAssetReceiptVaultAuthorizerV1.sol";

import {AuthoriserInitialAdminBindingMismatch} from "../../script/20261130-bind-authoriser-initial-admin.s.sol";
import {bindOrchestratorConfigDeclaration} from "../../script/20261113-bind-orchestrator-config.s.sol";
import {
    scheduleRevokeServiceSignerDeclaration
} from "../../script/20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol";
import {
    executeRevokeServiceSignerDeclaration
} from "../../script/20261109-execute-revoke-service-signer-deposit-withdraw.s.sol";
import {qsepSetFleetAuthoriserDeclaration} from "../../script/20261111-qsep-set-fleet-authoriser.s.sol";
import {BindAuthoriserInitialAdminHarness} from "./BindAuthoriserInitialAdminHarness.sol";
import {RevokeServiceSignerDepositWithdrawFixture} from "./RevokeServiceSignerDepositWithdrawFixture.sol";
import {LibProdDeployCurrent} from "../../src/generated/LibProdDeployCurrent.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibTestConfigRegistryDelegates} from "../lib/LibTestConfigRegistryDelegates.sol";
import {LibTestPreBackfillFork} from "../lib/LibTestPreBackfillFork.sol";
import {IRecordScriptHooks, RootLineRecordScriptTest} from "../lib/RootLineRecordScriptTest.sol";

/// @title BindAuthoriserInitialAdminRootLineTest
/// @notice The bind on HyperEVM at its pinned pre-backfill block, with the
/// root line advanced through the tQSEP record and the root's unscoped approval
/// of the Safe written on the fork, onto the orchestrator config record.
contract BindAuthoriserInitialAdminRootLineTest is RevokeServiceSignerDepositWithdrawFixture, RootLineRecordScriptTest {
    IConfigRegistryV5 internal constant CONFIG_REGISTRY =
        IConfigRegistryV5(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);

    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new BindAuthoriserInitialAdminHarness("root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.BIND_AUTHORISER_INITIAL_ADMIN;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.BIND_ORCHESTRATOR_CONFIG;
    }

    function landBeforeOnto() internal override {
        LibTestPreBackfillFork.select(vm, LibStoxDeployNetworks.HYPEREVM);
        advanceRootLineToRevokeSchedule();
        writeRecord(scheduleRevokeServiceSignerDeclaration());
        writeRecord(executeRevokeServiceSignerDeclaration());
        writeRecord(qsepSetFleetAuthoriserDeclaration());
        LibTestConfigRegistryDelegates.approveUnscoped(vm, safeAddress());
    }

    function landOnto() internal override {
        writeRecord(bindOrchestratorConfigDeclaration());
    }

    function timelock() internal view returns (address) {
        return LibTimelockInvariants.timelockForChainId(block.chainid);
    }

    function bindValue(string memory valueType, bytes memory value) internal {
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        CONFIG_REGISTRY.registerV5(
            LibRegistryAuthority.ROOT_AUTHORITY, LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME, valueType, value, ""
        );
    }

    function bind(address admin) internal {
        bindValue("address", abi.encode(admin));
    }

    function executeProvenBundle() internal {
        executeBundle();
        sScript.callAssertPostState();
    }

    function expectMismatch(address bound) internal {
        vm.expectRevert(abi.encodeWithSelector(AuthoriserInitialAdminBindingMismatch.selector, bound, timelock()));
    }

    function testPostStateRefusesAnotherAdmin() external {
        address other = address(0xBEEF);
        executeProvenBundle();
        bind(other);
        expectMismatch(other);
        sScript.callAssertPostState();
    }

    function testFuzzPostStateRefusesAnyOtherAdmin(address other) external {
        vm.assume(other != timelock());
        executeProvenBundle();
        bind(other);
        expectMismatch(other);
        sScript.callAssertPostState();
    }

    /// Base's timelock is another chain's admin here.
    function testPostStateRefusesBasesTimelock() external {
        address base = LibTimelockInvariants.timelockForChainId(LibSafeInvariants.BASE_CHAIN_ID);
        assertTrue(base != timelock(), "Base's timelock differs");
        executeProvenBundle();
        bind(base);
        expectMismatch(base);
        sScript.callAssertPostState();
    }

    function testPostStateRefusesTheCandidateGovernanceTimelock() external {
        executeProvenBundle();
        bind(LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK);
        expectMismatch(LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK);
        sScript.callAssertPostState();
    }

    function testPostStateRefusesTheAdminBoundAsAnotherType() external {
        executeProvenBundle();
        bindValue("uint256", abi.encode(timelock()));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibConfigRegistry.ValueTypeMismatch.selector,
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME,
                INITIAL_ADMIN_VALUE_TYPE_HASH,
                keccak256("uint256")
            )
        );
        sScript.callAssertPostState();
    }

    function testFuzzPostStateRefusesDirtyUpperBitsOverTheTimelock(uint96 dirty) external {
        vm.assume(dirty != 0);
        executeProvenBundle();
        bindValue("address", abi.encode(uint256(uint160(timelock())) | (uint256(dirty) << 160)));
        vm.expectRevert(
            abi.encodeWithSelector(
                NonCanonicalInitialAdmin.selector,
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME
            )
        );
        sScript.callAssertPostState();
    }

    function testPostStateRefusesTheBundleWithoutItsBind() external {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 2, "bundle length");
        vm.expectRevert(
            abi.encodeWithSelector(
                IConfigRegistryV5.NameNotRegistered.selector,
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME
            )
        );
        sScript.callAssertPostState();
    }

    function testPreflightRefusesAnUnpinnedRegistry() external {
        vm.etch(address(CONFIG_REGISTRY), hex"00");
        vm.expectRevert(
            abi.encodeWithSelector(
                LibConfigRegistry.UnexpectedConfigRegistryCodeHash.selector,
                LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_CODEHASH,
                keccak256(hex"00")
            )
        );
        sScript.callPreflight();
    }

    function testPostStateRefusesADriftedSafe() external {
        executeProvenBundle();
        vm.mockCall(safeAddress(), abi.encodeCall(OwnerManager.getThreshold, ()), abi.encode(uint256(4)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeThresholdMismatch.selector,
                safeAddress(),
                LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD,
                4
            )
        );
        sScript.callAssertPostState();
    }

    function testPreflightRefusesASafeOffPolicy() external {
        vm.mockCall(safeAddress(), abi.encodeCall(OwnerManager.getThreshold, ()), abi.encode(uint256(1)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeThresholdMismatch.selector,
                safeAddress(),
                LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD,
                1
            )
        );
        sScript.callPreflight();
    }

    /// The chain's own timelock, not the candidate suite timelock, is the one checked.
    function testPreflightRefusesTheChainsTimelockOffState() external {
        address chainTimelock = timelock();
        assertTrue(chainTimelock != LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK, "not the candidate timelock");
        vm.mockCall(chainTimelock, abi.encodeCall(ITimelockControllerState.getMinDelay, ()), abi.encode(uint256(1)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockMinDelayMismatch.selector,
                chainTimelock,
                LibTimelockInvariants.TIMELOCK_MIN_DELAY,
                1
            )
        );
        sScript.callPreflight();
    }

    function testArtifactNamesTheBundleForItsSigners() external {
        BindAuthoriserInitialAdminHarness script = BindAuthoriserInitialAdminHarness(address(sScript));
        script.run();
        assertEq(
            vm.parseJsonString(vm.readFile(script.callArtifactPath()), ".meta.name"),
            "ST0x: bind the authoriser initial admin"
        );
    }

    function testBundleIsTheBindThenItsRootLineRecord() external view {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 2, "bundle length");
        assertEq(txs[0].to, address(CONFIG_REGISTRY), "bind target");
        assertEq(txs[0].value, 0, "bind value");
        assertEq(uint8(txs[0].operation), uint8(Enum.Operation.Call), "bind operation");
        assertEq(
            txs[0].data,
            abi.encodeCall(
                IConfigRegistryV5.registerV5,
                (
                    LibRegistryAuthority.ROOT_AUTHORITY,
                    LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME,
                    "address",
                    abi.encode(LibTimelockInvariants.expectedTimelockAddress(safeAddress())),
                    ""
                )
            ),
            "bind calldata"
        );
    }
}
