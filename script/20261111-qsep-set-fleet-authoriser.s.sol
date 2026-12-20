// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {SafeBundleScript} from "rain-deploy-0.1.62/src/abstract/SafeBundleScript.sol";
import {OffchainAssetReceiptVault} from "rain-vats-0.2.42/src/abstract/OffchainAssetReceiptVault.sol";
import {IAuthorizeV1} from "rain-vats-0.2.42/src/interface/IAuthorizeV1.sol";

import {StoxSafeBundleScript} from "../src/abstract/StoxSafeBundleScript.sol";
import {LibProdDeployV4} from "../src/generated/LibProdDeployV4.sol";
import {IAuthorisable} from "../src/interface/IAuthorisable.sol";
import {IOwnable} from "../src/interface/IOwnable.sol";
import {IStoxScript, ScriptDeclaration} from "../src/interface/IStoxScript.sol";
import {LibAuthoriserInvariants} from "../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../src/lib/LibStoxMigrations.sol";
import {LibTokenInvariants} from "../src/lib/LibTokenInvariants.sol";

/// @notice The tQSEP vault's `authorizer()` is neither the V3 clone nor the
/// fleet authoriser.
/// @param authoriser The vault's authoriser.
error QsepUnexpectedAuthoriser(address authoriser);

/// @notice The tQSEP vault is not owned by the token-owner Safe, so the Safe
/// cannot call `setAuthorizer` on it.
/// @param owner The vault's owner.
error QsepVaultNotOwnedBySafe(address owner);

/// @notice The fleet authoriser's code hash is not the pinned V4 clone's.
/// @param actual The code hash on chain.
error FleetAuthoriserCodehashMismatch(bytes32 actual);

/// @notice The orchestrator does not hold `role` on the fleet authoriser, so
/// it could not mint or burn tQSEP after the swap.
/// @param role The missing role.
error OrchestratorLacksFleetRole(bytes32 role);

/// @notice After the Safe transaction the vault is not on the fleet authoriser.
/// @param authoriser The vault's authoriser.
error QsepNotOnFleetAuthoriser(address authoriser);

/// @notice The token-owner Safe does not hold `role`'s admin role on the V3
/// clone, so its `revokeRole` of `role` would revert.
/// @param role The role.
error SafeCannotRevokeV3Role(bytes32 role);

/// @notice The retired signer still holds `role` on the V3 clone after the
/// bundle, or when its record is authored.
/// @param role The role.
error RetiredSignerStillHoldsV3Role(bytes32 role);

/// @notice The root line already holds this script's record.
/// @param id The migration id.
error QsepSetFleetAuthoriserRecorded(bytes32 id);

/// @notice This script's declaration: the Safe's record, after the 0G
/// orchestrator roles schedule.
/// @return The declaration.
function qsepSetFleetAuthoriserDeclaration() pure returns (ScriptDeclaration memory) {
    return ScriptDeclaration({
        id: LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER,
        onto: LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES,
        history: false
    });
}

