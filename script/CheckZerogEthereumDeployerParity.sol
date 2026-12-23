// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Script} from "forge-std-1.17.0/src/Script.sol";
import {console2} from "forge-std-1.17.0/src/console2.sol";
import {OffchainAssetReceiptVault} from "rain-vats-0.2.42/src/abstract/OffchainAssetReceiptVault.sol";

import {
    VAULT_DEPLOYER_0_1_1_FIRST_NONCE,
    WRAPPER_DEPLOYER_0_1_1_FIRST_NONCE,
    ZEROG_NEW_TOKEN_COUNT,
    ZEROG_NEW_TOKENS_FIRST_SLOT,
    ZerogNewToken,
    zerogNewTokens
} from "./20261208-create-zerog-ant-zerostack.s.sol";
import {ZEROG_AIO_SLOT, zerogAioToken} from "./20261223-create-zerog-aio.s.sol";
import {LibProdDeployV4} from "../src/generated/LibProdDeployV4.sol";
import {IAuthorisable} from "../src/interface/IAuthorisable.sol";
import {LibAuthoriserInvariants} from "../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations} from "../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../src/lib/LibTimelockInvariants.sol";

/// @notice The fork behind a network alias is another chain.
/// @param network The `foundry.toml` rpc alias.
/// @param chainId The forked chain's id.
error ParityWrongChain(string network, uint256 chainId);

/// @notice A 0.1.1 deployer is not at the nonce the rollout step expects.
/// @param network The `foundry.toml` rpc alias of the chain.
/// @param deployer The deployer.
/// @param expected The nonce at the expected token count.
/// @param actual The live nonce.
error ParityDeployerNonce(string network, address deployer, uint256 expected, uint256 actual);

/// @notice A new token's slot holds a vault with another name or symbol, one neither the chain's governance timelock
/// nor its token-owner Safe owns, one on another authoriser than itself or the chain's, one ever minted, or, on 0G,
/// one the creation bundle did not record.
/// @param network The `foundry.toml` rpc alias of the chain.
/// @param slot The deployers' creation index.
/// @param vault The vault at the slot.
error ParityTokenMismatch(string network, uint256 slot, address vault);

