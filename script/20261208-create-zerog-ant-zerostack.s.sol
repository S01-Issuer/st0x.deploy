// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC4626} from "@openzeppelin-contracts-5.7.0/interfaces/IERC4626.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {SafeBundleScript} from "rain-deploy-0.1.47/src/abstract/SafeBundleScript.sol";
import {SafeTx} from "rain-deploy-0.1.47/src/lib/LibSafeTx.sol";
import {ICloneableV2} from "rain-factory-0.2.26/src/interface/ICloneableV2.sol";
import {
    OffchainAssetReceiptVault,
    OffchainAssetReceiptVaultConfigV2
} from "rain-vats-0.2.30/src/abstract/OffchainAssetReceiptVault.sol";
import {ReceiptVaultConfigV2} from "rain-vats-0.2.30/src/abstract/ReceiptVault.sol";
import {IReceiptV3} from "rain-vats-0.2.30/src/interface/IReceiptV3.sol";
import {IReceiptVaultV3} from "rain-vats-0.2.30/src/interface/IReceiptVaultV3.sol";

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

/// @notice The 0.1.1 deployers are out of step, or short of the slot fill's count.
/// @param vaultDeployerNonce The receipt-vault beacon-set deployer's nonce.
/// @param wrapperDeployerNonce The wrapper beacon-set deployer's nonce.
error ZerogNewTokensOutOfStep(uint256 vaultDeployerNonce, uint256 wrapperDeployerNonce);

/// @notice The deployers are in step at a count other than the slot fill's or the new tokens'.
/// @param created The number of tokens the deployers have created.
error ZerogNewTokensSlotsTaken(uint256 created);

/// @notice A new token's address already holds code before the bundle.
/// @param slot The deployers' creation index.
/// @param occupied The address.
error ZerogNewTokenSlotOccupied(uint256 slot, address occupied);

/// @notice A created token is not wired, owned, named or empty as expected, has another authoriser than itself, or was
/// ever minted or certified.
/// @param slot The deployers' creation index.
/// @param field What does not match.
error ZerogNewTokenMismatch(uint256 slot, string field);

/// @notice One new token's name and symbol.
/// @param name The vault's name.
/// @param symbol The vault's symbol.
struct ZerogNewToken {
    string name;
    string symbol;
}

/// @notice This script's declaration on the root line, after the 0G token slot fill.
/// @return The declaration.
function createZerogAntZerostackDeclaration() pure returns (ScriptDeclaration memory) {
    return ScriptDeclaration({
        id: LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK, onto: LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS, history: false
    });
}

