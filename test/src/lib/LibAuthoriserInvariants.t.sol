// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {
    LibAuthoriserInvariants,
    RoleGrant,
    AuthoriserNotReady,
    UnsupportedChainForAuthoriser,
    ExpectedGrantMissing,
    EuAuthoriserNotReady,
    AuthoriserImplCodehashMismatch
} from "../../../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibTimelockInvariants} from "../../../src/lib/LibTimelockInvariants.sol";
import {AccountStillHoldsRole} from "../../../src/lib/LibTimelockRoleRevoke.sol";
import {
    CERTIFY,
    CONFISCATE_SHARES,
    CONFISCATE_RECEIPT,
    DEPOSIT,
    WITHDRAW
} from "rain-vats-0.2.42/src/abstract/OffchainAssetReceiptVault.sol";
import {SCHEDULE_CORPORATE_ACTION, CANCEL_CORPORATE_ACTION} from "../../../src/lib/LibCorporateAction.sol";
import {LibProdDeployV4} from "../../../src/generated/LibProdDeployV4.sol";
import {LibAuthoriserInvariantsHarness} from "./LibAuthoriserInvariantsHarness.sol";
import {LibUsAuthoriserClone} from "../../../src/lib/LibUsAuthoriserClone.sol";
import {LibLocalProdState} from "../../lib/LibLocalProdState.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {DEPLOYED_ADDRESS as CLONE_FACTORY_0_1_1} from "rain-factory-deploy-0.2.29/src/generated/0_1_1/CloneFactory.sol";
import {
    CERTIFY_ADMIN,
    CONFISCATE_RECEIPT_ADMIN,
    CONFISCATE_SHARES_ADMIN,
    DEPOSIT_ADMIN,
    WITHDRAW_ADMIN
} from "rain-vats-0.2.42/src/concrete/authorize/OffchainAssetReceiptVaultAuthorizerV1.sol";
import {
    SCHEDULE_CORPORATE_ACTION_ADMIN,
    CANCEL_CORPORATE_ACTION_ADMIN
} from "../../../src/concrete/authorize/StoxOffchainAssetReceiptVaultAuthorizerV1.sol";

