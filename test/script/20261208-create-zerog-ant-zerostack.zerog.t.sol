// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC4626} from "@openzeppelin-contracts-5.7.0/interfaces/IERC4626.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {LibRainDeploy} from "rain-deploy-0.1.47/src/lib/LibRainDeploy.sol";
import {SafeTx} from "rain-deploy-0.1.47/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.47/src/lib/LibSafeTxBuilderJson.sol";
import {
    OffchainAssetReceiptVault,
    OffchainAssetReceiptVaultConfigV2
} from "rain-vats-0.2.30/src/abstract/OffchainAssetReceiptVault.sol";
import {ReceiptVaultConfigV2} from "rain-vats-0.2.30/src/abstract/ReceiptVault.sol";
import {IAuthorizeV1} from "rain-vats-0.2.30/src/interface/IAuthorizeV1.sol";
import {IReceiptV3} from "rain-vats-0.2.30/src/interface/IReceiptV3.sol";

import {ZerogNewToken} from "../../script/20261208-create-zerog-ant-zerostack.s.sol";
import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {IAuthorisable} from "../../src/interface/IAuthorisable.sol";
import {IStoxUnifiedDeployerV1} from "../../src/interface/IStoxUnifiedDeployerV1.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {TokenInstance} from "../../src/lib/LibTokenInvariants.sol";
import {CreateZerogAntZerostackHarness} from "./CreateZerogAntZerostackHarness.sol";
import {ZerogRootLineFixture} from "./ZerogRootLineFixture.sol";
import {ZerogUnmintableTokenFixture} from "./ZerogUnmintableTokenFixture.sol";