/// @title CreateZerogAntZerostack
/// @notice Per-chain Safe bundle: on 0G, creates tANT then tZSTK through the 0.1.1 unified deployer right after the
/// slot fill, so each lands at the addresses Ethereum's next creation gets, hands each vault to the governance
/// timelock, then records; once both landed, it only probes and records; elsewhere the record alone.
/// @dev No `setAuthorizer`: each vault stays its own authoriser, which refuses every permission, so nothing can be
/// minted until the timelock points it at an authoriser. As in the fill, `initialize` probes at the next predicted
/// vault and wrapper revert the bundle if another creation lands first.
contract CreateZerogAntZerostack is StoxSafeBundleScript, IStoxScript {
    /// @notice The deployers' creation index of the first new token: right after the slot fill's two copies.
    uint256 internal constant FIRST_SLOT = 67;

    /// @notice Bundle entries per token: the creation and `transferOwnership`.
    uint256 internal constant TXS_PER_SLOT = 2;

    /// @notice Bundle entries before the first token: the vault and wrapper `initialize` probes.
    uint256 internal constant PROBE_COUNT = 2;

    /// @notice The receipt-vault beacon-set deployer's nonce before its first token: its constructor's two beacons.
    uint256 internal constant VAULT_DEPLOYER_FIRST_NONCE = 3;

    /// @notice The wrapper beacon-set deployer's nonce before its first wrapper.
    uint256 internal constant WRAPPER_DEPLOYER_FIRST_NONCE = 1;

    /// @inheritdoc IStoxScript
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return createZerogAntZerostackDeclaration();
    }

    /// @inheritdoc SafeBundleScript
    function bundleName() internal pure override returns (string memory) {
        return "ST0x: create tANT and tZSTK on 0G, unmintable, through the 0.1.1 unified deployer";
    }

    /// @inheritdoc SafeBundleScript
    function artifactPath() internal view virtual override returns (string memory) {
        return string.concat("out/20261208-create-zerog-ant-zerostack-", vm.toString(block.chainid), ".json");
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

    /// @notice The new tokens in creation order on 0G; none elsewhere.
    /// @return tokens The tokens.
    function newTokens() internal view returns (ZerogNewToken[] memory tokens) {
        if (block.chainid != LibSafeInvariants.ZEROG_CHAIN_ID) return new ZerogNewToken[](0);
        tokens = new ZerogNewToken[](2);
        tokens[0] = ZerogNewToken({name: "Anthropic, PBC ST0x", symbol: "tANT"});
        tokens[1] = ZerogNewToken({name: "ZeroStack Corp. ST0x", symbol: "tZSTK"});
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

    /// @notice How many tokens the deployers have created, refusing deployers out of step or short of the fill.
    /// @return count The number of tokens.
    function createdCount() internal view returns (uint256 count) {
        uint256 vaultNonce = vm.getNonce(LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1);
        uint256 wrapperNonce = vm.getNonce(LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1);
        if (
            vaultNonce < VAULT_DEPLOYER_FIRST_NONCE + 2 * FIRST_SLOT
                || (vaultNonce - VAULT_DEPLOYER_FIRST_NONCE) % 2 != 0
                || wrapperNonce != WRAPPER_DEPLOYER_FIRST_NONCE + (vaultNonce - VAULT_DEPLOYER_FIRST_NONCE) / 2
        ) {
            revert ZerogNewTokensOutOfStep(vaultNonce, wrapperNonce);
        }
        count = wrapperNonce - WRAPPER_DEPLOYER_FIRST_NONCE;
    }

    /// @notice Whether 0G's deployers already hold exactly the new tokens; refuses any other creation since the fill.
    /// @return True at the new tokens' count with each as `assertNewToken` expects, false at the fill's count.
    function landed() internal view returns (bool) {
        uint256 count = createdCount();
        if (count == FIRST_SLOT) return false;
        ZerogNewToken[] memory tokens = newTokens();
        if (count != FIRST_SLOT + tokens.length) revert ZerogNewTokensSlotsTaken(count);
        bytes32[4] memory proxyCodehashes = LibBeaconInvariants.prodTokenProxyCodehashesForChainId(block.chainid);
        for (uint256 i = 0; i < tokens.length; i++) {
            assertNewToken(FIRST_SLOT + i, tokens[i], proxyCodehashes);
        }
        return true;
    }

    /// @inheritdoc SafeBundleScript
    function preflight() internal view override {
        address chainSafe = address(safe());
        LibStoxMigrations.assertNext(createZerogAntZerostackDeclaration(), chainSafe);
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
        if (landed()) return;
        for (uint256 slot = FIRST_SLOT; slot < FIRST_SLOT + newTokens().length; slot++) {
            TokenInstance memory next = token(slot);
            if (next.receipt.code.length != 0) revert ZerogNewTokenSlotOccupied(slot, next.receipt);
            if (next.receiptVault.code.length != 0) revert ZerogNewTokenSlotOccupied(slot, next.receiptVault);
            if (next.wrappedTokenVault.code.length != 0) {
                revert ZerogNewTokenSlotOccupied(slot, next.wrappedTokenVault);
            }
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
        ZerogNewToken[] memory tokens = newTokens();
        if (tokens.length == 0) return LibStoxMigrations.recordOnlyBundle(createZerogAntZerostackDeclaration());
        // Once the tokens landed, only the probes at the slot after them guard the record.
        uint256 fresh = landed() ? 0 : tokens.length;
        SafeTx[] memory txs = new SafeTx[](PROBE_COUNT + fresh * TXS_PER_SLOT + 1);
        TokenInstance memory first = token(FIRST_SLOT + tokens.length - fresh);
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
                                asset: address(0), name: tokens[i].name, symbol: tokens[i].symbol, receipt: address(0)
                            })
                        }))
                )
            );
            txs[at + 1] =
                callTx(token(FIRST_SLOT + i).receiptVault, abi.encodeCall(Ownable.transferOwnership, (timelock())));
        }
        txs[txs.length - 1] = LibStoxMigrations.recordTx(createZerogAntZerostackDeclaration());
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
        LibStoxMigrations.assertRecorded(createZerogAntZerostackDeclaration());
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe());
        if (block.chainid != LibSafeInvariants.ZEROG_CHAIN_ID) return;
        assertBeacons();
        ZerogNewToken[] memory tokens = newTokens();
        uint256 count = createdCount();
        if (count != FIRST_SLOT + tokens.length) revert ZerogNewTokensSlotsTaken(count);
        bytes32[4] memory proxyCodehashes = LibBeaconInvariants.prodTokenProxyCodehashesForChainId(block.chainid);
        for (uint256 i = 0; i < tokens.length; i++) {
            assertNewToken(FIRST_SLOT + i, tokens[i], proxyCodehashes);
        }
    }

    /// @notice Reverts unless slot `slot` holds `expected`: wired, owned by the timelock, its own authoriser, named,
    /// empty, never minted and not certified.
    /// @param slot The deployers' creation index.
    /// @param expected The token.
    /// @param proxyCodehashes The chain's token proxy code hashes.
    function assertNewToken(uint256 slot, ZerogNewToken memory expected, bytes32[4] memory proxyCodehashes)
        internal
        view
    {
        TokenInstance memory instance = token(slot);
        if (instance.receipt.codehash != proxyCodehashes[LibBeaconInvariants.RECEIPT_BEACON_INDEX]) {
            revert ZerogNewTokenMismatch(slot, "receipt proxy");
        }
        if (instance.receiptVault.codehash != proxyCodehashes[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX]) {
            revert ZerogNewTokenMismatch(slot, "vault proxy");
        }
        if (
            instance.wrappedTokenVault.codehash != proxyCodehashes[LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX]
        ) {
            revert ZerogNewTokenMismatch(slot, "wrapper proxy");
        }
        if (address(IReceiptVaultV3(payable(instance.receiptVault)).receipt()) != instance.receipt) {
            revert ZerogNewTokenMismatch(slot, "vault receipt");
        }
        if (IReceiptV3(instance.receipt).manager() != instance.receiptVault) {
            revert ZerogNewTokenMismatch(slot, "receipt manager");
        }
        if (IERC4626(instance.wrappedTokenVault).asset() != instance.receiptVault) {
            revert ZerogNewTokenMismatch(slot, "wrapper asset");
        }
        if (Ownable(instance.receiptVault).owner() != timelock()) revert ZerogNewTokenMismatch(slot, "owner");
        if (IAuthorisable(instance.receiptVault).authorizer() != instance.receiptVault) {
            revert ZerogNewTokenMismatch(slot, "authoriser");
        }
        if (keccak256(bytes(IERC20Metadata(instance.receiptVault).name())) != keccak256(bytes(expected.name))) {
            revert ZerogNewTokenMismatch(slot, "name");
        }
        if (keccak256(bytes(IERC20Metadata(instance.receiptVault).symbol())) != keccak256(bytes(expected.symbol))) {
            revert ZerogNewTokenMismatch(slot, "symbol");
        }
        if (
            keccak256(bytes(IERC20Metadata(instance.wrappedTokenVault).name()))
                != keccak256(bytes(string.concat("Wrapped ", expected.name)))
        ) {
            revert ZerogNewTokenMismatch(slot, "wrapper name");
        }
        if (
            keccak256(bytes(IERC20Metadata(instance.wrappedTokenVault).symbol()))
                != keccak256(bytes(string.concat("w", expected.symbol)))
        ) {
            revert ZerogNewTokenMismatch(slot, "wrapper symbol");
        }
        if (
            keccak256(bytes(IReceiptV3(instance.receipt).symbol()))
                != keccak256(bytes(string.concat(expected.symbol, " RCPT")))
        ) {
            revert ZerogNewTokenMismatch(slot, "receipt symbol");
        }
        if (IERC20Metadata(instance.receiptVault).totalSupply() != 0) {
            revert ZerogNewTokenMismatch(slot, "vault supply");
        }
        if (IERC20Metadata(instance.wrappedTokenVault).totalSupply() != 0) {
            revert ZerogNewTokenMismatch(slot, "wrapper supply");
        }
        // A look-alike created by anyone else could have been minted, burnt back to zero and handed over.
        if (OffchainAssetReceiptVault(payable(instance.receiptVault)).highwaterId() != 0) {
            revert ZerogNewTokenMismatch(slot, "minted before");
        }
        if (!OffchainAssetReceiptVault(payable(instance.receiptVault)).isCertificationExpired()) {
            revert ZerogNewTokenMismatch(slot, "certified");
        }
    }
}