/// @title LibAuthoriserInvariantsTest
/// @notice The authoriser pins, the chain-to-clone tables, the expected-grant
/// maps, and each `LibAuthoriserInvariants` assertion tripped by a mocked or
/// etched drift.
contract LibAuthoriserInvariantsTest is Test {
    function testEuConfiscationRevokedRejectsWrongCode() external {
        uint256 chainId = LibSafeInvariants.BASE_CHAIN_ID;
        LibLocalProdState.authorisers(vm, chainId);
        address clone = LibAuthoriserInvariants.euAuthoriserForChainId(chainId);
        vm.etch(clone, hex"00");
        LibAuthoriserInvariantsHarness harness = new LibAuthoriserInvariantsHarness();
        vm.expectRevert(abi.encodeWithSelector(EuAuthoriserNotReady.selector, clone));
        harness.callAssertEuConfiscationRevoked(chainId);
    }

    function testEuConfiscationRevokedOnEveryChain() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshot = vm.snapshotState();
            vm.clearMockedCalls();
            LibLocalProdState.authorisers(vm, chainIds[i]);
            LibAuthoriserInvariants.assertEuConfiscationRevoked(chainIds[i]);
            vm.revertToState(snapshot);
        }
    }

    function testEuConfiscationRevokedRejectsEitherRetainedGrant(bool receipt) external {
        uint256 chainId = LibSafeInvariants.BASE_CHAIN_ID;
        LibLocalProdState.authorisers(vm, chainId);
        address clone = LibAuthoriserInvariants.euAuthoriserForChainId(chainId);
        address minter = LibAuthoriserInvariants.GRANTEE_EU_MINTER;
        bytes32 role = receipt ? CONFISCATE_RECEIPT : CONFISCATE_SHARES;
        vm.mockCall(clone, abi.encodeCall(IAccessControl.hasRole, (role, minter)), abi.encode(true));
        LibAuthoriserInvariantsHarness harness = new LibAuthoriserInvariantsHarness();
        vm.expectRevert(abi.encodeWithSelector(AccountStillHoldsRole.selector, minter, role));
        harness.callAssertEuConfiscationRevoked(chainId);
    }

    function testEuConfiscationRevokedRequiresEveryRemainingGrant(uint256 grantIndex) external {
        uint256 chainId = LibSafeInvariants.BASE_CHAIN_ID;
        LibLocalProdState.authorisers(vm, chainId);
        address clone = LibAuthoriserInvariants.euAuthoriserForChainId(chainId);
        RoleGrant[] memory expected = LibAuthoriserInvariants.idealEuGrants(
            LibTimelockInvariants.timelockForChainId(chainId),
            LibAuthoriserInvariants.GRANTEE_EU_MINTER,
            LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C
        );
        RoleGrant memory missing = expected[bound(grantIndex, 0, expected.length - 1)];
        vm.mockCall(clone, abi.encodeCall(IAccessControl.hasRole, (missing.role, missing.grantee)), abi.encode(false));
        LibAuthoriserInvariantsHarness harness = new LibAuthoriserInvariantsHarness();
        vm.expectRevert(abi.encodeWithSelector(ExpectedGrantMissing.selector, clone, missing.role, missing.grantee));
        harness.callAssertEuConfiscationRevoked(chainId);
    }

    /// @notice The four factory-derived clone pins are the first CREATE from
    /// the canonical CloneFactory (nonce 1) on each chain, re-derived here so a
    /// mistyped literal fails fork-free. Base's clone came from a factory with
    /// history and is not derivable.
    function testClonePinsMatchTheFactoryNonceOneDerivation() external pure {
        address derived = vm.computeCreateAddress(CLONE_FACTORY_0_1_1, 1);
        assertEq(LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_ETHEREUM, derived, "ethereum");
        assertEq(LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_HYPEREVM, derived, "hyperevm");
        assertEq(LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_ROBINHOOD, derived, "robinhood");
        assertEq(LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_BSC, derived, "bsc");
        assertNotEq(LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE, derived, "base");
    }

    /// @notice 0G's clone pin is the CloneFactory 0.1.15 open-salt address over
    /// the 0G Safe as initial admin, not the 0.1.1 factory's nonce-1 address
    /// that any first caller of `clone` takes, and not the EU clone.
    function testZerogClonePinIsTheOpenSaltDerivation() external pure {
        address pin = LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_ZEROG;
        assertEq(pin, LibUsAuthoriserClone.cloneDeployedAddress(LibSafeInvariants.ZEROG_CHAIN_ID), "open salt");
        assertNotEq(pin, vm.computeCreateAddress(CLONE_FACTORY_0_1_1, 1), "not the nonce-1 clone");
        assertNotEq(pin, LibAuthoriserInvariants.euAuthoriserForChainId(LibSafeInvariants.ZEROG_CHAIN_ID), "not EU");
    }

    /// @notice The one chain-to-clone table resolves every pinned chain to
    /// its slot and refuses the rest, fork-free.
    function testAuthoriserForChainIdResolvesEveryPinnedChain() external {
        assertEq(
            LibAuthoriserInvariants.authoriserForChainId(LibSafeInvariants.BASE_CHAIN_ID),
            LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE,
            "base"
        );
        assertEq(
            LibAuthoriserInvariants.authoriserForChainId(LibSafeInvariants.ETHEREUM_CHAIN_ID),
            LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_ETHEREUM,
            "ethereum"
        );
        assertEq(
            LibAuthoriserInvariants.authoriserForChainId(LibSafeInvariants.HYPEREVM_CHAIN_ID),
            LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_HYPEREVM,
            "hyperevm"
        );
        assertEq(
            LibAuthoriserInvariants.authoriserForChainId(LibSafeInvariants.ROBINHOOD_CHAIN_ID),
            LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_ROBINHOOD,
            "robinhood"
        );
        assertEq(
            LibAuthoriserInvariants.authoriserForChainId(LibSafeInvariants.BSC_CHAIN_ID),
            LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_BSC,
            "bsc"
        );
        assertEq(
            LibAuthoriserInvariants.authoriserForChainId(LibSafeInvariants.ZEROG_CHAIN_ID),
            LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_ZEROG,
            "zerog"
        );
        LibAuthoriserInvariantsHarness harness = new LibAuthoriserInvariantsHarness();
        vm.expectRevert(abi.encodeWithSelector(UnsupportedChainForAuthoriser.selector, uint256(123456)));
        harness.callAuthoriserForChainId(123456);
    }

    /// @notice A governed chain whose pin has no code here (no fork) is
    /// refused as not ready rather than returned; the pin alone is not
    /// enough.
    function testActiveChainAuthoriserRefusesAPinWithoutCode() external {
        vm.chainId(LibSafeInvariants.ROBINHOOD_CHAIN_ID);
        LibAuthoriserInvariantsHarness harness = new LibAuthoriserInvariantsHarness();
        vm.expectRevert(
            abi.encodeWithSelector(AuthoriserNotReady.selector, LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_ROBINHOOD)
        );
        harness.callActiveChainAuthoriser();
    }

    /// @notice Every deploy network resolves to a nonzero authoriser. The Build
    /// generators write the slot as is, so a chain that joins the deploy list
    /// with an unpinned placeholder fails here instead of publishing zero.
    function testEveryDeploymentNetworkHasAPinnedAuthoriser() external pure {
        SupportedNetwork[] memory networks =
            LibRainDeploy.declaredNetworkConfigs(LibStoxDeployNetworks.deploymentNetworks());
        for (uint256 i = 0; i < networks.length; i++) {
            assertNotEq(LibAuthoriserInvariants.authoriserForChainId(networks[i].chainId), address(0), networks[i].name);
        }
    }

    /// @notice A pin carrying bytecode other than the EIP-1167 clone is
    /// refused: address and code presence are not enough either.
    function testActiveChainAuthoriserRefusesForeignCode() external {
        vm.chainId(LibSafeInvariants.BSC_CHAIN_ID);
        address pin = LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_BSC;
        vm.etch(pin, hex"FE");
        LibAuthoriserInvariantsHarness harness = new LibAuthoriserInvariantsHarness();
        vm.expectRevert(abi.encodeWithSelector(AuthoriserNotReady.selector, pin));
        harness.callActiveChainAuthoriser();
    }

    /// @notice An unpinned chain reverts typed rather than resolving to
    /// another chain's clone.
    function testActiveChainAuthoriserRefusesAnUnknownChain() external {
        vm.chainId(123456);
        LibAuthoriserInvariantsHarness harness = new LibAuthoriserInvariantsHarness();
        vm.expectRevert(abi.encodeWithSelector(UnsupportedChainForAuthoriser.selector, uint256(123456)));
        harness.callActiveChainAuthoriser();
    }

    /// @notice `assertAll` reverts `AuthoriserImplCodehashMismatch` when the
    /// clone's runtime codehash drifts from the pinned EIP-1167 runtime.
    /// Simulated by etching alien bytecode over the pinned clone address.
    function testAssertAllRejectsWrongCodehash() external {
        LibLocalProdState.authorisers(vm, LibSafeInvariants.BASE_CHAIN_ID);
        address clone = LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE;
        vm.etch(clone, hex"600160005260206000f3");
        LibAuthoriserInvariantsHarness harness = new LibAuthoriserInvariantsHarness();
        vm.expectRevert(
            abi.encodeWithSelector(
                AuthoriserImplCodehashMismatch.selector,
                clone,
                LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_CODEHASH,
                clone.codehash
            )
        );
        harness.callAssertAll();
    }

    /// @notice The admin-holder parameterisation: the seven `_ADMIN` entries
    /// track `adminHolder`, the eight operational entries stay split between
    /// the Safe, the service signer and the orchestrator, and the no-arg
    /// Base map is exactly the widest one at Base's Safe and timelock (so no
    /// consumer can drift from the single map).
    function testExpectedGrantsAdminHolderParameterisation() external pure {
        address safe = address(0x5AFE);
        address timelock = address(0x7135);
        RoleGrant[] memory grants = LibAuthoriserInvariants.expectedGrants(safe, timelock);
        assertEq(grants.length, 13);
        for (uint256 i = 0; i < 7; i++) {
            assertEq(grants[i].grantee, timelock, "admin entries must track adminHolder");
        }
        for (uint256 i = 7; i < 10; i++) {
            assertEq(grants[i].grantee, safe, "operational Safe entries must track the Safe");
        }
        assertEq(grants[10].role, keccak256("CERTIFY"));
        assertEq(grants[10].grantee, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C);
        // The orchestrator's vault access: DEPOSIT and WITHDRAW only (no
        // CERTIFY surface), independent of both parameters.
        assertEq(grants[11].role, keccak256("DEPOSIT"));
        assertEq(grants[11].grantee, LibAuthoriserInvariants.GRANTEE_ORCHESTRATOR);
        assertEq(grants[12].role, keccak256("WITHDRAW"));
        assertEq(grants[12].grantee, LibAuthoriserInvariants.GRANTEE_ORCHESTRATOR);

        // The no-arg overload is Base's Safe and Base's timelock.
        RoleGrant[] memory base = LibAuthoriserInvariants.expectedGrants();
        RoleGrant[] memory widened = LibAuthoriserInvariants.expectedGrants(
            LibAuthoriserInvariants.GRANTEE_TOKEN_OWNER_SAFE, LibTimelockInvariants.STOX_GOVERNANCE_TIMELOCK
        );
        assertEq(base.length, widened.length);
        for (uint256 i = 0; i < base.length; i++) {
            assertEq(base[i].role, widened[i].role);
            assertEq(base[i].grantee, widened[i].grantee);
        }
    }

    /// @notice `adminGrants(holder)` is the seven `_ADMIN` roles on `holder`, in order, and nothing else.
    function testAdminGrantsAreTheSevenAdminRolesInOrder(address holder) external pure {
        bytes32[7] memory roles = [
            DEPOSIT_ADMIN,
            WITHDRAW_ADMIN,
            CERTIFY_ADMIN,
            CONFISCATE_SHARES_ADMIN,
            CONFISCATE_RECEIPT_ADMIN,
            SCHEDULE_CORPORATE_ACTION_ADMIN,
            CANCEL_CORPORATE_ACTION_ADMIN
        ];
        RoleGrant[] memory grants = LibAuthoriserInvariants.adminGrants(holder);
        assertEq(grants.length, roles.length, "length");
        assertEq(grants.length, LibAuthoriserInvariants.ADMIN_ROLE_COUNT, "ADMIN_ROLE_COUNT");
        for (uint256 i = 0; i < roles.length; i++) {
            assertEq(grants[i].role, roles[i], "role");
            assertEq(grants[i].grantee, holder, "grantee");
        }
    }

    function assertBeginsWithAdminGrants(RoleGrant[] memory grants, address holder) internal pure {
        RoleGrant[] memory admins = LibAuthoriserInvariants.adminGrants(holder);
        assertGe(grants.length, admins.length, "length");
        for (uint256 i = 0; i < admins.length; i++) {
            assertEq(grants[i].role, admins[i].role, "role");
            assertEq(grants[i].grantee, admins[i].grantee, "grantee");
        }
    }

    /// @notice The US map begins with `adminGrants(adminHolder)`.
    function testExpectedGrantsBeginWithAdminGrants(address safe, address holder) external pure {
        assertBeginsWithAdminGrants(LibAuthoriserInvariants.expectedGrants(safe, holder), holder);
    }

    /// @notice The EU map begins with `adminGrants(adminHolder)`.
    function testExpectedEuGrantsBeginWithAdminGrants(address holder, address minter, address certifier) external pure {
        assertBeginsWithAdminGrants(LibAuthoriserInvariants.expectedEuGrants(holder, minter, certifier), holder);
    }

    /// @notice The ideal EU map is every `_ADMIN` on the holder, the minter's operational roles except both confiscate
    /// roles, and the second certifier: no one holds `CONFISCATE_SHARES` or `CONFISCATE_RECEIPT`.
    function testIdealEuGrantsAreTheEuMapWithoutConfiscators(address holder, address minter, address certifier)
        external
        pure
    {
        RoleGrant[] memory ideal = LibAuthoriserInvariants.idealEuGrants(holder, minter, certifier);
        assertBeginsWithAdminGrants(ideal, holder);
        bytes32[5] memory minterRoles = [DEPOSIT, WITHDRAW, CERTIFY, SCHEDULE_CORPORATE_ACTION, CANCEL_CORPORATE_ACTION];
        assertEq(ideal.length, LibAuthoriserInvariants.ADMIN_ROLE_COUNT + minterRoles.length + 1, "length");
        for (uint256 i = 0; i < minterRoles.length; i++) {
            RoleGrant memory grant = ideal[LibAuthoriserInvariants.ADMIN_ROLE_COUNT + i];
            assertEq(grant.role, minterRoles[i], "minter role");
            assertEq(grant.grantee, minter, "minter");
        }
        RoleGrant memory last = ideal[ideal.length - 1];
        assertEq(last.role, CERTIFY, "certifier role");
        assertEq(last.grantee, certifier, "certifier");
    }

    /// @notice `ORCHESTRATOR_GRANT_INDEX` starts the orchestrator's pairs, and
    /// they end the map.
    function testOrchestratorGrantIndexIsTheOrchestratorsPairs(address safe, address timelock) external pure {
        RoleGrant[] memory grants = LibAuthoriserInvariants.expectedGrants(safe, timelock);
        uint256 at = LibAuthoriserInvariants.ORCHESTRATOR_GRANT_INDEX;
        assertEq(grants.length, at + 2, "orchestrator pairs end the map");
        assertEq(grants[at].grantee, LibAuthoriserInvariants.GRANTEE_ORCHESTRATOR, "deposit grantee");
        assertEq(grants[at + 1].grantee, LibAuthoriserInvariants.GRANTEE_ORCHESTRATOR, "withdraw grantee");
    }

    /// @notice The map without the orchestrator, what 0G's US clone held before the 0G orchestrator roles batch, is
    /// the map's leading pairs in order: everything but the orchestrator's two.
    function testExpectedGrantsWithoutOrchestratorDropsOnlyTheOrchestrator(address safe, address timelock)
        external
        pure
    {
        vm.assume(safe != LibAuthoriserInvariants.GRANTEE_ORCHESTRATOR);
        vm.assume(timelock != LibAuthoriserInvariants.GRANTEE_ORCHESTRATOR);
        RoleGrant[] memory all = LibAuthoriserInvariants.expectedGrants(safe, timelock);
        RoleGrant[] memory without = LibAuthoriserInvariants.expectedGrantsWithoutOrchestrator(safe, timelock);
        assertEq(without.length, LibAuthoriserInvariants.ORCHESTRATOR_GRANT_INDEX, "length");
        assertEq(all.length, without.length + 2, "two dropped");
        for (uint256 i = 0; i < without.length; i++) {
            assertEq(without[i].role, all[i].role, "role");
            assertEq(without[i].grantee, all[i].grantee, "grantee");
            assertNotEq(without[i].grantee, LibAuthoriserInvariants.GRANTEE_ORCHESTRATOR, "no orchestrator");
        }
    }

    /// @notice `assertExpectedGrants(authoriser, safe, adminHolder)` pinpoints
    /// a missing `_ADMIN` on the timelock.
    function testAssertExpectedGrantsWithDistinctAdminHolder() external {
        LibLocalProdState.authorisers(vm, LibSafeInvariants.BASE_CHAIN_ID);
        address clone = LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE;
        address safe = LibAuthoriserInvariants.GRANTEE_TOKEN_OWNER_SAFE;
        address timelock = LibTimelockInvariants.STOX_GOVERNANCE_TIMELOCK;
        LibAuthoriserInvariantsHarness harness = new LibAuthoriserInvariantsHarness();
        RoleGrant[] memory grants = LibAuthoriserInvariants.expectedGrants(safe, timelock);

        vm.mockCall(
            clone, abi.encodeWithSelector(IAccessControl.hasRole.selector, grants[0].role, timelock), abi.encode(false)
        );
        vm.expectRevert(abi.encodeWithSelector(ExpectedGrantMissing.selector, clone, grants[0].role, timelock));
        harness.callAssertExpectedGrants(clone, safe, timelock);
    }

    /// @notice The orchestrator rows are strict like every other row, under
    /// every production chain id alike: a revoked orchestrator `WITHDRAW`
    /// red-lines as `ExpectedGrantMissing` naming the orchestrator. Driven
    /// on local Base state with the chain id switched, so the row state is
    /// the same under each id.
    function testAssertExpectedGrantsRejectsARevokedOrchestratorGrant() external {
        LibLocalProdState.authorisers(vm, LibSafeInvariants.BASE_CHAIN_ID);
        address clone = LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE;
        address orchestrator = LibAuthoriserInvariants.GRANTEE_ORCHESTRATOR;
        LibAuthoriserInvariantsHarness harness = new LibAuthoriserInvariantsHarness();
        vm.mockCall(
            clone,
            abi.encodeWithSelector(IAccessControl.hasRole.selector, keccak256("WITHDRAW"), orchestrator),
            abi.encode(false)
        );
        uint256[5] memory chainIds = [
            LibSafeInvariants.BASE_CHAIN_ID,
            LibSafeInvariants.ETHEREUM_CHAIN_ID,
            LibSafeInvariants.HYPEREVM_CHAIN_ID,
            LibSafeInvariants.ROBINHOOD_CHAIN_ID,
            LibSafeInvariants.BSC_CHAIN_ID
        ];
        for (uint256 i = 0; i < chainIds.length; i++) {
            vm.chainId(chainIds[i]);
            vm.expectRevert(
                abi.encodeWithSelector(ExpectedGrantMissing.selector, clone, keccak256("WITHDRAW"), orchestrator)
            );
            harness.callAssertExpectedGrants(clone);
        }
    }

    /// @notice The minter holds both confiscate roles on `clone`, as live EU clones do; the ideal state lacks them.
    function mockMinterConfiscates(address clone) internal {
        address minter = LibAuthoriserInvariants.GRANTEE_EU_MINTER;
        vm.mockCall(clone, abi.encodeCall(IAccessControl.hasRole, (CONFISCATE_SHARES, minter)), abi.encode(true));
        vm.mockCall(clone, abi.encodeCall(IAccessControl.hasRole, (CONFISCATE_RECEIPT, minter)), abi.encode(true));
    }

    function assertBaseEuGrants(LibAuthoriserInvariantsHarness harness) internal view {
        harness.callAssertExpectedEuGrants(
            LibAuthoriserInvariants.STOX_EU_AUTHORISER_CLONE,
            LibTimelockInvariants.STOX_GOVERNANCE_TIMELOCK,
            LibAuthoriserInvariants.GRANTEE_EU_MINTER
        );
    }

    function testAssertExpectedEuGrantsRejectsMissingServiceSignerCertify() external {
        LibLocalProdState.authorisers(vm, LibSafeInvariants.BASE_CHAIN_ID);
        mockMinterConfiscates(LibAuthoriserInvariants.STOX_EU_AUTHORISER_CLONE);
        address clone = LibAuthoriserInvariants.STOX_EU_AUTHORISER_CLONE;
        address signer = LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C;
        LibAuthoriserInvariantsHarness harness = new LibAuthoriserInvariantsHarness();
        vm.mockCall(clone, abi.encodeCall(IAccessControl.hasRole, (keccak256("CERTIFY"), signer)), abi.encode(false));
        vm.expectRevert(abi.encodeWithSelector(ExpectedGrantMissing.selector, clone, keccak256("CERTIFY"), signer));
        assertBaseEuGrants(harness);
    }

    /// @notice Base's V4 clone with the pinned codehash and the Base map
    /// passes the focused authoriser bundle.
    function testAssertAllPassesOnLocalBase() external {
        LibLocalProdState.authorisers(vm, LibSafeInvariants.BASE_CHAIN_ID);
        LibAuthoriserInvariants.assertAll();
    }

    /// @notice Every chain's pinned EU clone, deployed over the audited
    /// implementation, passes.
    function testAssertEuAuthoriserDeployedOnEveryChain() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshot = vm.snapshotState();
            LibLocalProdState.authorisers(vm, chainIds[i]);
            LibAuthoriserInvariants.assertEuAuthoriserDeployed(chainIds[i]);
            vm.revertToState(snapshot);
        }
    }

    /// @notice Every chain's US clone holding that chain's map passes the
    /// three-argument grant assertion with that chain's Safe and timelock.
    function testAssertExpectedGrantsHoldsOnEveryChain() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshot = vm.snapshotState();
            vm.clearMockedCalls();
            LibLocalProdState.authorisers(vm, chainIds[i]);
            address authoriser = LibAuthoriserInvariants.authoriserForChainId(chainIds[i]);
            address safe = LibSafeInvariants.safeForChainId(chainIds[i]);
            address timelock = LibTimelockInvariants.timelockForChainId(chainIds[i]);
            LibAuthoriserInvariants.assertExpectedGrants(authoriser, safe, timelock);
            vm.revertToState(snapshot);
        }
    }

    /// @notice Every chain's EU clone holding the EU map passes with that
    /// chain's timelock as admin holder and the EU minter.
    function testAssertExpectedEuGrantsHoldsOnEveryChain() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshot = vm.snapshotState();
            vm.clearMockedCalls();
            LibLocalProdState.authorisers(vm, chainIds[i]);
            mockMinterConfiscates(LibAuthoriserInvariants.euAuthoriserForChainId(chainIds[i]));
            LibAuthoriserInvariants.assertExpectedEuGrants(
                LibAuthoriserInvariants.euAuthoriserForChainId(chainIds[i]),
                LibTimelockInvariants.timelockForChainId(chainIds[i]),
                LibAuthoriserInvariants.GRANTEE_EU_MINTER
            );
            vm.revertToState(snapshot);
        }
    }
}
