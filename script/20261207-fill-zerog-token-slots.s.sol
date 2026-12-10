// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC4626} from "@openzeppelin-contracts-5.7.0/interfaces/IERC4626.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {SafeBundleScript} from "rain-deploy-0.1.57/src/abstract/SafeBundleScript.sol";
import {SafeTx} from "rain-deploy-0.1.57/src/lib/LibSafeTx.sol";
import {ICloneableV2} from "rain-factory-0.2.34/src/interface/ICloneableV2.sol";
import {
    OffchainAssetReceiptVault,
    OffchainAssetReceiptVaultConfigV2
} from "rain-vats-0.2.37/src/abstract/OffchainAssetReceiptVault.sol";
import {ReceiptVaultConfigV2} from "rain-vats-0.2.37/src/abstract/ReceiptVault.sol";
import {IReceiptV3} from "rain-vats-0.2.37/src/interface/IReceiptV3.sol";
import {IReceiptVaultV3} from "rain-vats-0.2.37/src/interface/IReceiptVaultV3.sol";

import {StoxSafeBundleScript} from "../src/abstract/StoxSafeBundleScript.sol";
import {IStoxScript, ScriptDeclaration} from "../src/interface/IStoxScript.sol";
import {IAuthorisable} from "../src/interface/IAuthorisable.sol";
import {IStoxUnifiedDeployerV1} from "../src/interface/IStoxUnifiedDeployerV1.sol";
import {LibProdDeployV4} from "../src/generated/LibProdDeployV4.sol";
import {LibBeaconInvariants} from "../src/lib/LibBeaconInvariants.sol";
import {LibClosureInvariants} from "../src/lib/LibClosureInvariants.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../src/lib/LibTimelockInvariants.sol";
import {TokenInstance} from "../src/lib/LibTokenInvariants.sol";

/// @notice The 0.1.1 deployers are out of step, short of the 65 production tokens, or off the post-state count.
/// @param vaultDeployerNonce The receipt-vault beacon-set deployer's nonce.
/// @param wrapperDeployerNonce The wrapper beacon-set deployer's nonce.
error ZerogSlotsOutOfStep(uint256 vaultDeployerNonce, uint256 wrapperDeployerNonce);

/// @notice The deployers are in step at a count other than the 65 production tokens or the placeholders' count.
/// @param created The number of tokens the deployers have created.
error ZerogSlotsTaken(uint256 created);

/// @notice A placeholder's address already holds code before the bundle.
/// @param slot The deployers' creation index.
/// @param occupied The address.
error ZerogSlotOccupied(uint256 slot, address occupied);

/// @notice A created placeholder is not wired, owned, named, empty, uncertified or its own authoriser as expected.
/// @param slot The deployers' creation index.
/// @param field What does not match.
error ZerogSlotMismatch(uint256 slot, string field);

/// @notice One placeholder: the test name and symbol the fill gives the token at its slot.
/// @param name The vault's name.
/// @param symbol The vault's symbol.
struct ZerogSlotPlaceholder {
    string name;
    string symbol;
}

/// @notice This script's declaration on the root line, after the authoriser initial admin binding.
/// @return The declaration.
function fillZerogTokenSlotsDeclaration() pure returns (ScriptDeclaration memory) {
    return ScriptDeclaration({
        id: LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS,
        onto: LibStoxMigrations.BIND_AUTHORISER_INITIAL_ADMIN,
        history: false
    });
}

