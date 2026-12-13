// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {DeploySuite} from "rain-deploy-0.1.59/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration, LocalDeployContext} from "rain-deploy-0.1.59/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployMemory} from "rain-deploy-0.1.59/src/lib/LibRainDeployMemory.sol";
import {MIGRATION_HEAD_GENESIS} from "rain-deploy-0.1.59/src/interface/IMigrationRegistryV5.sol";
import {LibMigrationRegistry} from "rain-deploy-0.1.59/src/lib/LibMigrationRegistry.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.59/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.59/src/lib/LibRegistryAuthority.sol";
import {SafeTx} from "rain-deploy-0.1.59/src/lib/LibSafeTx.sol";
import {LibSafeFork} from "rain-deploy-0.1.59/src/lib/LibSafeFork.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.59/src/lib/LibSafeTxBuilderJson.sol";

import {SafeNotAuthoriserInitialAdminDelegate} from "../../script/20261130-bind-authoriser-initial-admin.s.sol";
import {bindOrchestratorConfigDeclaration} from "../../script/20261113-bind-orchestrator-config.s.sol";
import {BindAuthoriserInitialAdminHarness} from "./BindAuthoriserInitialAdminHarness.sol";
import {BuildSuitesHarness} from "./BuildSuitesHarness.sol";
import {DeployPreDeployCheckHarness} from "./DeployPreDeployCheckHarness.sol";
import {RevokeServiceSignerDepositWithdrawFixture} from "./RevokeServiceSignerDepositWithdrawFixture.sol";
import {
    StoxOffchainAssetReceiptVaultAuthorizerV1
} from "../../src/concrete/authorize/StoxOffchainAssetReceiptVaultAuthorizerV1.sol";
import {LibAuthoriserClone} from "../../src/lib/LibAuthoriserClone.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations, UnexpectedMigrationLine} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibTestConfigRegistryDelegates} from "../lib/LibTestConfigRegistryDelegates.sol";
import {LibTestPreBackfillFork} from "../lib/LibTestPreBackfillFork.sol";
import {StoxAuthorizerInitTest} from "../lib/StoxAuthorizerInitTest.sol";

