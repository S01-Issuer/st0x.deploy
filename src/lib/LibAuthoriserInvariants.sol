// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {LibSafeInvariants} from "./LibSafeInvariants.sol";
import {LibTimelockInvariants} from "./LibTimelockInvariants.sol";
import {LibTimelockRoleRevoke} from "./LibTimelockRoleRevoke.sol";
import {LibProdDeployV4} from "../generated/LibProdDeployV4.sol";
import {RoleGrant} from "./RoleGrant.sol";
import {CONFISCATE_SHARES, CONFISCATE_RECEIPT} from "rain-vats-0.2.42/src/abstract/OffchainAssetReceiptVault.sol";

/// @notice An expected `(role, grantee)` pair is not held on the authoriser.
/// Surfaces the exact pair that breaks the role-grant invariant rather than
/// a generic mismatch.
/// @param authoriser The authoriser address inspected.
/// @param role The role that should be held.
/// @param grantee The grantee that should hold the role.
error ExpectedGrantMissing(address authoriser, bytes32 role, address grantee);

/// @notice The authoriser's runtime codehash does not match the pinned
/// EIP-1167 minimal-proxy codehash, i.e. the clone does not proxy the
/// audited implementation.
/// @param authoriser The authoriser inspected.
/// @param expected The pinned EIP-1167 codehash.
/// @param actual The codehash observed on-chain.
error AuthoriserImplCodehashMismatch(address authoriser, bytes32 expected, bytes32 actual);

/// @notice Dispatched against a chain without a hydrated authoriser pin.
/// @param chainId The active chain id.
error UnsupportedChainForAuthoriser(uint256 chainId);

/// @notice The active chain's V4 authoriser is not ready (unpinned, no code,
/// or the wrong codehash).
/// @param authoriser The authoriser address inspected.
error AuthoriserNotReady(address authoriser);

/// @notice The pinned EU assets authoriser clone has no code, or does not
/// carry the EIP-1167 codehash that proves which implementation it proxies.
/// @param clone The clone address inspected.
error EuAuthoriserNotReady(address clone);