/// @title FillZerogTokenSlots
/// @notice Per-chain Safe bundle: on 0G, creates two zero-supply placeholder tokens at creation indexes 65 and 66
/// through the 0.1.1 unified deployer, hands each vault to the governance timelock, then records; once the
/// placeholders landed, it only probes and records; elsewhere the record alone. Creation order sets token addresses, so
/// the placeholders bring 0G's deployers to Ethereum's creation count and the next 0G token lands at Ethereum's
/// addresses. The placeholders carry test names and symbols, not those of Ethereum's tokens in the same slots.
/// @dev No `setAuthorizer`: each vault stays its own authoriser, which refuses every permission, so nothing can be
/// minted until the timelock sets one. As in `20261119-create-zerog-tokens`, `initialize` probes at the next predicted
/// vault and wrapper revert the bundle if another creation lands first.
/// 0G only: HyperEVM and Robinhood have the same two-slot gap and need their own fill before any new token there.
/// Parity holds only while both chains create the same tokens in the same order; no script on 0G can check Ethereum's.
contract FillZerogTokenSlots is StoxSafeBundleScript, IStoxScript {
    /// @notice The deployers' creation index of the first slot: right after the 65 0G production tokens.
    uint256 internal constant FIRST_SLOT = 65;

    /// @notice Bundle entries per slot: the creation and `transferOwnership`.
    uint256 internal constant TXS_PER_SLOT = 2;

    /// @notice Bundle entries before the first slot: the vault and wrapper `initialize` probes.
    uint256 internal constant PROBE_COUNT = 2;

    /// @notice The receipt-vault beacon-set deployer's nonce before its first token: its constructor's two beacons.
    uint256 internal constant VAULT_DEPLOYER_FIRST_NONCE = 3;

    /// @notice The wrapper beacon-set deployer's nonce before its first wrapper.
    uint256 internal constant WRAPPER_DEPLOYER_FIRST_NONCE = 1;

    /// @inheritdoc IStoxScript
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return fillZerogTokenSlotsDeclaration();
    }

    /// @inheritdoc SafeBundleScript
    function bundleName() internal pure override returns (string memory) {
        return "ST0x: create the 66th and 67th 0G tokens as zero-supply placeholders through the 0.1.1 unified deployer";
    }

    /// @inheritdoc SafeBundleScript
    function artifactPath() internal view virtual override returns (string memory) {
        return string.concat("out/20261207-fill-zerog-token-slots-", vm.toString(block.chainid), ".json");
    }

    /// @inheritdoc SafeBundleScript
    function safe() internal view override returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
    }

    /// @notice The chain's governance timelock.
    /// @return The timelock.
    function timelock() internal view returns (address) {
        return LibTimelockInvariants.timelockForChainId(block.chainid);
    }

    /// @notice The placeholders in creation order on 0G; none elsewhere.
    /// @return slotPlaceholders The placeholders.
    function placeholders() internal view returns (ZerogSlotPlaceholder[] memory slotPlaceholders) {
        if (block.chainid != LibSafeInvariants.ZEROG_CHAIN_ID) return new ZerogSlotPlaceholder[](0);
        slotPlaceholders = new ZerogSlotPlaceholder[](2);
        slotPlaceholders[0] = ZerogSlotPlaceholder({name: "ST0x Placeholder 66", symbol: "PLACEHOLDER66"});
        slotPlaceholders[1] = ZerogSlotPlaceholder({name: "ST0x Placeholder 67", symbol: "PLACEHOLDER67"});
    }

    /// @notice The addresses the 0.1.1 deployers give the token at creation index `slot`.
    /// @param slot The deployers' creation index.
    /// @return The token, with no underlying.
    function token(uint256 slot) internal pure returns (TokenInstance memory) {
        address vaultDeployer = LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1;
        return TokenInstance({
            underlying: "",
            receipt: vm.computeCreateAddress(vaultDeployer, VAULT_DEPLOYER_FIRST_NONCE + 2 * slot),
            receiptVault: vm.computeCreateAddress(vaultDeployer, VAULT_DEPLOYER_FIRST_NONCE + 2 * slot + 1),
            wrappedTokenVault: vm.computeCreateAddress(
                LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1, WRAPPER_DEPLOYER_FIRST_NONCE + slot
            )
        });
    }

    /// @notice Reverts unless the deployers have created exactly `created` tokens and nothing else.
    /// @param created The number of tokens.
    function assertDeployersAt(uint256 created) internal view {
        uint256 vaultNonce = vm.getNonce(LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1);
        uint256 wrapperNonce = vm.getNonce(LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1);
        if (
            vaultNonce != VAULT_DEPLOYER_FIRST_NONCE + 2 * created
                || wrapperNonce != WRAPPER_DEPLOYER_FIRST_NONCE + created
        ) {
            revert ZerogSlotsOutOfStep(vaultNonce, wrapperNonce);
        }
    }

    /// @notice Whether 0G's deployers already hold exactly the placeholders; refuses any other creation since the 65th.
    /// @return True at the placeholders' count with each placeholder as `assertPlaceholder` expects, false at 65.
    function filled() internal view returns (bool) {
        uint256 vaultNonce = vm.getNonce(LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1);
        uint256 wrapperNonce = vm.getNonce(LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1);
        if (
            vaultNonce < VAULT_DEPLOYER_FIRST_NONCE + 2 * FIRST_SLOT
                || (vaultNonce - VAULT_DEPLOYER_FIRST_NONCE) % 2 != 0
                || wrapperNonce != WRAPPER_DEPLOYER_FIRST_NONCE + (vaultNonce - VAULT_DEPLOYER_FIRST_NONCE) / 2
        ) {
            revert ZerogSlotsOutOfStep(vaultNonce, wrapperNonce);
        }
        uint256 created = wrapperNonce - WRAPPER_DEPLOYER_FIRST_NONCE;
        if (created == FIRST_SLOT) return false;
        ZerogSlotPlaceholder[] memory slotPlaceholders = placeholders();
        if (created != FIRST_SLOT + slotPlaceholders.length) revert ZerogSlotsTaken(created);
        bytes32[4] memory proxyCodehashes = LibBeaconInvariants.prodTokenProxyCodehashesForChainId(block.chainid);
        for (uint256 i = 0; i < slotPlaceholders.length; i++) {
            assertPlaceholder(FIRST_SLOT + i, slotPlaceholders[i], proxyCodehashes);
        }
        return true;
    }

    /// @inheritdoc SafeBundleScript
    function preflight() internal view override {
        address chainSafe = address(safe());
        LibStoxMigrations.assertNext(fillZerogTokenSlotsDeclaration(), chainSafe);
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe());
        LibTimelockInvariants.assertTimelockState(timelock(), chainSafe);
        if (block.chainid != LibSafeInvariants.ZEROG_CHAIN_ID) return;

        LibClosureInvariants.assertClosureContract(
            LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1, LibProdDeployV4.STOX_UNIFIED_DEPLOYER_CODEHASH_0_1_1
        );
        LibClosureInvariants.assertClosureContract(
            LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1,
            LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_CODEHASH_0_1_1
        );
        LibClosureInvariants.assertClosureContract(
            LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1,
            LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_CODEHASH_0_1_1
        );
        // The 0.1.30 vault's `fallback()` delegatecalls the facet, and a facet with no code silently no-ops.
        LibClosureInvariants.assertClosureContract(
            LibProdDeployV4.STOX_CORPORATE_ACTIONS_FACET_0_1_30,
            LibProdDeployV4.STOX_CORPORATE_ACTIONS_FACET_CODEHASH_0_1_30
        );
        assertBeacons();
        if (filled()) return;
        for (uint256 slot = FIRST_SLOT; slot < FIRST_SLOT + placeholders().length; slot++) {
            TokenInstance memory next = token(slot);
            if (next.receipt.code.length != 0) revert ZerogSlotOccupied(slot, next.receipt);
            if (next.receiptVault.code.length != 0) revert ZerogSlotOccupied(slot, next.receiptVault);
            if (next.wrappedTokenVault.code.length != 0) revert ZerogSlotOccupied(slot, next.wrappedTokenVault);
        }
    }

    /// @notice Reverts unless the four in-use beacons are owned by the timelock and each of the three token beacons
    /// serves the implementation every other 0.1.1 chain serves.
    function assertBeacons() internal view {
        LibBeaconInvariants.assertProdBeaconsOwnedBy(block.chainid, timelock());
        address[4] memory beacons = LibBeaconInvariants.prodBeaconsForChainId(block.chainid);
        address[4] memory impls = LibBeaconInvariants.prodExpectedImplementationsForChainId(block.chainid);
        bytes32[4] memory codehashes = LibBeaconInvariants.prodBeaconCodehashesForChainId(block.chainid);
        for (uint256 i = 0; i <= LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX; i++) {
            LibBeaconInvariants.assertBeaconInvariants(beacons[i], timelock(), impls[i], codehashes[i]);
        }
    }

    /// @inheritdoc SafeBundleScript
    function authorBundle() internal view override returns (SafeTx[] memory) {
        ZerogSlotPlaceholder[] memory slotPlaceholders = placeholders();
        if (slotPlaceholders.length == 0) return LibStoxMigrations.recordOnlyBundle(fillZerogTokenSlotsDeclaration());
        // Once the placeholders landed, only the probes at the slot after them guard the record.
        uint256 fresh = filled() ? 0 : slotPlaceholders.length;
        SafeTx[] memory txs = new SafeTx[](PROBE_COUNT + fresh * TXS_PER_SLOT + 1);
        TokenInstance memory first = token(FIRST_SLOT + slotPlaceholders.length - fresh);
        txs[0] = callTx(first.receiptVault, abi.encodeCall(ICloneableV2.initialize, ("")));
        txs[1] = callTx(first.wrappedTokenVault, abi.encodeCall(ICloneableV2.initialize, ("")));
        for (uint256 i = 0; i < fresh; i++) {
            uint256 at = PROBE_COUNT + i * TXS_PER_SLOT;
            txs[at] = callTx(
                LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1,
                abi.encodeCall(
                    IStoxUnifiedDeployerV1.newTokenAndWrapperVault,
                    (OffchainAssetReceiptVaultConfigV2({
                            initialAdmin: address(safe()),
                            receiptVaultConfig: ReceiptVaultConfigV2({
                                asset: address(0),
                                name: slotPlaceholders[i].name,
                                symbol: slotPlaceholders[i].symbol,
                                receipt: address(0)
                            })
                        }))
                )
            );
            txs[at + 1] =
                callTx(token(FIRST_SLOT + i).receiptVault, abi.encodeCall(Ownable.transferOwnership, (timelock())));
        }
        txs[txs.length - 1] = LibStoxMigrations.recordTx(fillZerogTokenSlotsDeclaration());
        return txs;
    }

    /// @notice A value-free CALL bundle entry.
    /// @param to The target.
    /// @param data The calldata.
    /// @return The entry.
    function callTx(address to, bytes memory data) internal pure returns (SafeTx memory) {
        return SafeTx({to: to, value: 0, data: data, operation: Enum.Operation.Call});
    }

    /// @inheritdoc SafeBundleScript
    function assertPostState() internal view override {
        LibStoxMigrations.assertRecorded(fillZerogTokenSlotsDeclaration());
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe());
        if (block.chainid != LibSafeInvariants.ZEROG_CHAIN_ID) return;
        assertBeacons();
        ZerogSlotPlaceholder[] memory slotPlaceholders = placeholders();
        assertDeployersAt(FIRST_SLOT + slotPlaceholders.length);
        bytes32[4] memory proxyCodehashes = LibBeaconInvariants.prodTokenProxyCodehashesForChainId(block.chainid);
        for (uint256 i = 0; i < slotPlaceholders.length; i++) {
            assertPlaceholder(FIRST_SLOT + i, slotPlaceholders[i], proxyCodehashes);
        }
    }

    /// @notice Reverts unless slot `slot` holds `placeholder`: wired, owned by the timelock, its own authoriser,
    /// named, empty, never minted, uncertified.
    /// @param slot The deployers' creation index.
    /// @param placeholder The placeholder.
    /// @param proxyCodehashes The chain's token proxy code hashes.
    function assertPlaceholder(uint256 slot, ZerogSlotPlaceholder memory placeholder, bytes32[4] memory proxyCodehashes)
        internal
        view
    {
        TokenInstance memory created = token(slot);
        if (created.receipt.codehash != proxyCodehashes[LibBeaconInvariants.RECEIPT_BEACON_INDEX]) {
            revert ZerogSlotMismatch(slot, "receipt proxy");
        }
        if (created.receiptVault.codehash != proxyCodehashes[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX]) {
            revert ZerogSlotMismatch(slot, "vault proxy");
        }
        if (created.wrappedTokenVault.codehash != proxyCodehashes[LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX])
        {
            revert ZerogSlotMismatch(slot, "wrapper proxy");
        }
        if (address(IReceiptVaultV3(payable(created.receiptVault)).receipt()) != created.receipt) {
            revert ZerogSlotMismatch(slot, "vault receipt");
        }
        if (IReceiptV3(created.receipt).manager() != created.receiptVault) {
            revert ZerogSlotMismatch(slot, "receipt manager");
        }
        if (IERC4626(created.wrappedTokenVault).asset() != created.receiptVault) {
            revert ZerogSlotMismatch(slot, "wrapper asset");
        }
        if (Ownable(created.receiptVault).owner() != timelock()) revert ZerogSlotMismatch(slot, "owner");
        if (IAuthorisable(created.receiptVault).authorizer() != created.receiptVault) {
            revert ZerogSlotMismatch(slot, "authoriser");
        }
        if (keccak256(bytes(IERC20Metadata(created.receiptVault).name())) != keccak256(bytes(placeholder.name))) {
            revert ZerogSlotMismatch(slot, "name");
        }
        if (keccak256(bytes(IERC20Metadata(created.receiptVault).symbol())) != keccak256(bytes(placeholder.symbol))) {
            revert ZerogSlotMismatch(slot, "symbol");
        }
        if (
            keccak256(bytes(IERC20Metadata(created.wrappedTokenVault).name()))
                != keccak256(bytes(string.concat("Wrapped ", placeholder.name)))
        ) {
            revert ZerogSlotMismatch(slot, "wrapper name");
        }
        if (
            keccak256(bytes(IERC20Metadata(created.wrappedTokenVault).symbol()))
                != keccak256(bytes(string.concat("w", placeholder.symbol)))
        ) {
            revert ZerogSlotMismatch(slot, "wrapper symbol");
        }
        if (
            keccak256(bytes(IReceiptV3(created.receipt).symbol()))
                != keccak256(bytes(string.concat(placeholder.symbol, " RCPT")))
        ) {
            revert ZerogSlotMismatch(slot, "receipt symbol");
        }
        if (IERC20Metadata(created.receiptVault).totalSupply() != 0) revert ZerogSlotMismatch(slot, "vault supply");
        if (IERC20Metadata(created.wrappedTokenVault).totalSupply() != 0) {
            revert ZerogSlotMismatch(slot, "wrapper supply");
        }
        if (OffchainAssetReceiptVault(payable(created.receiptVault)).highwaterId() != 0) {
            revert ZerogSlotMismatch(slot, "minted before");
        }
        if (!OffchainAssetReceiptVault(payable(created.receiptVault)).isCertificationExpired()) {
            revert ZerogSlotMismatch(slot, "certified");
        }
    }
}