/// @title BindAuthoriserInitialAdminTest
/// @notice The bind on every deployment network but 0G at its pinned
/// pre-backfill block, with the root line advanced through the orchestrator
/// config record and the root's unscoped approval of the Safe written on the
/// fork, then the authoriser clone deployed against the binding. The expected
/// admin is the timelock derived from the chain's Safe.
contract BindAuthoriserInitialAdminTest is
    RevokeServiceSignerDepositWithdrawFixture,
    StoxAuthorizerInitTest,
    DeployPreDeployCheckHarness
{
    bytes internal sAuthoriserSuite;
    bytes internal sNetworks;

    function setUp() external {
        sAuthoriserSuite = abi.encode(new BuildSuitesHarness().authoriserSuite());
        sNetworks = abi.encode(this.deployNetworkConfigs());
    }

    function onChain(string memory message) internal view returns (string memory) {
        return string.concat(vm.toString(block.chainid), ": ", message);
    }

    function networkConfig() internal view returns (SupportedNetwork memory) {
        SupportedNetwork[] memory networks = abi.decode(sNetworks, (SupportedNetwork[]));
        for (uint256 i = 0; i < networks.length; i++) {
            if (networks[i].chainId == block.chainid) return networks[i];
        }
        revert(onChain("not a deploy network"));
    }

    /// @notice The authoriser clone deploy against the bound admin: the deploy
    /// check accepts it, the clone lands at its one address with the admin
    /// holding every `_ADMIN` role, and the check accepts the landed clone.
    function assertAuthoriserCloneDeploys(LocalDeployContext memory ctx, address admin) internal {
        DeploySuite memory suite = abi.decode(sAuthoriserSuite, (DeploySuite));
        SupportedNetwork memory network = networkConfig();
        address clone = LibAuthoriserClone.cloneDeployedAddress();
        assertEq(clone.code.length, 0, onChain("clone undeployed"));
        this.exposedPreDeployCheck(suite, network);
        ctx.network = network.name;
        deployLocallyOnChain(ctx, suite);
        assertEq(clone.code, suite.storedRuntimeCode, onChain("clone runtime code"));
        assertHoldsEveryAdminRoleOnly(StoxOffchainAssetReceiptVaultAuthorizerV1(clone), admin);
        this.exposedPreDeployCheck(suite, network);
    }

    function assertBundle(LocalDeployContext memory ctx, string memory network) internal returns (address) {
        LibTestPreBackfillFork.select(vm, network);
        BindAuthoriserInitialAdminHarness script = new BindAuthoriserInitialAdminHarness(network);
        address safe = LibSafeInvariants.safeForChainId(block.chainid);
        address timelock = LibTimelockInvariants.expectedTimelockAddress(safe);
        bytes32 id = LibStoxMigrations.BIND_AUTHORISER_INITIAL_ADMIN;
        LibTestConfigRegistryDelegates.approveUnscoped(vm, safe);

        vm.expectRevert(abi.encodeWithSelector(UnexpectedMigrationLine.selector, MIGRATION_HEAD_GENESIS));
        script.callPreflight();
        advanceRootLineToOrchestratorConfigOnto();
        vm.expectRevert(
            abi.encodeWithSelector(
                UnexpectedMigrationLine.selector, LibStoxMigrations.HAND_SAFE_OWNED_BASE_VAULTS_TO_TIMELOCK
            )
        );
        script.callPreflight();
        writeRecord(bindOrchestratorConfigDeclaration());

        uint256 preRun = vm.snapshotState();
        script.run();
        vm.revertToState(preRun);

        string memory artifactPath = script.callArtifactPath();
        script.verify(artifactPath);

        (, address artifactSafe, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(artifactPath));
        assertEq(artifactSafe, safe, onChain("artifact Safe"));
        LibSafeFork.executeBundle(vm, Safe(payable(safe)), txs);

        assertEq(LibStoxConfig.authoriserInitialAdmin(), timelock, onChain("bound admin"));
        assertEq(LibStoxMigrations.applied(id), block.timestamp, onChain("record moment"));
        assertEq(LibStoxMigrations.head(), id, onChain("line head"));
        assertEq(
            LibMigrationRegistry.appliedOntoV5(LibRegistryAuthority.ROOT_AUTHORITY, LibStoxMigrations.NAMESPACE, id),
            LibStoxMigrations.BIND_ORCHESTRATOR_CONFIG,
            onChain("record onto")
        );
        assertEq(
            LibMigrationRegistry.appliedByV5(LibRegistryAuthority.ROOT_AUTHORITY, LibStoxMigrations.NAMESPACE, id),
            safe,
            onChain("record writer")
        );

        vm.expectRevert(abi.encodeWithSelector(UnexpectedMigrationLine.selector, id));
        script.callPreflight();

        assertAuthoriserCloneDeploys(ctx, timelock);
        return timelock;
    }

    function orchestratorConfigRecordedWithoutUnscopedApproval(string memory tag)
        internal
        returns (BindAuthoriserInitialAdminHarness, address)
    {
        LibTestPreBackfillFork.select(vm, LibStoxDeployNetworks.HYPEREVM);
        BindAuthoriserInitialAdminHarness script = new BindAuthoriserInitialAdminHarness(tag);
        address safe = LibSafeInvariants.safeForChainId(block.chainid);
        advanceRootLineToOrchestratorConfigOnto();
        writeRecord(bindOrchestratorConfigDeclaration());
        LibTestConfigRegistryDelegates.revokeUnscoped(vm, safe);
        return (script, safe);
    }

    function testBindLandsFromASafeTheRootApprovesForTheNameAlone() external {
        (BindAuthoriserInitialAdminHarness script, address safe) =
            orchestratorConfigRecordedWithoutUnscopedApproval("scoped");
        LibTestConfigRegistryDelegates.approve(vm, LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME, safe);
        script.callPreflight();
        LibSafeFork.executeBundle(vm, Safe(payable(safe)), script.callAuthorBundle());
        script.callAssertPostState();
    }

    function testPreflightRefusesASafeTheRootDoesNotApproveAsBinder() external {
        (BindAuthoriserInitialAdminHarness script, address safe) =
            orchestratorConfigRecordedWithoutUnscopedApproval("unapproved");
        vm.expectRevert(abi.encodeWithSelector(SafeNotAuthoriserInitialAdminDelegate.selector, safe));
        script.callPreflight();
    }

    function testPreflightRefusesASafeTheRootApprovesOnlyForAnotherName() external {
        (BindAuthoriserInitialAdminHarness script, address safe) =
            orchestratorConfigRecordedWithoutUnscopedApproval("other-name");
        LibTestConfigRegistryDelegates.approve(vm, LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, safe);
        vm.expectRevert(abi.encodeWithSelector(SafeNotAuthoriserInitialAdminDelegate.selector, safe));
        script.callPreflight();
    }

    /// Base's timelock differs from the other chains', so a constant admin binds the wrong one somewhere.
    function testBindBundleOnEveryDeploymentNetwork() external {
        string[] memory networks = LibStoxDeployNetworks.networksBeforeZerog();
        address[] memory bound = new address[](networks.length);
        address baseAdmin;
        LocalDeployContext memory ctx =
            LocalDeployContext({d: declaration(), index: LibRainDeployDeclaration.emptyIndex(), vm: vm, network: ""});
        LibRainDeployDeclaration.buildIndex(ctx.d, ctx.index);
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
            bound[i] = assertBundle(ctx, networks[i]);
            LibRainDeployMemory.reclaim(pointer);
            if (block.chainid == LibSafeInvariants.BASE_CHAIN_ID) baseAdmin = bound[i];
        }
        assertTrue(baseAdmin != address(0), "Base bound");
        uint256 others = 0;
        for (uint256 i = 0; i < bound.length; i++) {
            if (bound[i] == baseAdmin) continue;
            others++;
        }
        assertEq(others, networks.length - 1, "Base's admin is Base's alone");
    }

    function testArtifactIsTheChainsJsonUnderOut() external {
        BindAuthoriserInitialAdminHarness script = new BindAuthoriserInitialAdminHarness("path");
        SupportedNetwork[] memory networks =
            LibRainDeploy.declaredNetworkConfigs(LibStoxDeployNetworks.deploymentNetworks());
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            assertEq(
                script.callScriptArtifactPath(),
                string.concat("out/20261130-bind-authoriser-initial-admin-", vm.toString(networks[i].chainId), ".json")
            );
        }
    }
}
