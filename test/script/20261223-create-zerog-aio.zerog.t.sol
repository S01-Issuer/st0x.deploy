// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC4626} from "@openzeppelin-contracts-5.7.0/interfaces/IERC4626.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.62/src/lib/LibSafeTxBuilderJson.sol";
import {OffchainAssetReceiptVault} from "rain-vats-0.2.42/src/abstract/OffchainAssetReceiptVault.sol";
import {IAuthorizeV1} from "rain-vats-0.2.42/src/interface/IAuthorizeV1.sol";
import {IReceiptV3} from "rain-vats-0.2.42/src/interface/IReceiptV3.sol";

import {ZerogNewToken} from "../../script/20261208-create-zerog-ant-zerostack.s.sol";
import {zerogAioToken} from "../../script/20261223-create-zerog-aio.s.sol";
import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {IAuthorisable} from "../../src/interface/IAuthorisable.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {TokenInstance} from "../../src/lib/LibTokenInvariants.sol";
import {LibTestSafeOwnerAddition} from "../lib/LibTestSafeOwnerAddition.sol";
import {CreateZerogAioHarness} from "./CreateZerogAioHarness.sol";
import {ZerogRootLineFixture} from "./ZerogRootLineFixture.sol";
import {ZerogUnmintableTokenFixture} from "./ZerogUnmintableTokenFixture.sol";

