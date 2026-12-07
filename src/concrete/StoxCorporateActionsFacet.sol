// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {
    ICorporateActionsV1,
    ACTION_TYPE_STOCK_SPLIT_V1,
    BALANCE_MIGRATION_TYPES_MASK
} from "../interface/ICorporateActionsV1.sol";
import {LibCorporateAction, SCHEDULE_CORPORATE_ACTION, CANCEL_CORPORATE_ACTION} from "../lib/LibCorporateAction.sol";
import {ActionDoesNotExist} from "../error/ErrCorporateAction.sol";
import {
    CorporateActionNode,
    CompletionFilter,
    LibCorporateActionNode,
    NODE_NONE
} from "../lib/LibCorporateActionNode.sol";
import {LibStockSplit} from "../lib/LibStockSplit.sol";
import {Float, LibDecimalFloat} from "rain-math-float-0.3.13/src/lib/LibDecimalFloat.sol";
import {IAuthorizeV1} from "rain-vats-0.2.32/src/interface/IAuthorizeV1.sol";
import {OffchainAssetReceiptVault} from "rain-vats-0.2.32/src/abstract/OffchainAssetReceiptVault.sol";
import {OwnableUpgradeable} from "@openzeppelin-contracts-upgradeable-5.7.0/access/OwnableUpgradeable.sol";
import {IStoxUnderlyingV2} from "../interface/IStoxUnderlyingV2.sol";
import {IStoxAssetIdV1} from "../interface/IStoxAssetIdV1.sol";
import {IOwnable} from "../interface/IOwnable.sol";
import {LibSecurity} from "../lib/LibSecurity.sol";
import {LibERC20Storage} from "../lib/LibERC20Storage.sol";
import {MalformedUnderlyingTicker, MalformedUnderlyingName, MalformedUnderlyingIsin} from "../error/ErrUnderlying.sol";
import {IStoxTokenConfigV1, StoxTokenConfigV1, STOX_TOKEN_CONFIG_V1_TAG} from "../interface/IStoxTokenConfigV1.sol";
import {
    InvalidStoxTokenConfigTag,
    NonCanonicalStoxTokenConfig,
    MalformedAssetId,
    MalformedListingTicker,
    MalformedListingName,
    StoxTokenAlreadyInitialized
} from "../error/ErrStoxTokenConfig.sol";
import {LibStoxTokenConfig} from "../lib/LibStoxTokenConfig.sol";
import {LibUnderlyingSnapshot} from "../lib/LibUnderlyingSnapshot.sol";
import {UNDERLYING_SNAPSHOT_ROOT} from "../generated/LibUnderlyingSnapshotCode.sol";
import {LibInitializableStorage} from "../lib/LibInitializableStorage.sol";
import {
    OffchainAssetReceiptVaultConfigV4,
    OFFCHAIN_ASSET_RECEIPT_VAULT_CONFIG_V4_TAG
} from "rain-vats-0.2.32/src/interface/IOffchainAssetReceiptVaultV2.sol";

