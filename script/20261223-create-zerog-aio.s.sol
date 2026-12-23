// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC4626} from "@openzeppelin-contracts-5.7.0/interfaces/IERC4626.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {SafeBundleScript} from "rain-deploy-0.1.62/src/abstract/SafeBundleScript.sol";
import {SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {ICloneableV2} from "rain-factory-0.2.40/src/interface/ICloneableV2.sol";
import {
    OffchainAssetReceiptVault,
    OffchainAssetReceiptVaultConfigV2
} from "rain-vats-0.2.42/src/abstract/OffchainAssetReceiptVault.sol";
import {ReceiptVaultConfigV2} from "rain-vats-0.2.42/src/abstract/ReceiptVault.sol";
import {IReceiptV3} from "rain-vats-0.2.42/src/interface/IReceiptV3.sol";
import {IReceiptVaultV3} from "rain-vats-0.2.42/src/interface/IReceiptVaultV3.sol";

import {
    VAULT_DEPLOYER_0_1_1_FIRST_NONCE,
    WRAPPER_DEPLOYER_0_1_1_FIRST_NONCE,
    ZEROG_NEW_TOKEN_COUNT,
    ZEROG_NEW_TOKENS_FIRST_SLOT,
    ZerogNewToken,
    ZerogNewTokenMismatch,
    ZerogNewTokensOutOfStep,
    ZerogNewTokensSlotsTaken
} from "./20261208-create-zerog-ant-zerostack.s.sol";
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

/// @dev The 0.1.1 deployers' creation index of tAIO: right after tANT and tZSTK.
uint256 constant ZEROG_AIO_SLOT = ZEROG_NEW_TOKENS_FIRST_SLOT + ZEROG_NEW_TOKEN_COUNT;

/// @notice The token the bundle creates on 0G. Its name and symbol are final once created.
/// @return The name and symbol of tAIO.
function zerogAioToken() pure returns (ZerogNewToken memory) {
    return ZerogNewToken({name: "Virtus Artificial Intelligence & Technology Opportunities Fund ST0x", symbol: "tAIO"});
}

/// @notice This script's declaration on the root line, after tANT and tZSTK.
/// @return The declaration.
function createZerogAioDeclaration() pure returns (ScriptDeclaration memory) {
    return ScriptDeclaration({
        id: LibStoxMigrations.CREATE_ZEROG_AIO, onto: LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK, history: false
    });
}

/// @title CreateZerogAio
/// @notice Per-chain Safe bundle: on 0G, creates tAIO through the 0.1.1 unified deployer right after tANT and tZSTK,
/// at creation index 69, hands the vault to the governance timelock, then records; elsewhere the record alone. A token
/// already in the slot is refused, never recorded over: the bundle creates and records atomically, so it is not its
/// own.
/// @dev No `setAuthorizer`: the vault stays its own authoriser, which refuses every permission, so nothing can be
/// minted until the timelock points it at an authoriser. `initialize` probes at the predicted vault and wrapper revert
/// the bundle if another creation lands first.
contract CreateZerogAio is StoxSafeBundleScript, IStoxScript {
    /// @notice The deployers' creation index of tAIO.
    uint256 internal constant SLOT = ZEROG_AIO_SLOT;

    /// @notice Bundle entries before the creation: the vault and wrapper `initialize` probes.
    uint256 internal constant PROBE_COUNT = 2;

    /// @notice The receipt-vault beacon-set deployer's nonce before its first token: its constructor's two beacons.
    uint256 internal constant VAULT_DEPLOYER_FIRST_NONCE = VAULT_DEPLOYER_0_1_1_FIRST_NONCE;

    /// @notice The wrapper beacon-set deployer's nonce before its first wrapper.
    uint256 internal constant WRAPPER_DEPLOYER_FIRST_NONCE = WRAPPER_DEPLOYER_0_1_1_FIRST_NONCE;

    /// @inheritdoc IStoxScript
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return createZerogAioDeclaration();
    }

    /// @inheritdoc SafeBundleScript
    function bundleName() internal pure override returns (string memory) {
        return "ST0x: create tAIO on 0G, unmintable, through the 0.1.1 unified deployer";
    }

    /// @inheritdoc SafeBundleScript
    function artifactPath() internal view virtual override returns (string memory) {
        return string.concat("out/20261223-create-zerog-aio-", vm.toString(block.chainid), ".json");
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

    /// @notice Whether the bundle creates tAIO here: on 0G only.
    /// @return True on 0G.
    function createsHere() internal view returns (bool) {
        return block.chainid == LibSafeInvariants.ZEROG_CHAIN_ID;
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

    /// @notice How many tokens the deployers have created, refusing deployers out of step or short of tAIO's slot.
    /// @return count The number of tokens.
    function createdCount() internal view returns (uint256 count) {
        uint256 vaultNonce = vm.getNonce(LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1);
        uint256 wrapperNonce = vm.getNonce(LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1);
        if (
            vaultNonce < VAULT_DEPLOYER_FIRST_NONCE + 2 * SLOT || (vaultNonce - VAULT_DEPLOYER_FIRST_NONCE) % 2 != 0
                || wrapperNonce != WRAPPER_DEPLOYER_FIRST_NONCE + (vaultNonce - VAULT_DEPLOYER_FIRST_NONCE) / 2
        ) {
            revert ZerogNewTokensOutOfStep(vaultNonce, wrapperNonce);
        }
        count = wrapperNonce - WRAPPER_DEPLOYER_FIRST_NONCE;
    }

    /// @notice Reverts unless 0G's deployers stand exactly at tAIO's slot.
    function assertAtTheSlot() internal view {
        uint256 count = createdCount();
        if (count != SLOT) revert ZerogNewTokensSlotsTaken(count);
    }

    /// @inheritdoc SafeBundleScript
    function preflight() internal view override {
        address chainSafe = address(safe());
        LibStoxMigrations.assertNext(createZerogAioDeclaration(), chainSafe);
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe());
        LibTimelockInvariants.assertTimelockState(timelock(), chainSafe);
        if (!createsHere()) return;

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
        assertAtTheSlot();
    }

    /// @notice Reverts unless the four in-use beacons are owned by the timelock and each of the three token beacons
    /// serves the implementation every other 0.1.1 chain serves.
    function assertBeacons() internal view {
        LibBeaconInvariants.assertProdBeaconsOwnedBy(block.chainid, timelock());
        address[4] memory beacons = LibBeaconInvariants.prodBeaconsForChainId(block.chainid);
        address[4] memory impls = LibBeaconInvariants.prodExpectedImplementationsForChainId(block.chainid);
        bytes32[4] memory codehashes = LibBeaconInvariants.prodBeaconCodehashesForChainId(block.chainid);
        for (
            uint256 beaconIndex = 0;
            beaconIndex <= LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX;
            beaconIndex++
        ) {
            LibBeaconInvariants.assertBeaconInvariants(
                beacons[beaconIndex], timelock(), impls[beaconIndex], codehashes[beaconIndex]
            );
        }
    }

    /// @inheritdoc SafeBundleScript
    function authorBundle() internal view override returns (SafeTx[] memory txs) {
        if (!createsHere()) return LibStoxMigrations.recordOnlyBundle(createZerogAioDeclaration());
        assertAtTheSlot();
        ZerogNewToken memory aio = zerogAioToken();
        TokenInstance memory instance = token(SLOT);
        txs = new SafeTx[](PROBE_COUNT + 3);
        txs[0] = callTx(instance.receiptVault, abi.encodeCall(ICloneableV2.initialize, ("")));
        txs[1] = callTx(instance.wrappedTokenVault, abi.encodeCall(ICloneableV2.initialize, ("")));
        txs[2] = callTx(
            LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1,
            abi.encodeCall(
                IStoxUnifiedDeployerV1.newTokenAndWrapperVault,
                (OffchainAssetReceiptVaultConfigV2({
                        initialAdmin: address(safe()),
                        receiptVaultConfig: ReceiptVaultConfigV2({
                            asset: address(0), name: aio.name, symbol: aio.symbol, receipt: address(0)
                        })
                    }))
            )
        );
        txs[3] = callTx(instance.receiptVault, abi.encodeCall(Ownable.transferOwnership, (timelock())));
        txs[4] = LibStoxMigrations.recordTx(createZerogAioDeclaration());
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
        LibStoxMigrations.assertRecorded(createZerogAioDeclaration());
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe());
        if (!createsHere()) return;
        assertBeacons();
        uint256 count = createdCount();
        if (count != SLOT + 1) revert ZerogNewTokensSlotsTaken(count);
        assertNewToken(SLOT, zerogAioToken(), LibBeaconInvariants.prodTokenProxyCodehashesForChainId(block.chainid));
    }

    /// @notice Reverts unless slot `slot` holds `expected`: wired, owned by the timelock, its own authoriser, named,
    /// empty, never minted, uncertified.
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
        if (OffchainAssetReceiptVault(payable(instance.receiptVault)).highwaterId() != 0) {
            revert ZerogNewTokenMismatch(slot, "minted before");
        }
        if (!OffchainAssetReceiptVault(payable(instance.receiptVault)).isCertificationExpired()) {
            revert ZerogNewTokenMismatch(slot, "certified");
        }
    }
}