/// @title LibAuthoriserInvariants
/// @notice Reusable invariants for the ST0x production authoriser on every
/// chain:
/// the grantee constants and the single master `(role, grantee)` map every
/// consumer asserts. Each assertion either returns silently when the
/// invariant holds against the live chain state or reverts with a typed
/// error that pinpoints the drift.
/// @dev The authoriser-of-record is the V4 clone, whose ADDRESS and
/// CODEHASH pins live in `LibProdDeployV4` (the generated deploy lib) —
/// this lib consumes them rather than carrying copies. `assertAll()`
/// validates the V4 clone: codehash equals
/// `LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_CODEHASH` (the EIP-1167
/// runtime embedding the audited 0.1.1 authoriser impl, so a matching hash
/// proves which implementation the clone proxies) and the full
/// `expectedGrants()` map holds.
///
/// Composed into `LibInvariants.assertAll` alongside `LibSafeInvariants`
/// and `LibTokenInvariants`; individually callable via `assertAll()` for
/// the focused authoriser drift detector.
library LibAuthoriserInvariants {
    /// @notice A chain's V4 authoriser clone pin, raw. Every slot holds its
    /// chain's pinned clone; a future chain may hold `address(0)` as a
    /// placeholder until its clone lands. Reverts for a chain without a slot
    /// rather than falling back to another chain's clone. The one
    /// chain-to-clone table; the deploy script and every invariant read it.
    /// @param chainId The chain id.
    /// @return The chain's pinned clone.
    function authoriserForChainId(uint256 chainId) internal pure returns (address) {
        if (chainId == LibSafeInvariants.BASE_CHAIN_ID) {
            return LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE;
        }
        if (chainId == LibSafeInvariants.ETHEREUM_CHAIN_ID) {
            return LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_ETHEREUM;
        }
        if (chainId == LibSafeInvariants.HYPEREVM_CHAIN_ID) {
            return LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_HYPEREVM;
        }
        if (chainId == LibSafeInvariants.ROBINHOOD_CHAIN_ID) {
            return LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_ROBINHOOD;
        }
        if (chainId == LibSafeInvariants.BSC_CHAIN_ID) {
            return LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_BSC;
        }
        if (chainId == LibSafeInvariants.ZEROG_CHAIN_ID) {
            return LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_ZEROG;
        }
        revert UnsupportedChainForAuthoriser(chainId);
    }

    /// @notice The EU assets authoriser clone on Base.
    /// https://basescan.org/address/0xdb9152e46c1d140db6a6f814461f21c571f3275e
    /// Every EU clone landed in manual-broadcast run 37698322610.
    address internal constant STOX_EU_AUTHORISER_CLONE = address(0xDB9152e46c1D140DB6a6f814461f21c571F3275e);

    /// @notice The EU assets authoriser clone on Ethereum. Shared with
    /// HyperEVM, Robinhood Chain and BNB Smart Chain, which share the Safe
    /// the clone's init data carries as initial admin.
    address internal constant STOX_EU_AUTHORISER_CLONE_ETHEREUM = address(0x8Fc06579571A105C5a699FA11d95b9c73747f8eb);

    /// @notice The EU assets authoriser clone on HyperEVM.
    address internal constant STOX_EU_AUTHORISER_CLONE_HYPEREVM = STOX_EU_AUTHORISER_CLONE_ETHEREUM;

    /// @notice The EU assets authoriser clone on Robinhood Chain.
    address internal constant STOX_EU_AUTHORISER_CLONE_ROBINHOOD = STOX_EU_AUTHORISER_CLONE_ETHEREUM;

    /// @notice The EU assets authoriser clone on BNB Smart Chain.
    address internal constant STOX_EU_AUTHORISER_CLONE_BSC = STOX_EU_AUTHORISER_CLONE_ETHEREUM;

    /// @notice The EU assets authoriser clone on 0G. The 0G Safe is the
    /// Ethereum Safe's address, and the open salt covers only the
    /// implementation and that Safe, so the clone lands at the Ethereum
    /// address.
    address internal constant STOX_EU_AUTHORISER_CLONE_ZEROG = STOX_EU_AUTHORISER_CLONE_ETHEREUM;

    /// @notice A chain's EU assets authoriser clone pin. Reverts for a chain
    /// without a slot rather than falling back to another chain's clone.
    /// @param chainId The chain id.
    /// @return The pinned clone.
    function euAuthoriserForChainId(uint256 chainId) internal pure returns (address) {
        if (chainId == LibSafeInvariants.BASE_CHAIN_ID) {
            return STOX_EU_AUTHORISER_CLONE;
        }
        if (chainId == LibSafeInvariants.ETHEREUM_CHAIN_ID) {
            return STOX_EU_AUTHORISER_CLONE_ETHEREUM;
        }
        if (chainId == LibSafeInvariants.HYPEREVM_CHAIN_ID) {
            return STOX_EU_AUTHORISER_CLONE_HYPEREVM;
        }
        if (chainId == LibSafeInvariants.ROBINHOOD_CHAIN_ID) {
            return STOX_EU_AUTHORISER_CLONE_ROBINHOOD;
        }
        if (chainId == LibSafeInvariants.BSC_CHAIN_ID) {
            return STOX_EU_AUTHORISER_CLONE_BSC;
        }
        if (chainId == LibSafeInvariants.ZEROG_CHAIN_ID) {
            return STOX_EU_AUTHORISER_CLONE_ZEROG;
        }
        revert UnsupportedChainForAuthoriser(chainId);
    }

    /// @notice Asserts a chain's pinned EU assets authoriser clone is deployed
    /// and proxies the audited implementation. Role state is not asserted here:
    /// it changes when the Safe bundle executes, and the deployment does not.
    /// @param chainId The chain id.
    function assertEuAuthoriserDeployed(uint256 chainId) internal view {
        address clone = euAuthoriserForChainId(chainId);
        if (clone.code.length == 0 || clone.codehash != LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_CODEHASH) {
            revert EuAuthoriserNotReady(clone);
        }
    }

    /// @notice The active chain's hydrated V4 authoriser clone, asserted
    /// deployed with the shared EIP-1167 codehash.
    /// @return authoriser The validated authoriser address.
    function activeChainAuthoriser() internal view returns (address authoriser) {
        authoriser = authoriserForChainId(block.chainid);
        if (
            authoriser == address(0) || authoriser.code.length == 0
                || authoriser.codehash != LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_CODEHASH
        ) {
            revert AuthoriserNotReady(authoriser);
        }
    }

    /// @notice THE current production authoriser — the single entrypoint
    /// every invariant and script reads. Aliases the V4 clone pinned in
    /// `LibProdDeployV4` (the generated deploy lib is the single source
    /// for the address; this constant is the semantic name "current
    /// authoriser"). Every US `productionTokensBase()` vault's
    /// `authorizer()` must return this address (EU rows use
    /// `euAuthoriserForChainId`) — an expectation that goes green when the
    /// `20260623` swap bundle executes on Base. The tQSEP vault
    /// (`LibTokenInvariants.QSEP_RECEIPT_VAULT`), outside that table, is
    /// expected here too, once the token-owner Safe, its owner, calls
    /// `setAuthorizer(STOX_PROD_AUTHORISER)` on it. Every grant tQSEP needs
    /// is already in `expectedGrants()`, which is not per-vault.
    /// https://basescan.org/address/0x315b16faa6ee413fabca877d3851b3818369f0cd
    address internal constant STOX_PROD_AUTHORISER = LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE;

    /// @notice The V3-era production authoriser clone on Base. No
    /// `productionTokensBase()` vault's `authorizer()` returns it. The tQSEP
    /// vault still does until its `setAuthorizer` to `STOX_PROD_AUTHORISER`
    /// executes; after that no vault the repo knows of uses it. Nothing here
    /// enumerates every vault that points at it. Its role state is not part
    /// of the expected state: its `_ADMIN` roles are on the token-owner Safe,
    /// and the retired signer `V3_RETIRED_SIGNER_1C66` holds DEPOSIT, WITHDRAW
    /// and CERTIFY on it until the `20261111-qsep-set-fleet-authoriser` bundle
    /// revokes them in the same Safe transaction as the tQSEP swap. Those
    /// grants act on any unknown vault that points at this clone, so the
    /// revoke is not a no-op.
    /// https://basescan.org/address/0x35f9fa9d80aaf2b0fb27f0ff015641b3408d7456
    address internal constant STOX_PROD_AUTHORISER_V3_CLONE = address(0x35f9fA9d80aAF2B0fB27f0FF015641B3408d7456);

    /// @notice The retired Fireblocks signer. The token-owner Safe granted it
    /// DEPOSIT, WITHDRAW and CERTIFY on `STOX_PROD_AUTHORISER_V3_CLONE` (Safe
    /// nonces 434 to 436); it holds no role on the fleet authoriser.
    address internal constant V3_RETIRED_SIGNER_1C66 = 0x1c66D6708914C40239D54919320b4C48cAE3D1A9;

    /// @notice The number of `_ADMIN` roles in the grant map — its LEADING
    /// slice, so `expectedGrants(...)[0..ADMIN_ROLE_COUNT)` are exactly the
    /// entries that track the admin holder. The slice's position and length
    /// are pinned by `testExpectedGrantsAdminHolderParameterisation`.
    uint256 internal constant ADMIN_ROLE_COUNT = 7;

    /// @notice The ST0x token-owner Safe — holds DEPOSIT, WITHDRAW and
    /// CERTIFY on the production authoriser as a privileged operator; the
    /// `_ADMIN` roles are on the governance timelock. Identical to
    /// `LibSafeInvariants.STOX_TOKEN_OWNER_SAFE`; re-exported as a grantee
    /// constant for call-site clarity.
    address internal constant GRANTEE_TOKEN_OWNER_SAFE = LibSafeInvariants.STOX_TOKEN_OWNER_SAFE;

    /// @notice The service EOA: `CERTIFY` on each chain's authoriser and
    /// `MINT` and `BURN` on the orchestrator. Same address on every chain.
    address internal constant GRANTEE_SERVICE_3D0C = 0x3d0CD66EFA66c05d86c3d4316B03eAE87ab9E8aE;

    /// @notice The production orchestrator instance, granted `DEPOSIT` and
    /// `WITHDRAW` on each chain's authoriser so the service signer can mint
    /// and burn through it: by `20260831-enable-orchestrator-roles` on the
    /// chains before 0G, by the `20261123-schedule-zerog-orchestrator-roles`
    /// timelock batch on 0G. Same address on every chain.
    address internal constant GRANTEE_ORCHESTRATOR = LibProdDeployV4.ST0X_ORCHESTRATOR_INSTANCE;

    /// @notice The minter for the EU assets authoriser, holding `DEPOSIT` and
    /// `WITHDRAW` — mint and redeem — where the shared service signer holds
    /// them on the US authoriser. The EU clone is the same implementation at
    /// the same role structure; this address is the only thing that differs,
    /// which is why the map below is parameterised on it rather than restated.
    address internal constant GRANTEE_EU_MINTER = 0x0958d9E94D9D4139280947ACd86D4a50F13bfA8C;

    /// @notice The seven `_ADMIN` roles on the admin holder, in grant-map
    /// order. The two corporate-action admins are the ones the 0.1.1 impl adds.
    /// @param adminHolder The holder of the seven `_ADMIN` roles.
    /// @return The `ADMIN_ROLE_COUNT` `(role, adminHolder)` pairs.
    function adminGrants(address adminHolder) internal pure returns (RoleGrant[] memory) {
        RoleGrant[] memory grants = new RoleGrant[](ADMIN_ROLE_COUNT);
        grants[0] = RoleGrant(keccak256("DEPOSIT_ADMIN"), adminHolder);
        grants[1] = RoleGrant(keccak256("WITHDRAW_ADMIN"), adminHolder);
        grants[2] = RoleGrant(keccak256("CERTIFY_ADMIN"), adminHolder);
        grants[3] = RoleGrant(keccak256("CONFISCATE_SHARES_ADMIN"), adminHolder);
        grants[4] = RoleGrant(keccak256("CONFISCATE_RECEIPT_ADMIN"), adminHolder);
        grants[5] = RoleGrant(keccak256("SCHEDULE_CORPORATE_ACTION_ADMIN"), adminHolder);
        grants[6] = RoleGrant(keccak256("CANCEL_CORPORATE_ACTION_ADMIN"), adminHolder);
        return grants;
    }

    function copyAdminGrants(RoleGrant[] memory grants, address adminHolder) private pure {
        RoleGrant[] memory admins = adminGrants(adminHolder);
        for (uint256 i = 0; i < ADMIN_ROLE_COUNT; i++) {
            grants[i] = admins[i];
        }
    }

    /// @notice The full `(role, grantee)` map in effect on the Base
    /// production authoriser: Base's token-owner Safe in the operational
    /// slots, Base's governance timelock holding the seven `_ADMIN` roles.
    /// @return The pinned `(role, grantee)` pairs for Base.
    function expectedGrants() internal pure returns (RoleGrant[] memory) {
        return expectedGrants(GRANTEE_TOKEN_OWNER_SAFE, LibTimelockInvariants.STOX_GOVERNANCE_TIMELOCK);
    }

    /// @notice The canonical `(role, grantee)` map the production authoriser
    /// must carry, parameterised on the chain's token-owner Safe and the
    /// holder of the seven `_ADMIN` roles — the chain's governance timelock
    /// in production; the Safe keeps its three direct action roles. The
    /// STRUCTURE is chain-agnostic: service signers are shared across chains,
    /// the Safe and timelock are per-chain. The single source of truth every
    /// live-state invariant asserts.
    /// @param tokenOwnerSafe The chain's token-owner Safe filling the
    /// operational Safe grantee slots.
    /// @param adminHolder The holder of the seven `_ADMIN` roles.
    /// @return The `(role, grantee)` pairs for that chain.
    function expectedGrants(address tokenOwnerSafe, address adminHolder) internal pure returns (RoleGrant[] memory) {
        RoleGrant[] memory grants = new RoleGrant[](13);

        // Init grants (block 41715184 on Base) — the admin holder receives
        // every `_ADMIN` (the Safe at init; the governance timelock once the
        // timelock migration executes).
        copyAdminGrants(grants, adminHolder);

        // Safe holds the corresponding action roles (Base blocks 42704120,
        // 42704140, 44076075) for direct operational use.
        grants[7] = RoleGrant(keccak256("DEPOSIT"), tokenOwnerSafe);
        grants[8] = RoleGrant(keccak256("WITHDRAW"), tokenOwnerSafe);
        grants[9] = RoleGrant(keccak256("CERTIFY"), tokenOwnerSafe);

        grants[10] = RoleGrant(keccak256("CERTIFY"), GRANTEE_SERVICE_3D0C);
        grants[ORCHESTRATOR_GRANT_INDEX] = RoleGrant(keccak256("DEPOSIT"), GRANTEE_ORCHESTRATOR);
        grants[ORCHESTRATOR_GRANT_INDEX + 1] = RoleGrant(keccak256("WITHDRAW"), GRANTEE_ORCHESTRATOR);
        return grants;
    }

    /// @notice Where the orchestrator's two pairs start in `expectedGrants`. They are its last two.
    uint256 internal constant ORCHESTRATOR_GRANT_INDEX = 11;

    /// @notice `expectedGrants(tokenOwnerSafe, adminHolder)` without the orchestrator's two pairs, its last two: the
    /// map 0G's US authoriser held from its creation (`20261119-create-zerog-tokens`) until the 0G orchestrator roles
    /// batch (`20261123-schedule-zerog-orchestrator-roles`) grants the orchestrator `DEPOSIT` and `WITHDRAW`.
    /// @param tokenOwnerSafe The chain's token-owner Safe.
    /// @param adminHolder The holder of the seven `_ADMIN` roles.
    /// @return The `(role, grantee)` pairs before the orchestrator's.
    function expectedGrantsWithoutOrchestrator(address tokenOwnerSafe, address adminHolder)
        internal
        pure
        returns (RoleGrant[] memory)
    {
        RoleGrant[] memory grants = expectedGrants(tokenOwnerSafe, adminHolder);
        RoleGrant[] memory withoutOrchestrator = new RoleGrant[](ORCHESTRATOR_GRANT_INDEX);
        for (uint256 grantIndex = 0; grantIndex < ORCHESTRATOR_GRANT_INDEX; grantIndex++) {
            withoutOrchestrator[grantIndex] = grants[grantIndex];
        }
        return withoutOrchestrator;
    }

    /// @notice A region's authoriser map: every `_ADMIN` on the admin holder
    /// and every operational role on that region's wallet. Distinct from the
    /// US production map, which additionally grants to the shared service
    /// signer and the orchestrator — a region's authoriser grants to that
    /// region's operators only.
    /// @param adminHolder The holder of the seven `_ADMIN` roles.
    /// @param minter The region's wallet, holding all seven operational roles.
    /// @param additionalCertifier A second `CERTIFY` holder alongside the
    /// region's wallet.
    /// @return The `(role, grantee)` pairs for that authoriser.
    function expectedEuGrants(address adminHolder, address minter, address additionalCertifier)
        internal
        pure
        returns (RoleGrant[] memory)
    {
        // Every `_ADMIN` on the admin holder, every operational role on the
        // region's wallet, and nothing else. `tokenOwnerSafe` is the writer
        // that executes the bundle, not a grantee: it holds the `_ADMIN`
        // roles only until it has granted with them and renounced.
        //
        // The seven pairs are the ones the live clone reports: for each role
        // below, `getRoleAdmin(role)` is the matching `_ADMIN`, checked on
        // the deployed 0.1.1 implementation rather than read off 0.2.4's
        // source, which declares only five of them.
        RoleGrant[] memory grants = new RoleGrant[](15);

        copyAdminGrants(grants, adminHolder);

        grants[7] = RoleGrant(keccak256("DEPOSIT"), minter);
        grants[8] = RoleGrant(keccak256("WITHDRAW"), minter);
        grants[9] = RoleGrant(keccak256("CERTIFY"), minter);
        grants[10] = RoleGrant(keccak256("CONFISCATE_SHARES"), minter);
        grants[11] = RoleGrant(keccak256("CONFISCATE_RECEIPT"), minter);
        grants[12] = RoleGrant(keccak256("SCHEDULE_CORPORATE_ACTION"), minter);
        grants[13] = RoleGrant(keccak256("CANCEL_CORPORATE_ACTION"), minter);

        // An additional certifier alongside the region's wallet. `CERTIFY` is
        // the one operational role with a second holder; every other one is
        // the minter's alone.
        grants[14] = RoleGrant(keccak256("CERTIFY"), additionalCertifier);
        return grants;
    }

    /// @notice `expectedEuGrants` without `CONFISCATE_SHARES` and `CONFISCATE_RECEIPT`: the ideal EU map, where no
    /// one holds either and their `_ADMIN` roles stay on the admin holder to appoint a confiscator.
    /// @param adminHolder The holder of the seven `_ADMIN` roles.
    /// @param minter The region's wallet.
    /// @param additionalCertifier A second `CERTIFY` holder alongside the region's wallet.
    /// @return The `(role, grantee)` pairs.
    function idealEuGrants(address adminHolder, address minter, address additionalCertifier)
        internal
        pure
        returns (RoleGrant[] memory)
    {
        RoleGrant[] memory grants = expectedEuGrants(adminHolder, minter, additionalCertifier);
        uint256 idealCount = 0;
        for (uint256 grantIndex = 0; grantIndex < grants.length; grantIndex++) {
            if (!isConfiscate(grants[grantIndex].role)) idealCount++;
        }
        RoleGrant[] memory ideal = new RoleGrant[](idealCount);
        uint256 idealIndex = 0;
        for (uint256 grantIndex = 0; grantIndex < grants.length; grantIndex++) {
            if (isConfiscate(grants[grantIndex].role)) continue;
            ideal[idealIndex] = grants[grantIndex];
            idealIndex++;
        }
        return ideal;
    }

    function isConfiscate(bytes32 role) private pure returns (bool) {
        return role == CONFISCATE_SHARES || role == CONFISCATE_RECEIPT;
    }

    /// @notice Assert the Base map (`expectedGrants()`) on the supplied
    /// authoriser. See the three-argument overload.
    /// @param authoriser The authoriser to validate.
    function assertExpectedGrants(address authoriser) internal view {
        assertExpectedGrants(authoriser, GRANTEE_TOKEN_OWNER_SAFE, LibTimelockInvariants.STOX_GOVERNANCE_TIMELOCK);
    }

    /// @notice Assert the supplied authoriser holds every
    /// `expectedGrants(tokenOwnerSafe, adminHolder)` pair. This is the
    /// assertion surface every production consumer calls with the chain's
    /// governance timelock as `adminHolder`.
    /// @param authoriser The authoriser to validate.
    /// @param tokenOwnerSafe The chain's token-owner Safe filling the
    /// operational Safe grantee slots.
    /// @param adminHolder The holder of the seven `_ADMIN` roles.
    function assertExpectedGrants(address authoriser, address tokenOwnerSafe, address adminHolder) internal view {
        assertHeld(authoriser, expectedGrants(tokenOwnerSafe, adminHolder));
    }

    /// @notice Revert on the first `expected` pair `authoriser` does not hold.
    /// @param authoriser The authoriser.
    /// @param expected The pairs it must hold.
    function assertHeld(address authoriser, RoleGrant[] memory expected) internal view {
        for (uint256 i = 0; i < expected.length; i++) {
            if (!IAccessControl(authoriser).hasRole(expected[i].role, expected[i].grantee)) {
                revert ExpectedGrantMissing(authoriser, expected[i].role, expected[i].grantee);
            }
        }
    }

    /// @notice Assert a region's authoriser holds every
    /// `expectedEuGrants(adminHolder, minter, GRANTEE_SERVICE_3D0C)` pair.
    /// @param authoriser The authoriser to validate.
    /// @param adminHolder The holder of the seven `_ADMIN` roles.
    /// @param minter The region's wallet.
    function assertExpectedEuGrants(address authoriser, address adminHolder, address minter) internal view {
        assertHeld(authoriser, expectedEuGrants(adminHolder, minter, GRANTEE_SERVICE_3D0C));
    }

    /// @notice The EU minter holds neither confiscation role and every ideal EU grant remains present.
    /// @param chainId The chain whose pinned EU clone is checked.
    function assertEuConfiscationRevoked(uint256 chainId) internal view {
        assertEuAuthoriserDeployed(chainId);
        address authoriser = euAuthoriserForChainId(chainId);
        bytes32[] memory roles = new bytes32[](2);
        roles[0] = CONFISCATE_SHARES;
        roles[1] = CONFISCATE_RECEIPT;
        LibTimelockRoleRevoke.assertRevoked(authoriser, GRANTEE_EU_MINTER, roles);
        assertHeld(
            authoriser,
            idealEuGrants(LibTimelockInvariants.timelockForChainId(chainId), GRANTEE_EU_MINTER, GRANTEE_SERVICE_3D0C)
        );
    }

    /// @notice Full authoriser-side invariant bundle against the current
    /// production authoriser (`STOX_PROD_AUTHORISER`): its codehash equals
    /// the pinned EIP-1167 runtime embedding the audited 0.1.1 authoriser
    /// impl (proving which implementation the clone proxies), and the full
    /// `expectedGrants()` map holds. Pre-flight at the start of every
    /// migration script and prod-state fork test; if this passes silently
    /// the production authoriser is in its expected state.
    /// @dev No-arg; composed into `LibInvariants.assertAll`. The V3 clone
    /// is deliberately NOT asserted: once tQSEP's `setAuthorizer` executes,
    /// no vault the repo knows of reads it.
    function assertAll() internal view {
        bytes32 expected = LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_CODEHASH;
        bytes32 actual = STOX_PROD_AUTHORISER.codehash;
        if (actual != expected) {
            revert AuthoriserImplCodehashMismatch(STOX_PROD_AUTHORISER, expected, actual);
        }
        assertExpectedGrants(STOX_PROD_AUTHORISER);
    }
}