/// @title CreateZerogAioZerogTest
/// @notice tAIO on 0G after tANT and tZSTK, landed as the signers will land it, on the walked line and on live 0G:
/// at the deployers' 70th addresses, empty, owned by the timelock, and minted by nobody.
contract CreateZerogAioZerogTest is ZerogRootLineFixture, ZerogUnmintableTokenFixture {
    /// @notice A 0G block after the tANT and tZSTK creation, the line at its record and the deployers at 69 tokens.
    uint256 internal constant ZEROG_LIVE_BLOCK = 53_730_000;

    address internal constant VAULT_DEPLOYER =
        LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1;
    address internal constant WRAPPER_DEPLOYER = LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1;

    /// @notice tAIO, the 0.1.1 deployers' 70th token.
    address internal constant AIO_RECEIPT = 0xBF907e8bE14FfFeDef6FD2f02E780E03176Fc514;
    address internal constant AIO_VAULT = 0x2C594750DBE8e5B2D8d155b4FcB39FEd307A91b9;
    address internal constant AIO_WRAPPER = 0xcF06ba5e81B5148f371823d86e88a9508FA3c7E9;

    function testCreatesTaioOnTheWalkedLineUnmintable() external {
        forkZerogAtTheTokenRecord();
        landZerogLineThrough(LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK);
        landAndCheck("zerog-walked");
    }

    function testCreatesTaioOnLiveZerogUnmintable() external {
        vm.createSelectFork(LibStoxDeployNetworks.ZEROG, ZEROG_LIVE_BLOCK);
        LibTestSafeOwnerAddition.addPinnedOwner(vm);
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK, "live line at tANT and tZSTK");
        landAndCheck("zerog-live");
    }

    /// @notice Runs, verifies and lands the bundle as the signers will, then checks tAIO and that nobody can mint it.
    function landAndCheck(string memory tag) internal {
        assertEq(vm.getNonce(VAULT_DEPLOYER), 3 + 2 * 69, "0G's vault deployer after tANT and tZSTK");
        assertEq(vm.getNonce(WRAPPER_DEPLOYER), 1 + 69, "0G's wrapper deployer after tANT and tZSTK");
        CreateZerogAioHarness script = new CreateZerogAioHarness(tag);
        TokenInstance memory derived = script.callToken(69);
        assertEq(derived.receipt, AIO_RECEIPT, "derived receipt");
        assertEq(derived.receiptVault, AIO_VAULT, "derived vault");
        assertEq(derived.wrappedTokenVault, AIO_WRAPPER, "derived wrapper");
        assertEq(AIO_RECEIPT.code.length, 0, "no receipt before");
        assertEq(AIO_VAULT.code.length, 0, "no vault before");
        assertEq(AIO_WRAPPER.code.length, 0, "no wrapper before");

        uint256 preRun = vm.snapshotState();
        script.run();
        vm.revertToState(preRun);
        string memory artifactPath = script.callArtifactPath();
        script.verify(artifactPath);
        (, address artifactSafe, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(artifactPath));
        assertEq(artifactSafe, address(zerogSafe()), "artifact Safe");
        assertEq(txs.length, 5, "probes, creation, hand-off, record");

        uint256 safeNonce = zerogSafe().nonce();
        assertLt(landBundleAsSigners(txs), TX_GAS_CAP, "bundle under the per-transaction gas cap");
        assertEq(zerogSafe().nonce(), safeNonce + 1, "one Safe transaction");
        script.callAssertPostState();
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.CREATE_ZEROG_AIO, "recorded");
        assertEq(vm.getNonce(VAULT_DEPLOYER), 3 + 2 * 70, "0G's vault deployer after tAIO");
        assertEq(vm.getNonce(WRAPPER_DEPLOYER), 1 + 70, "0G's wrapper deployer after tAIO");

        ZerogNewToken memory aio = zerogAioToken();
        assertEq(IERC20Metadata(AIO_VAULT).name(), aio.name, "vault name");
        assertEq(IERC20Metadata(AIO_VAULT).symbol(), aio.symbol, "vault symbol");
        assertEq(IERC20Metadata(AIO_VAULT).decimals(), 18, "vault decimals");
        assertEq(IERC20Metadata(AIO_WRAPPER).name(), string.concat("Wrapped ", aio.name), "wrapper name");
        assertEq(IERC20Metadata(AIO_WRAPPER).symbol(), "wtAIO", "wrapper symbol");
        assertEq(IReceiptV3(AIO_RECEIPT).symbol(), "tAIO RCPT", "receipt symbol");
        assertEq(IReceiptV3(AIO_RECEIPT).manager(), AIO_VAULT, "receipt manager");
        assertEq(IERC4626(AIO_WRAPPER).asset(), AIO_VAULT, "wrapper asset");
        assertEq(IERC20Metadata(AIO_VAULT).totalSupply(), 0, "vault supply");
        assertEq(IERC20Metadata(AIO_WRAPPER).totalSupply(), 0, "wrapper supply");
        assertEq(OffchainAssetReceiptVault(payable(AIO_VAULT)).highwaterId(), 0, "never minted");
        // The vault is its own authoriser, which refuses everyone; only the timelock can set another.
        assertEq(Ownable(AIO_VAULT).owner(), zerogTimelock(), "owner");
        assertEq(address(IAuthorisable(AIO_VAULT).authorizer()), AIO_VAULT, "vault is its own authoriser");
        assertMintRefused(AIO_VAULT, AIO_WRAPPER, address(zerogSafe()));
        assertMintRefused(AIO_VAULT, AIO_WRAPPER, zerogTimelock());
        assertMintRefused(AIO_VAULT, AIO_WRAPPER, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C);
        assertMintRefused(AIO_VAULT, AIO_WRAPPER, LibAuthoriserInvariants.GRANTEE_ORCHESTRATOR);
        assertMintRefused(AIO_VAULT, AIO_WRAPPER, LibAuthoriserInvariants.GRANTEE_EU_MINTER);
        assertMintRefused(AIO_VAULT, AIO_WRAPPER, address(0xBEEF));
        vm.prank(address(zerogSafe()));
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(zerogSafe())));
        OffchainAssetReceiptVault(payable(AIO_VAULT))
            .setAuthorizer(IAuthorizeV1(LibAuthoriserInvariants.authoriserForChainId(block.chainid)));
        assertEq(IERC20Metadata(AIO_VAULT).totalSupply(), 0, "vault supply after the attempts");
    }
}