/// @title CreateZerogAntZerostackZerogTest
/// @notice tANT and tZSTK on 0G after the slot fill, landed as the signers will land them: at the addresses
/// Ethereum's next two creations take, empty, owned by the timelock, and minted by nobody.
contract CreateZerogAntZerostackZerogTest is ZerogRootLineFixture, ZerogUnmintableTokenFixture {
    /// @notice A recent Ethereum block, its deployers at 67 tokens.
    uint256 internal constant ETHEREUM_BLOCK = 26586000;

    address internal constant VAULT_DEPLOYER =
        LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1;
    address internal constant WRAPPER_DEPLOYER = LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1;

    /// @notice tANT, the 0.1.1 deployers' 68th token.
    address internal constant ANT_RECEIPT = 0xe8A142fbDCFa6Ca663b507d4f23Df20d71cb4EFB;
    address internal constant ANT_VAULT = 0x012ec0436407b8ade9A00614e01Abf1FaAB69755;
    address internal constant ANT_WRAPPER = 0x8135482f5590e25eD8CCaFa3aD4165A3c57C84DF;

    /// @notice tZSTK, the 0.1.1 deployers' 69th token.
    address internal constant ZSTK_RECEIPT = 0xd06c1c388769FFeB47BDE408B0C5BBb071797aE1;
    address internal constant ZSTK_VAULT = 0xe319e212860ef85c4082B3B73641bD25721c88B2;
    address internal constant ZSTK_WRAPPER = 0x5A61EF0b15e4B2805aE066848f63ECA646988129;

    function expectedAddresses() internal pure returns (address[3][2] memory) {
        return [[ANT_RECEIPT, ANT_VAULT, ANT_WRAPPER], [ZSTK_RECEIPT, ZSTK_VAULT, ZSTK_WRAPPER]];
    }

    /// @notice On an Ethereum fork, creates `tokens` through the unified deployer as a stranger and returns where each
    /// landed: the addresses Ethereum gives its next two creations.
    function createOnEthereum(ZerogNewToken[] memory tokens) internal returns (address[3][2] memory landed) {
        vm.createSelectFork(LibRainDeploy.ETHEREUM, ETHEREUM_BLOCK);
        assertEq(vm.getNonce(VAULT_DEPLOYER), 3 + 2 * 67, "Ethereum's vault deployer created 67 tokens");
        assertEq(vm.getNonce(WRAPPER_DEPLOYER), 1 + 67, "Ethereum's wrapper deployer created 67 wrappers");
        for (uint256 i = 0; i < 2; i++) {
            landed[i] = [
                vm.computeCreateAddress(VAULT_DEPLOYER, vm.getNonce(VAULT_DEPLOYER)),
                vm.computeCreateAddress(VAULT_DEPLOYER, vm.getNonce(VAULT_DEPLOYER) + 1),
                vm.computeCreateAddress(WRAPPER_DEPLOYER, vm.getNonce(WRAPPER_DEPLOYER))
            ];
            vm.prank(address(0xBEEF));
            IStoxUnifiedDeployerV1(LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1)
                .newTokenAndWrapperVault(
                    OffchainAssetReceiptVaultConfigV2({
                    initialAdmin: address(0xBEEF),
                    receiptVaultConfig: ReceiptVaultConfigV2({
                    asset: address(0), name: tokens[i].name, symbol: tokens[i].symbol, receipt: address(0)
                })
                })
                );
            assertEq(IReceiptV3(landed[i][0]).manager(), landed[i][1], "Ethereum receipt manager");
            assertEq(IERC20Metadata(landed[i][1]).symbol(), tokens[i].symbol, "Ethereum vault symbol");
            assertEq(IERC4626(landed[i][2]).asset(), landed[i][1], "Ethereum wrapper asset");
        }
    }

    function testCreatesTantAndTzstkAtEthereumsNextAddressesUnmintable() external {
        forkZerogAtTheTokenRecord();
        ZerogNewToken[] memory tokens = new CreateZerogAntZerostackHarness("tokens").callNewTokens();
        assertEq(tokens.length, 2, "two tokens");
        assertEq(tokens[0].name, "Anthropic, PBC ST0x", "first name");
        assertEq(tokens[0].symbol, "tANT", "first symbol");
        assertEq(tokens[1].name, "ZeroStack Corp. ST0x", "second name");
        assertEq(tokens[1].symbol, "tZSTK", "second symbol");

        address[3][2] memory ethereum = createOnEthereum(tokens);
        address[3][2] memory expected = expectedAddresses();
        for (uint256 i = 0; i < 2; i++) {
            assertEq(ethereum[i][0], expected[i][0], "Ethereum's receipt");
            assertEq(ethereum[i][1], expected[i][1], "Ethereum's vault");
            assertEq(ethereum[i][2], expected[i][2], "Ethereum's wrapper");
        }

        forkZerogAtTheTokenRecord();
        CreateZerogAntZerostackHarness script = new CreateZerogAntZerostackHarness("zerog");
        for (uint256 i = 0; i < 2; i++) {
            TokenInstance memory derived = script.callToken(67 + i);
            assertEq(derived.receipt, expected[i][0], "derived receipt");
            assertEq(derived.receiptVault, expected[i][1], "derived vault");
            assertEq(derived.wrappedTokenVault, expected[i][2], "derived wrapper");
        }
        landZerogLineThrough(LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS);
        assertEq(vm.getNonce(VAULT_DEPLOYER), 3 + 2 * 67, "0G's vault deployer after the fill");
        assertEq(vm.getNonce(WRAPPER_DEPLOYER), 1 + 67, "0G's wrapper deployer after the fill");
        for (uint256 i = 0; i < 2; i++) {
            for (uint256 leg = 0; leg < 3; leg++) {
                assertEq(expected[i][leg].code.length, 0, "no code at the slot before");
            }
        }

        uint256 preRun = vm.snapshotState();
        script.run();
        vm.revertToState(preRun);
        string memory artifactPath = script.callArtifactPath();
        script.verify(artifactPath);
        (, address artifactSafe, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(artifactPath));
        assertEq(artifactSafe, address(zerogSafe()), "artifact Safe");
        assertEq(txs.length, 7, "probes, two creations and hand-offs, record");

        uint256 safeNonce = zerogSafe().nonce();
        assertLt(landBundleAsSigners(txs), TX_GAS_CAP, "bundle under the per-transaction gas cap");
        assertEq(zerogSafe().nonce(), safeNonce + 1, "one Safe transaction");
        script.callAssertPostState();
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK, "recorded");
        assertEq(vm.getNonce(VAULT_DEPLOYER), 3 + 2 * 69, "0G's vault deployer at Ethereum's count after both");
        assertEq(vm.getNonce(WRAPPER_DEPLOYER), 1 + 69, "0G's wrapper deployer at Ethereum's count after both");

        for (uint256 i = 0; i < 2; i++) {
            (address receipt, address vault, address wrapper) = (expected[i][0], expected[i][1], expected[i][2]);
            assertEq(IERC20Metadata(vault).name(), tokens[i].name, "vault name");
            assertEq(IERC20Metadata(vault).symbol(), tokens[i].symbol, "vault symbol");
            assertEq(IERC20Metadata(vault).decimals(), 18, "vault decimals");
            assertEq(IERC20Metadata(wrapper).name(), string.concat("Wrapped ", tokens[i].name), "wrapper name");
            assertEq(IERC20Metadata(wrapper).symbol(), string.concat("w", tokens[i].symbol), "wrapper symbol");
            assertEq(IReceiptV3(receipt).symbol(), string.concat(tokens[i].symbol, " RCPT"), "receipt symbol");
            assertEq(IReceiptV3(receipt).manager(), vault, "receipt manager");
            assertEq(IERC4626(wrapper).asset(), vault, "wrapper asset");
            assertEq(IERC20Metadata(vault).totalSupply(), 0, "vault supply");
            assertEq(IERC20Metadata(wrapper).totalSupply(), 0, "wrapper supply");
            // No authoriser but the vault itself, which refuses everyone; only the timelock can change that.
            assertEq(Ownable(vault).owner(), zerogTimelock(), "owner");
            assertEq(address(IAuthorisable(vault).authorizer()), vault, "vault is its own authoriser");
            assertMintRefused(vault, wrapper, address(zerogSafe()));
            assertMintRefused(vault, wrapper, zerogTimelock());
            assertMintRefused(vault, wrapper, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C);
            assertMintRefused(vault, wrapper, LibAuthoriserInvariants.GRANTEE_ORCHESTRATOR);
            assertMintRefused(vault, wrapper, LibAuthoriserInvariants.GRANTEE_EU_MINTER);
            assertMintRefused(vault, wrapper, address(0xBEEF));
            vm.prank(address(zerogSafe()));
            vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(zerogSafe())));
            OffchainAssetReceiptVault(payable(vault))
                .setAuthorizer(IAuthorizeV1(LibAuthoriserInvariants.authoriserForChainId(block.chainid)));
            assertEq(IERC20Metadata(vault).totalSupply(), 0, "vault supply after the attempts");
        }
    }
}