/// @title CheckZerogEthereumDeployerParity
/// @notice Read-only: forks 0G and Ethereum at head and reverts unless both chains' 0.1.1 vault and wrapper deployers
/// stand at the token counts a step of the tANT and tZSTK rollout expects, and the slots already created hold the
/// team's tANT and tZSTK as `isTeamToken` defines them, so the two tokens get the same addresses on both. Run
/// `forge script script/CheckZerogEthereumDeployerParity.sol --sig '<step>()'` with `ZEROG_RPC_URL` and
/// `ETHEREUM_RPC_URL` set; it broadcasts nothing.
contract CheckZerogEthereumDeployerParity is Script {
    /// @notice Before 0G creates tANT and tZSTK: both chains at the slot fill's count.
    function checkBeforeCreation() external {
        assertCounts(ZEROG_NEW_TOKENS_FIRST_SLOT, ZEROG_NEW_TOKENS_FIRST_SLOT);
    }

    /// @notice After 0G created them, before Ethereum does: Ethereum's next two creations still get their addresses.
    function checkZerogCreated() external {
        assertCounts(ZEROG_NEW_TOKENS_FIRST_SLOT + ZEROG_NEW_TOKEN_COUNT, ZEROG_NEW_TOKENS_FIRST_SLOT);
    }

    /// @notice After both chains created them.
    function checkBothCreated() external {
        assertCounts(
            ZEROG_NEW_TOKENS_FIRST_SLOT + ZEROG_NEW_TOKEN_COUNT, ZEROG_NEW_TOKENS_FIRST_SLOT + ZEROG_NEW_TOKEN_COUNT
        );
    }

    /// @notice Reverts unless 0G's deployers stand at `zerogCount` tokens and Ethereum's at `ethereumCount`.
    /// @param zerogCount The expected token count on 0G.
    /// @param ethereumCount The expected token count on Ethereum.
    function assertCounts(uint256 zerogCount, uint256 ethereumCount) internal {
        assertChainAt(LibStoxDeployNetworks.ZEROG, LibSafeInvariants.ZEROG_CHAIN_ID, zerogCount);
        assertChainAt(LibStoxDeployNetworks.ETHEREUM, LibSafeInvariants.ETHEREUM_CHAIN_ID, ethereumCount);
    }

    /// @notice Selects the head fork of `network`.
    /// @param network The `foundry.toml` rpc alias.
    function selectNetwork(string memory network) internal virtual {
        vm.createSelectFork(network);
    }

    /// @notice Reverts unless `network` forks chain `chainId`, its deployers stand at `count` tokens, and each new
    /// token's slot below `count` holds that token. On 0G, once tAIO's creation is recorded, the deployers stand one
    /// token past `count`, and that slot holds a vault with tAIO's name and symbol: tAIO, created on 0G alone right
    /// after tZSTK.
    /// @param network The `foundry.toml` rpc alias.
    /// @param chainId The chain id `network` must fork.
    /// @param count The expected token count.
    function assertChainAt(string memory network, uint256 chainId, uint256 count) internal {
        selectNetwork(network);
        if (block.chainid != chainId) revert ParityWrongChain(network, block.chainid);
        uint256 created = count;
        if (
            block.chainid == LibSafeInvariants.ZEROG_CHAIN_ID && count == ZEROG_AIO_SLOT
                && LibStoxMigrations.applied(LibStoxMigrations.CREATE_ZEROG_AIO) != 0
        ) {
            created = count + 1;
        }
        assertNonce(
            network,
            LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1,
            VAULT_DEPLOYER_0_1_1_FIRST_NONCE + 2 * created
        );
        assertNonce(
            network,
            LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1,
            WRAPPER_DEPLOYER_0_1_1_FIRST_NONCE + created
        );
        if (created != count) {
            address aioVault = vm.computeCreateAddress(
                LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1,
                VAULT_DEPLOYER_0_1_1_FIRST_NONCE + 2 * ZEROG_AIO_SLOT + 1
            );
            ZerogNewToken memory aio = zerogAioToken();
            if (
                keccak256(bytes(IERC20Metadata(aioVault).symbol())) != keccak256(bytes(aio.symbol))
                    || keccak256(bytes(IERC20Metadata(aioVault).name())) != keccak256(bytes(aio.name))
            ) {
                revert ParityTokenMismatch(network, ZEROG_AIO_SLOT, aioVault);
            }
        }
        ZerogNewToken[] memory tokens = zerogNewTokens();
        for (uint256 slot = ZEROG_NEW_TOKENS_FIRST_SLOT; slot < count; slot++) {
            address vault = vm.computeCreateAddress(
                LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1,
                VAULT_DEPLOYER_0_1_1_FIRST_NONCE + 2 * slot + 1
            );
            if (!isTeamToken(vault, tokens[slot - ZEROG_NEW_TOKENS_FIRST_SLOT])) {
                revert ParityTokenMismatch(network, slot, vault);
            }
        }
        console2.log(network, "0.1.1 deployers at token count", created);
    }

    /// @notice Whether `vault` has `expected`'s name and symbol, the active chain's timelock or token-owner Safe owns
    /// it, its authoriser is the chain's or the vault itself, and it has no supply and no receipt id. On 0G the
    /// creation bundle's record must also be there, as the bundle records with the creation. The check runs before the
    /// first mint: it refuses a token once it has supply.
    /// @param vault The vault at the slot.
    /// @param expected The token the slot must hold.
    /// @return Whether the vault is the team's `expected`.
    function isTeamToken(address vault, ZerogNewToken memory expected) internal view returns (bool) {
        if (
            keccak256(bytes(IERC20Metadata(vault).symbol())) != keccak256(bytes(expected.symbol))
                || keccak256(bytes(IERC20Metadata(vault).name())) != keccak256(bytes(expected.name))
        ) {
            return false;
        }
        address owner = Ownable(vault).owner();
        if (
            owner != LibTimelockInvariants.timelockForChainId(block.chainid)
                && owner != LibSafeInvariants.safeForChainId(block.chainid)
        ) {
            return false;
        }
        address authoriser = IAuthorisable(vault).authorizer();
        if (authoriser != vault && authoriser != LibAuthoriserInvariants.authoriserForChainId(block.chainid)) {
            return false;
        }
        if (IERC20Metadata(vault).totalSupply() != 0 || OffchainAssetReceiptVault(payable(vault)).highwaterId() != 0) {
            return false;
        }
        return block.chainid != LibSafeInvariants.ZEROG_CHAIN_ID
            || LibStoxMigrations.applied(LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK) != 0;
    }

    /// @notice Reverts unless `deployer` on `network` is at nonce `expected`.
    /// @param network The `foundry.toml` rpc alias.
    /// @param deployer The deployer.
    /// @param expected The expected nonce.
    function assertNonce(string memory network, address deployer, uint256 expected) internal view {
        uint256 actual = vm.getNonce(deployer);
        if (actual != expected) revert ParityDeployerNonce(network, deployer, expected, actual);
    }
}