/// @title StoxCorporateActionsFacet
/// @notice Diamond facet implementing the corporate action linked list, the
/// underlying ticker and name, and the vault's `StoxTokenConfigV1` init.
/// @dev MUST be delegatecalled by an `OffchainAssetReceiptVault`-derived
/// contract. Every external entry point carries the `onlyDelegatecalled`
/// modifier, which reads the immutable `_SELF` (set to `address(this)` at
/// construction time) and reverts with `FacetMustBeDelegatecalled` if the
/// call is not running under delegatecall. This makes the "cannot run
/// standalone" property explicit rather than relying on the incidental
/// fact that `OffchainAssetReceiptVault(address(this)).authorizer()` fails
/// to resolve on a standalone deployment — the guard fires even for pure
/// view getters that would not otherwise reach the authorizer lookup.
///
/// Corporate-action storage lives at the ERC-7201 namespace
/// `rain.storage.corporate-action.1` (see `LibCorporateAction`). The facet
/// also implements `IStoxUnderlyingV2`, whose override lives at
/// `rain.storage.underlying.1` (see `LibSecurity`). `initializeStoxToken` writes
/// `rain.storage.stox-token-config.1` (see `LibStoxTokenConfig`) and reads the
/// vault's OZ `Initializable` slot (see `LibInitializableStorage`). Any future external
/// entry points added here (e.g. list traversal) must also carry
/// `onlyDelegatecalled`.
contract StoxCorporateActionsFacet is ICorporateActionsV1, IStoxUnderlyingV2, IStoxTokenConfigV1, IStoxAssetIdV1 {
    /// @notice Thrown when a function is called directly on the standalone
    /// facet deployment rather than via delegatecall from the vault.
    error FacetMustBeDelegatecalled();

    /// @dev The address of this facet contract at deployment time, captured
    /// in the constructor and baked into bytecode as an immutable. Under a
    /// legitimate delegatecall from the vault, `address(this)` resolves to
    /// the vault's address and differs from `_SELF`; a direct call to the
    /// standalone facet has `address(this) == _SELF` and is rejected by
    /// `onlyDelegatecalled`. Constructor remains parameterless for Zoltu
    /// deterministic deployment.
    /// _SELF follows the OZ UUPSUpgradeable pattern for delegatecall guards.
    // slither-disable-next-line naming-convention
    address private immutable _SELF;

    constructor() {
        _SELF = address(this);
    }

    /// @dev Rejects direct calls to the standalone facet deployment. Every
    /// external entry point — including view getters — must carry this
    /// modifier so the facet has no callable surface outside of a vault's
    /// delegatecall context. Mirrors the pattern used by
    /// `OpenZeppelin UUPSUpgradeable.onlyProxy`.
    modifier onlyDelegatecalled() {
        if (address(this) == _SELF) revert FacetMustBeDelegatecalled();
        _;
    }

    /// @inheritdoc ICorporateActionsV1
    function completedActionCount() external view override onlyDelegatecalled returns (uint256) {
        return LibCorporateAction.countCompleted();
    }

    /// @inheritdoc ICorporateActionsV1
    // The authorizer call sits before any state write. Re-entry through it
    // is bounded by the trust model documented at the contract level: the
    // authorizer is the canonical permission boundary, and any re-entry
    // through it is, by definition, an authorized sequence of calls. Each
    // re-entrant `schedule` independently captures its own `actionId`
    // from `s.nodes.length - 1` and the linked-list insert is atomic per
    // call, so interleaved invocations cannot corrupt the list.
    // slither-disable-next-line reentrancy-events
    function scheduleCorporateAction(bytes32 typeHash, uint64 effectiveTime, bytes calldata parameters)
        external
        override
        onlyDelegatecalled
        returns (uint256)
    {
        authorizeAction(msg.sender, SCHEDULE_CORPORATE_ACTION, abi.encode(typeHash, effectiveTime, parameters));
        uint256 actionType = LibCorporateAction.resolveActionType(typeHash, parameters);
        uint256 actionId = LibCorporateAction.schedule(actionType, effectiveTime, parameters);
        emit CorporateActionScheduled(msg.sender, actionId, actionType, effectiveTime);
        return actionId;
    }

    /// @inheritdoc ICorporateActionsV1
    // Same trust model as `scheduleCorporateAction`. The outer call's
    // `actionId` is captured from calldata before `authorizeAction`, so a
    // re-entrant cancel during the authorizer callback can only act on
    // whatever index the (trusted) authorizer chooses to cancel — it
    // cannot redirect the outer call's target.
    // slither-disable-next-line reentrancy-events
    function cancelCorporateAction(uint256 actionId) external override onlyDelegatecalled {
        authorizeAction(msg.sender, CANCEL_CORPORATE_ACTION, abi.encode(actionId));
        LibCorporateAction.cancel(actionId);
        emit CorporateActionCancelled(msg.sender, actionId);
    }

    /// @inheritdoc ICorporateActionsV1
    function latestActionOfType(uint256 mask, CompletionFilter filter)
        external
        view
        override
        onlyDelegatecalled
        returns (uint256, uint256, uint64)
    {
        // False positive: tuple pass-through — `return lib.tupleFn(...)` re-emits every
        // component as this function's own return, nothing is discarded.
        // slither-disable-next-line unused-return
        return LibCorporateActionNode.latestActionOfType(mask, filter);
    }

    /// @inheritdoc ICorporateActionsV1
    function earliestActionOfType(uint256 mask, CompletionFilter filter)
        external
        view
        override
        onlyDelegatecalled
        returns (uint256, uint256, uint64)
    {
        // False positive: tuple pass-through — `return lib.tupleFn(...)` re-emits every
        // component as this function's own return, nothing is discarded.
        // slither-disable-next-line unused-return
        return LibCorporateActionNode.earliestActionOfType(mask, filter);
    }

    /// @inheritdoc ICorporateActionsV1
    function nextOfType(uint256 fromId, uint256 mask, CompletionFilter filter)
        external
        view
        override
        onlyDelegatecalled
        returns (uint256, uint256, uint64)
    {
        // False positive: tuple pass-through — `return lib.tupleFn(...)` re-emits every
        // component as this function's own return, nothing is discarded.
        // slither-disable-next-line unused-return
        return LibCorporateActionNode.nextActionOfType(fromId, mask, filter);
    }

    /// @inheritdoc ICorporateActionsV1
    function prevOfType(uint256 fromId, uint256 mask, CompletionFilter filter)
        external
        view
        override
        onlyDelegatecalled
        returns (uint256, uint256, uint64)
    {
        // False positive: tuple pass-through — `return lib.tupleFn(...)` re-emits every
        // component as this function's own return, nothing is discarded.
        // slither-disable-next-line unused-return
        return LibCorporateActionNode.prevActionOfType(fromId, mask, filter);
    }

    /// @inheritdoc ICorporateActionsV1
    function getActionParameters(uint256 actionId) external view override onlyDelegatecalled returns (bytes memory) {
        LibCorporateAction.CorporateActionStorage storage s = LibCorporateAction.getStorage();
        // Bounds check covers `NODE_NONE` (= type(uint256).max) implicitly:
        // `s.nodes.length` is bounded by realistic schedule cadence, so any
        // sentinel value comparable to max uint256 is >= length.
        if (actionId >= s.nodes.length) revert ActionDoesNotExist(actionId);
        // `effectiveTime == 0` means the slot was never populated or the
        // action was cancelled; both are surfaced as nonexistent so the
        // facet's view of the schedule matches what list walks see.
        if (s.nodes[actionId].effectiveTime == 0) revert ActionDoesNotExist(actionId);
        return s.nodes[actionId].parameters;
    }

    /// @inheritdoc ICorporateActionsV1
    function cumulativeBalanceMultiplierSinceGenesis() external view override onlyDelegatecalled returns (Float) {
        LibCorporateAction.CorporateActionStorage storage s = LibCorporateAction.getStorage();
        // Identity: the canonical one exported by rain-math-float.
        Float cumulative = LibDecimalFloat.FLOAT_ONE;
        // Same selection as `LibRebase.migratedBalance`: completed
        // balance-migration nodes only, in chronological order from the
        // head of the list (`NODE_NONE` start is head-inclusive, so the
        // bootstrap node is visited — it is identity and skipped below).
        uint256 nodeIndex =
            LibCorporateActionNode.nextOfType(NODE_NONE, BALANCE_MIGRATION_TYPES_MASK, CompletionFilter.COMPLETED);
        while (nodeIndex != NODE_NONE) {
            // Init nodes are identity for balance migration; only stock
            // splits carry a multiplier payload.
            if (s.nodes[nodeIndex].actionType == ACTION_TYPE_STOCK_SPLIT_V1) {
                cumulative =
                    LibDecimalFloat.mul(cumulative, LibStockSplit.decodeParametersV1(s.nodes[nodeIndex].parameters));
            }
            nodeIndex =
                LibCorporateActionNode.nextOfType(nodeIndex, BALANCE_MIGRATION_TYPES_MASK, CompletionFilter.COMPLETED);
        }
        return cumulative;
    }

    /// @inheritdoc IStoxUnderlyingV2
    function underlyingTicker() external view override onlyDelegatecalled returns (string memory) {
        return resolveUnderlying().ticker;
    }

    /// @inheritdoc IStoxUnderlyingV2
    function underlyingName() external view override onlyDelegatecalled returns (string memory) {
        return resolveUnderlying().name;
    }

    /// @inheritdoc IStoxAssetIdV1
    function assetId() external view override onlyDelegatecalled returns (string memory) {
        return resolveUnderlying().isin;
    }

    /// @notice The vault's ERC-20 name, read by `StoxReceiptVault.name`.
    /// @return The name.
    function resolvedName() external view onlyDelegatecalled returns (string memory) {
        string memory underlying = resolveUnderlying().name;
        if (bytes(underlying).length == 0) return LibERC20Storage.getStorage()._name;
        return LibSecurity.vaultName(underlying);
    }

    /// @notice The vault's ERC-20 symbol, read by `StoxReceiptVault.symbol`.
    /// @return The symbol.
    function resolvedSymbol() external view onlyDelegatecalled returns (string memory) {
        string memory ticker = resolveUnderlying().ticker;
        if (bytes(ticker).length == 0) return LibERC20Storage.getStorage()._symbol;
        return LibSecurity.vaultSymbol(ticker);
    }

    /// @inheritdoc IStoxUnderlyingV2
    /// @dev Gated on the vault's `owner()` rather than the authorizer: the
    /// values are the vault's ERC-20 metadata, an owner surface like
    /// `setAuthorizer`. `owner()` is a call back into the vault, which
    /// resolves it from its own selector table without reaching this facet.
    function setUnderlying(string calldata newTicker, string calldata newName, string calldata newIsin)
        external
        override
        onlyDelegatecalled
    {
        _setUnderlying(newTicker, newName, newIsin);
    }

    /// @inheritdoc IStoxUnderlyingV2
    function setUnderlyingTicker(string calldata newTicker) external override onlyDelegatecalled {
        LibUnderlyingSnapshot.Lookup memory current = resolveUnderlying();
        _setUnderlying(newTicker, current.name, current.isin);
    }

    /// @inheritdoc IStoxUnderlyingV2
    function setUnderlyingName(string calldata newName) external override onlyDelegatecalled {
        LibUnderlyingSnapshot.Lookup memory current = resolveUnderlying();
        _setUnderlying(current.ticker, newName, current.isin);
    }

    /// @inheritdoc IStoxUnderlyingV2
    function setUnderlyingIsin(string calldata newIsin) external override onlyDelegatecalled {
        LibUnderlyingSnapshot.Lookup memory current = resolveUnderlying();
        _setUnderlying(current.ticker, current.name, newIsin);
    }

    function _setUnderlying(string memory newTicker, string memory newName, string memory newIsin) internal {
        if (msg.sender != IOwnable(address(this)).owner()) {
            revert OwnableUpgradeable.OwnableUnauthorizedAccount(msg.sender);
        }
        if (!LibSecurity.tickerWellFormed(bytes(newTicker))) revert MalformedUnderlyingTicker(newTicker);
        if (!LibSecurity.nameWellFormed(bytes(newName))) revert MalformedUnderlyingName(newName);
        if (!LibSecurity.isinWellFormed(newIsin)) revert MalformedUnderlyingIsin(newIsin);

        LibUnderlyingSnapshot.Lookup memory old = resolveUnderlying();
        emit UnderlyingSet(msg.sender, old.ticker, old.name, old.isin, newTicker, newName, newIsin);
        LibSecurity.UnderlyingStorage storage underlyingStorage = LibSecurity.getStorage();
        underlyingStorage.ticker = newTicker;
        underlyingStorage.name = newName;
        underlyingStorage.isin = newIsin;
        underlyingStorage.timestamp = uint256(block.timestamp);
    }

    /// @inheritdoc IStoxTokenConfigV1
    function initializeStoxToken(bytes calldata data) external override onlyDelegatecalled returns (bytes memory) {
        if (LibInitializableStorage.isInitialized()) revert StoxTokenAlreadyInitialized();
        if (data.length < 0x20) revert InvalidStoxTokenConfigTag(bytes32(0));
        bytes32 tag = abi.decode(data, (bytes32));
        if (tag != STOX_TOKEN_CONFIG_V1_TAG) revert InvalidStoxTokenConfigTag(tag);
        (, StoxTokenConfigV1 memory config) = abi.decode(data, (bytes32, StoxTokenConfigV1));
        if (keccak256(abi.encode(tag, config)) != keccak256(data)) revert NonCanonicalStoxTokenConfig();
        if (!LibSecurity.isinWellFormed(config.assetId.id)) revert MalformedAssetId(config.assetId.id);
        if (!LibSecurity.tickerWellFormed(bytes(config.listingTicker))) {
            revert MalformedListingTicker(config.listingTicker);
        }
        if (!LibSecurity.nameWellFormed(bytes(config.listingName))) revert MalformedListingName(config.listingName);

        LibStoxTokenConfig.StoxTokenConfigStorage storage tokenConfigStorage = LibStoxTokenConfig.getStorage();
        tokenConfigStorage.assetId = config.assetId;
        tokenConfigStorage.listingTicker = config.listingTicker;
        tokenConfigStorage.listingName = config.listingName;
        tokenConfigStorage.region = config.region;

        emit StoxTokenInitialized(msg.sender, config);

        return abi.encode(
            OFFCHAIN_ASSET_RECEIPT_VAULT_CONFIG_V4_TAG,
            OffchainAssetReceiptVaultConfigV4({
                name: LibSecurity.vaultName(config.listingName),
                symbol: LibSecurity.vaultSymbol(config.listingTicker),
                authority: config.authority,
                rbacName: config.rbacName,
                receiptBeaconName: config.receiptBeaconName,
                metadata: config.metadata,
                domainConfig: data
            })
        );
    }

    /// @dev Reverts when the snapshot root has no code. Empty for a legacy vault
    /// with no override.
    /// @return This vault's snapshot `asOf` and `found`, with `ticker`, `name`
    /// and `isin` from whichever of the override, snapshot or listing wins.
    function resolveUnderlying() internal view returns (LibUnderlyingSnapshot.Lookup memory) {
        LibUnderlyingSnapshot.Lookup memory resolved =
            LibUnderlyingSnapshot.lookup(UNDERLYING_SNAPSHOT_ROOT, address(this));
        LibSecurity.UnderlyingStorage storage o = LibSecurity.getStorage();
        if (o.timestamp > resolved.asOf || (!resolved.found && o.timestamp > 0)) {
            resolved.ticker = o.ticker;
            resolved.name = o.name;
            resolved.isin = o.isin;
            return resolved;
        }
        if (resolved.found) return resolved;
        LibStoxTokenConfig.StoxTokenConfigStorage storage c = LibStoxTokenConfig.getStorage();
        resolved.ticker = c.listingTicker;
        resolved.name = c.listingName;
        resolved.isin = c.assetId.id;
        return resolved;
    }

    /// @dev Authorize via the vault's authorizer. Since this facet is
    /// delegatecalled by the vault, `address(this)` is the vault and we can
    /// access its storage to find the authorizer. The `data` argument is
    /// forwarded so authorizers can apply per-action policy (e.g. rate-limiting
    /// by multiplier magnitude or action type).
    /// @param user The address requesting the action (typically `msg.sender`).
    /// @param permission The bytes32 permission constant identifying the action.
    /// @param data ABI-encoded action context. For schedule:
    /// `abi.encode(bytes32 typeHash, uint64 effectiveTime, bytes parameters)`.
    /// For cancel: `abi.encode(uint256 actionId)`.
    function authorizeAction(address user, bytes32 permission, bytes memory data) internal {
        IAuthorizeV1 auth = OffchainAssetReceiptVault(payable(address(this))).authorizer();
        auth.authorize(user, permission, data);
    }
}