/// @title QsepSetFleetAuthoriser
/// @notice Authors the token-owner Safe transaction that moves the tQSEP vault
/// (`LibTokenInvariants.QSEP_RECEIPT_VAULT`, Base only) from the V3 authoriser
/// clone onto the fleet authoriser `LibAuthoriserInvariants.STOX_PROD_AUTHORISER`
/// and, in the same transaction, revokes every role the retired signer
/// `LibAuthoriserInvariants.V3_RETIRED_SIGNER_1C66` holds on the V3 clone. The
/// vault's `owner()` and the V3 clone's `_ADMIN` roles are on the Safe, so this
/// is a direct Safe transaction, with no timelock delay. The vault's `owner()`
/// stays on the Safe.
///
/// The bundle is derived from live state, CALLs with value 0, in this order:
/// `setAuthorizer(STOX_PROD_AUTHORISER)` to the vault if the vault has code
/// and is still on the V3 clone; `revokeRole(role, V3_RETIRED_SIGNER_1C66)` to
/// the V3 clone for each of `retiredSignerV3Roles()` the signer still holds;
/// then the root-line record, which every bundle carries. Where the vault and
/// the V3 clone have no code, or both effects already hold, the bundle is the
/// record alone.
///
/// The Safe Transaction Builder sends a batch of two or more transactions as
/// one DELEGATECALL to `MultiSendCallOnly` v1.4.1
/// (`LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY`, the contract every executed
/// multi-call batch of this Safe went through), and a one-transaction batch
/// as a direct CALL. The logged hash follows the same rule.
///
/// @dev Dispatch via `Actions → run-script` with
/// `script = 20261111-qsep-set-fleet-authoriser` per chain; off Base the
/// bundle is the record alone. A signer checks the downloaded artifact with
/// `forge script script/20261111-qsep-set-fleet-authoriser.s.sol --sig 'verify(string)' <path> --rpc-url <network>`.
contract QsepSetFleetAuthoriser is StoxSafeBundleScript, IStoxScript {
    /// @inheritdoc IStoxScript
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return qsepSetFleetAuthoriserDeclaration();
    }

    /// @inheritdoc SafeBundleScript
    function bundleName() internal pure override returns (string memory) {
        return "ST0x tQSEP: setAuthorizer to the fleet authoriser and revoke 0x1c66 V3 roles where pending";
    }

    /// @inheritdoc SafeBundleScript
    function artifactPath() internal view virtual override returns (string memory) {
        return string.concat("out/20261111-qsep-set-fleet-authoriser-", vm.toString(block.chainid), ".json");
    }

    /// @inheritdoc SafeBundleScript
    function safe() internal view override returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
    }

    /// @notice Whether the tQSEP vault exists on this chain and is still on
    /// the V3 clone: the state in which the bundle carries `setAuthorizer`.
    /// @return True if the swap has not executed.
    function swapPending() internal view returns (bool) {
        address vault = LibTokenInvariants.QSEP_RECEIPT_VAULT;
        if (vault.code.length == 0) return false;
        address authoriser = IAuthorisable(vault).authorizer();
        if (authoriser == LibAuthoriserInvariants.STOX_PROD_AUTHORISER_V3_CLONE) return true;
        if (authoriser == LibAuthoriserInvariants.STOX_PROD_AUTHORISER) return false;
        revert QsepUnexpectedAuthoriser(authoriser);
    }

    /// @notice The roles the retired signer holds on the V3 clone, in the
    /// order the bundle revokes them. They are every role the Safe granted it
    /// there (Safe nonces 434 to 436); a Base head read of every role the
    /// clone defines found no other.
    /// @return roles DEPOSIT, WITHDRAW, CERTIFY.
    function retiredSignerV3Roles() internal pure returns (bytes32[] memory roles) {
        roles = new bytes32[](3);
        roles[0] = keccak256("DEPOSIT");
        roles[1] = keccak256("WITHDRAW");
        roles[2] = keccak256("CERTIFY");
    }

    /// @notice Whether the retired signer holds `role` on the V3 clone; false
    /// where the clone has no code.
    /// @param role The role.
    /// @return True if it holds it.
    function retiredSignerHolds(bytes32 role) internal view returns (bool) {
        if (LibAuthoriserInvariants.STOX_PROD_AUTHORISER_V3_CLONE.code.length == 0) return false;
        return IAccessControl(LibAuthoriserInvariants.STOX_PROD_AUTHORISER_V3_CLONE)
            .hasRole(role, LibAuthoriserInvariants.V3_RETIRED_SIGNER_1C66);
    }

    /// @notice Reverts `RetiredSignerStillHoldsV3Role` if the retired signer
    /// holds any of `retiredSignerV3Roles()` on the V3 clone.
    function assertRetiredSignerRevoked() internal view {
        bytes32[] memory roles = retiredSignerV3Roles();
        for (uint256 i = 0; i < roles.length; i++) {
            if (retiredSignerHolds(roles[i])) revert RetiredSignerStillHoldsV3Role(roles[i]);
        }
    }

    /// @notice The `setAuthorizer(STOX_PROD_AUTHORISER)` calldata.
    /// @return The calldata.
    function setAuthorizerCalldata() internal pure returns (bytes memory) {
        return abi.encodeCall(
            OffchainAssetReceiptVault.setAuthorizer, (IAuthorizeV1(LibAuthoriserInvariants.STOX_PROD_AUTHORISER))
        );
    }

    /// @inheritdoc SafeBundleScript
    function preflight() internal view override {
        address chainSafe = LibSafeInvariants.assertActiveChainTokenOwnerSafe(block.chainid);
        if (swapPending()) {
            address owner = IOwnable(LibTokenInvariants.QSEP_RECEIPT_VAULT).owner();
            if (owner != chainSafe) revert QsepVaultNotOwnedBySafe(owner);
            address fleet = LibAuthoriserInvariants.STOX_PROD_AUTHORISER;
            if (fleet.codehash != LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_CODEHASH) {
                revert FleetAuthoriserCodehashMismatch(fleet.codehash);
            }
            IAccessControl access = IAccessControl(fleet);
            address orchestrator = LibAuthoriserInvariants.GRANTEE_ORCHESTRATOR;
            if (!access.hasRole(keccak256("DEPOSIT"), orchestrator)) {
                revert OrchestratorLacksFleetRole(keccak256("DEPOSIT"));
            }
            if (!access.hasRole(keccak256("WITHDRAW"), orchestrator)) {
                revert OrchestratorLacksFleetRole(keccak256("WITHDRAW"));
            }
        }
        IAccessControl v3 = IAccessControl(LibAuthoriserInvariants.STOX_PROD_AUTHORISER_V3_CLONE);
        bytes32[] memory roles = retiredSignerV3Roles();
        for (uint256 i = 0; i < roles.length; i++) {
            if (retiredSignerHolds(roles[i]) && !v3.hasRole(v3.getRoleAdmin(roles[i]), chainSafe)) {
                revert SafeCannotRevokeV3Role(roles[i]);
            }
        }
        bytes32 id = LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER;
        if (LibStoxMigrations.applied(id) != 0) revert QsepSetFleetAuthoriserRecorded(id);
        LibStoxMigrations.assertNext(qsepSetFleetAuthoriserDeclaration(), chainSafe);
    }

    /// @notice The bundle, derived from live state: `setAuthorizer` if the
    /// swap is pending, a `revokeRole` for each role the retired signer still
    /// holds on the V3 clone, then the record.
    /// @return The transactions.
    function authorBundle() internal view override returns (SafeTx[] memory) {
        bool swap = swapPending();
        bytes32[] memory roles = retiredSignerV3Roles();
        SafeTx[] memory txs = new SafeTx[](1 + roles.length + 1);
        uint256 n = 0;
        if (swap) {
            txs[n++] = SafeTx({
                to: LibTokenInvariants.QSEP_RECEIPT_VAULT,
                value: 0,
                data: setAuthorizerCalldata(),
                operation: Enum.Operation.Call
            });
        }
        for (uint256 i = 0; i < roles.length; i++) {
            if (!retiredSignerHolds(roles[i])) continue;
            txs[n++] = SafeTx({
                to: LibAuthoriserInvariants.STOX_PROD_AUTHORISER_V3_CLONE,
                value: 0,
                data: abi.encodeCall(
                    IAccessControl.revokeRole, (roles[i], LibAuthoriserInvariants.V3_RETIRED_SIGNER_1C66)
                ),
                operation: Enum.Operation.Call
            });
        }
        txs[n++] = LibStoxMigrations.recordTx(qsepSetFleetAuthoriserDeclaration());
        assembly ("memory-safe") {
            mstore(txs, n)
        }
        return txs;
    }

    /// @notice Reverts unless the executed bundle produced its state.
    /// @param swap Whether the bundle was the `setAuthorizer` call.
    function assertPostState(bool swap) internal view {
        address vault = LibTokenInvariants.QSEP_RECEIPT_VAULT;
        if (vault.code.length != 0) {
            address authoriser = IAuthorisable(vault).authorizer();
            if (authoriser != LibAuthoriserInvariants.STOX_PROD_AUTHORISER) {
                revert QsepNotOnFleetAuthoriser(authoriser);
            }
        }
        if (swap) {
            address owner = IOwnable(vault).owner();
            if (owner != address(safe())) revert QsepVaultNotOwnedBySafe(owner);
        }
        assertRetiredSignerRevoked();
        LibStoxMigrations.assertRecorded(qsepSetFleetAuthoriserDeclaration());
    }

    /// @inheritdoc SafeBundleScript
    /// @dev The hook cannot see the pre-state, so the vault's owner is checked
    /// wherever the vault exists, which covers every bundle carrying the swap.
    function assertPostState() internal view override {
        assertPostState(LibTokenInvariants.QSEP_RECEIPT_VAULT.code.length != 0);
    }
}
