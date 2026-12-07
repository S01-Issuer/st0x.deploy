// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC4626} from "@openzeppelin-contracts-5.7.0/interfaces/IERC4626.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {LibRainDeploy} from "rain-deploy-0.1.47/src/lib/LibRainDeploy.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.47/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.47/src/lib/LibSafeTxBuilderJson.sol";
import {ICloneableV2} from "rain-factory-0.2.26/src/interface/ICloneableV2.sol";
import {
    OffchainAssetReceiptVault,
    OffchainAssetReceiptVaultConfigV2
} from "rain-vats-0.2.30/src/abstract/OffchainAssetReceiptVault.sol";
import {ReceiptVaultConfigV2} from "rain-vats-0.2.30/src/abstract/ReceiptVault.sol";
import {IAuthorizeV1, Unauthorized} from "rain-vats-0.2.30/src/interface/IAuthorizeV1.sol";
import {IReceiptV3} from "rain-vats-0.2.30/src/interface/IReceiptV3.sol";

import {
    executeRevokeServiceSignerDeclaration
} from "../../script/20261109-execute-revoke-service-signer-deposit-withdraw.s.sol";
import {
    scheduleRevokeServiceSignerDeclaration
} from "../../script/20261109-schedule-revoke-service-signer-deposit-withdraw.s.sol";
import {bindBeaconInitialOwnerDeclaration} from "../../script/20261022-bind-beacon-initial-owner.s.sol";
import {orchestratorAdminToTimelockDeclaration} from "../../script/20261006-orchestrator-admin-to-timelock.s.sol";
import {
    handSafeOwnedBaseVaultsToTimelockDeclaration
} from "../../script/20261103-hand-safe-owned-base-vaults-to-timelock.s.sol";
import {qsepSetFleetAuthoriserDeclaration} from "../../script/20261111-qsep-set-fleet-authoriser.s.sol";
import {bindOrchestratorConfigDeclaration} from "../../script/20261113-bind-orchestrator-config.s.sol";
import {executeZerogOrchestratorRolesDeclaration} from "../../script/20261123-execute-zerog-orchestrator-roles.s.sol";
import {bindAuthoriserInitialAdminDeclaration} from "../../script/20261130-bind-authoriser-initial-admin.s.sol";
import {ZerogSlotCopy} from "../../script/20261207-fill-zerog-token-slots.s.sol";
import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {IAuthorisable} from "../../src/interface/IAuthorisable.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";
import {IStoxUnifiedDeployerV1} from "../../src/interface/IStoxUnifiedDeployerV1.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {TokenInstance} from "../../src/lib/LibTokenInvariants.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {FillZerogTokenSlotsHarness} from "./FillZerogTokenSlotsHarness.sol";
import {ZerogOrchestratorRolesFixture} from "./ZerogOrchestratorRolesFixture.sol";

/// @notice The deposit and mint of the live 0.1.30 receipt vault, whose authoriser is asked after each.
interface IReceiptVaultMint {
    function deposit(uint256 assets, address receiver, uint256 depositMinShareRatio, bytes memory receiptInformation)
        external
        returns (uint256);

    function mint(uint256 shares, address receiver, uint256 mintMinShareRatio, bytes memory receiptInformation)
        external
        returns (uint256);
}

/// @notice One of Ethereum's tokens the fill copies, as read on chain.
struct EthereumSlotToken {
    address receipt;
    address vault;
    address wrapper;
    string name;
    string symbol;
    string wrapperName;
    string wrapperSymbol;
    string receiptSymbol;
}

/// @title FillZerogTokenSlotsZerogTest
/// @notice The fill on live 0G, after the 0G orchestrator roles schedule, with the line's later records written by the
/// Safe through the authoriser initial admin binding, landed as the signers will land it: Ethereum's 66th and 67th
/// tokens, both `tSALT`, at Ethereum's addresses, empty, owned by the timelock, minted by nobody, and 0G's deployers at
/// Ethereum's creation count.
contract FillZerogTokenSlotsZerogTest is ZerogOrchestratorRolesFixture {
    /// @notice A 0G block after the 0G orchestrator roles schedule, with no later record and the 65 production tokens.
    uint256 internal constant ZEROG_BLOCK = 52596000;

    /// @notice An Ethereum block after the two `tSALT` creations.
    uint256 internal constant ETHEREUM_BLOCK = 26580000;

    /// @notice Ethereum's 66th token: SALT Markets Alpha USD Series 1 Notes, created in
    /// 0x606866dc3a9d244795994f44a92f793ed52b7c9b22fd519d3315bd2d614255e8.
    address internal constant SALT_ALPHA_RECEIPT = 0x25A8D39070510B41889000b2Cc35c4f7DBD72134;
    address internal constant SALT_ALPHA_VAULT = 0xaAb11f0141C2AA6B9A3845EFdB1a6D16DC40924a;
    address internal constant SALT_ALPHA_WRAPPER = 0xF4a7b2f0D02C488099e80874Bb035A5490fBB063;

    /// @notice Ethereum's 67th token: Tokenized SALT Credit Notes, created in
    /// 0x96ccacb2f606725f78c948bd0fe8e4ae85ca7cfbeb0f167741cc7482581778eb.
    address internal constant SALT_CREDIT_RECEIPT = 0x53405346fc8a6235408083FE612bbc41703a32e2;
    address internal constant SALT_CREDIT_VAULT = 0x516d6c697C40E24De9D17811e642a07a6D70Cf07;
    address internal constant SALT_CREDIT_WRAPPER = 0xFF4d9a957868fAa99c8E46B16614527806BF9Df5;

    /// @notice The per-transaction gas cap the token bundles stay under (EIP-7825).
    uint256 internal constant TX_GAS_CAP = 16_777_216;

    address internal constant VAULT_DEPLOYER =
        LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1;
    address internal constant WRAPPER_DEPLOYER = LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1;

    function ethereumAddresses() internal pure returns (address[3][2] memory) {
        return [
            [SALT_ALPHA_RECEIPT, SALT_ALPHA_VAULT, SALT_ALPHA_WRAPPER],
            [SALT_CREDIT_RECEIPT, SALT_CREDIT_VAULT, SALT_CREDIT_WRAPPER]
        ];
    }

    /// @notice Ethereum's two `tSALT` tokens and its deployers' nonces, read on an Ethereum fork.
    function readEthereum()
        internal
        returns (EthereumSlotToken[2] memory tokens, uint256 vaultNonce, uint256 wrapperNonce, uint256 unifiedNonce)
    {
        vm.createSelectFork(LibRainDeploy.ETHEREUM, ETHEREUM_BLOCK);
        address[3][2] memory addresses = ethereumAddresses();
        for (uint256 i = 0; i < 2; i++) {
            (address receipt, address vault, address wrapper) = (addresses[i][0], addresses[i][1], addresses[i][2]);
            assertEq(IReceiptV3(receipt).manager(), vault, "Ethereum receipt manager");
            tokens[i] = EthereumSlotToken({
                receipt: receipt,
                vault: vault,
                wrapper: wrapper,
                name: IERC20Metadata(vault).name(),
                symbol: IERC20Metadata(vault).symbol(),
                wrapperName: IERC20Metadata(wrapper).name(),
                wrapperSymbol: IERC20Metadata(wrapper).symbol(),
                receiptSymbol: IReceiptV3(receipt).symbol()
            });
        }
        vaultNonce = vm.getNonce(VAULT_DEPLOYER);
        wrapperNonce = vm.getNonce(WRAPPER_DEPLOYER);
        unifiedNonce = vm.getNonce(LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1);
    }

    function writeRecord(ScriptDeclaration memory declared) internal {
        LibTestRootLine.write(vm, address(zerogSafe()), declared.id, declared.onto);
    }

    /// @notice Live 0G at `ZEROG_BLOCK`, its line advanced from the orchestrator roles schedule to the authoriser
    /// initial admin binding as the Safe writes each record.
    function forkZerogAtTheFillOnto() internal {
        vm.createSelectFork(LibStoxDeployNetworks.ZEROG, ZEROG_BLOCK);
        assertEq(LibStoxMigrations.head(), LibStoxMigrations.SCHEDULE_ZEROG_ORCHESTRATOR_ROLES, "live 0G line head");
        writeRecord(scheduleRevokeServiceSignerDeclaration());
        writeRecord(executeRevokeServiceSignerDeclaration());
        writeRecord(executeZerogOrchestratorRolesDeclaration());
        writeRecord(bindBeaconInitialOwnerDeclaration());
        writeRecord(orchestratorAdminToTimelockDeclaration());
        writeRecord(handSafeOwnedBaseVaultsToTimelockDeclaration());
        writeRecord(qsepSetFleetAuthoriserDeclaration());
        writeRecord(bindOrchestratorConfigDeclaration());
        writeRecord(bindAuthoriserInitialAdminDeclaration());
    }

    function assertCall(SafeTx memory entry, address to, bytes memory data, string memory label) internal pure {
        assertEq(entry.to, to, label);
        assertEq(entry.value, 0, label);
        assertEq(entry.data, data, label);
        assertEq(uint8(entry.operation), uint8(0), label);
    }

    /// @notice The bundle is the two probes, each copy's creation and hand-off to the timelock, then the record:
    /// nothing else.
    function assertBundleShape(FillZerogTokenSlotsHarness script, SafeTx[] memory txs) internal view {
        ZerogSlotCopy[] memory slotCopies = script.callCopies();
        assertEq(slotCopies.length, 2, "two copies");
        assertEq(txs.length, 7, "bundle length");
        bytes memory probe = abi.encodeCall(ICloneableV2.initialize, (""));
        assertCall(txs[0], SALT_ALPHA_VAULT, probe, "vault probe");
        assertCall(txs[1], SALT_ALPHA_WRAPPER, probe, "wrapper probe");
        address[2] memory vaults = [SALT_ALPHA_VAULT, SALT_CREDIT_VAULT];
        for (uint256 i = 0; i < 2; i++) {
            assertCall(
                txs[2 + 2 * i],
                LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1,
                abi.encodeCall(
                    IStoxUnifiedDeployerV1.newTokenAndWrapperVault,
                    (OffchainAssetReceiptVaultConfigV2({
                            initialAdmin: address(zerogSafe()),
                            receiptVaultConfig: ReceiptVaultConfigV2({
                                asset: address(0),
                                name: slotCopies[i].name,
                                symbol: slotCopies[i].symbol,
                                receipt: address(0)
                            })
                        }))
                ),
                "creation"
            );
            assertCall(
                txs[3 + 2 * i], vaults[i], abi.encodeCall(Ownable.transferOwnership, (zerogTimelock())), "hand-off"
            );
        }
        (address registry, bytes memory record) = LibStoxMigrations.recordCall(
            ScriptDeclaration({
                id: LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS,
                onto: LibStoxMigrations.BIND_AUTHORISER_INITIAL_ADMIN,
                history: false
            })
        );
        assertCall(txs[6], registry, record, "record");
    }

    /// @notice Lands `txs` as the signers will: three owners `approveHash` the MultiSend, one executes it.
    /// @return gasUsed An upper bound on the executing transaction's gas: the three approvals and the execution, plus
    /// the base cost and 16 gas per byte of the bundle's data and 1 KiB for the rest of the `execTransaction` calldata.
    function landBundleAsSigners(SafeTx[] memory txs) internal returns (uint256 gasUsed) {
        SafeTx memory bundle = LibSafeTx.bundleTx(txs);
        bytes32 safeTxHash = LibSafeTx.safeTxHash(zerogSafe(), bundle, zerogSafe().nonce());
        uint256 before = gasleft();
        landAsSigners(bundle, safeTxHash);
        gasUsed = before - gasleft() + 21_000 + 16 * (bundle.data.length + 1024);
    }

    /// @notice A deposit and a mint on `vault` by `caller`, each refused by the vault's own authoriser, and a deposit
    /// on `wrapper`, refused by the same authoriser when it pulls the vault's shares.
    function assertMintRefused(address vault, address wrapper, address caller) internal {
        vm.prank(caller);
        vm.expectPartialRevert(Unauthorized.selector);
        IReceiptVaultMint(vault).deposit(1e18, caller, 0, "");
        vm.prank(caller);
        vm.expectPartialRevert(Unauthorized.selector);
        IReceiptVaultMint(vault).mint(1e18, caller, 0, "");
        vm.prank(caller);
        vm.expectPartialRevert(Unauthorized.selector);
        IERC4626(wrapper).deposit(0, caller);
    }

    function testFillLandsEthereumsTsaltTokensAtTheirAddressesOnZerog() external {
        (EthereumSlotToken[2] memory ethereum, uint256 vaultNonce, uint256 wrapperNonce, uint256 unifiedNonce) =
            readEthereum();
        assertEq(vaultNonce, 3 + 2 * 67, "Ethereum's vault deployer created 67 tokens");
        assertEq(wrapperNonce, 1 + 67, "Ethereum's wrapper deployer created 67 wrappers");

        forkZerogAtTheFillOnto();
        assertEq(vm.getNonce(VAULT_DEPLOYER), 3 + 2 * 65, "0G's vault deployer before");
        assertEq(vm.getNonce(WRAPPER_DEPLOYER), 1 + 65, "0G's wrapper deployer before");
        uint256 zerogUnifiedNonce = vm.getNonce(LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1);
        address[3][2] memory addresses = ethereumAddresses();
        for (uint256 i = 0; i < 2; i++) {
            for (uint256 leg = 0; leg < 3; leg++) {
                assertEq(addresses[i][leg].code.length, 0, "no code at the slot before");
            }
        }

        FillZerogTokenSlotsHarness script = new FillZerogTokenSlotsHarness("zerog");
        for (uint256 i = 0; i < 2; i++) {
            TokenInstance memory derived = script.callToken(65 + i);
            assertEq(derived.receipt, ethereum[i].receipt, "derived receipt is Ethereum's");
            assertEq(derived.receiptVault, ethereum[i].vault, "derived vault is Ethereum's");
            assertEq(derived.wrappedTokenVault, ethereum[i].wrapper, "derived wrapper is Ethereum's");
            assertEq(script.callCopies()[i].name, ethereum[i].name, "copy name is Ethereum's");
            assertEq(script.callCopies()[i].symbol, ethereum[i].symbol, "copy symbol is Ethereum's");
        }

        uint256 preRun = vm.snapshotState();
        script.run();
        vm.revertToState(preRun);
        string memory artifactPath = script.callArtifactPath();
        script.verify(artifactPath);
        (, address artifactSafe, SafeTx[] memory txs) = LibSafeTxBuilderJson.fromJson(vm, vm.readFile(artifactPath));
        assertEq(artifactSafe, address(zerogSafe()), "artifact Safe");
        assertBundleShape(script, txs);

        uint256 safeNonce = zerogSafe().nonce();
        uint256 gasUsed = landBundleAsSigners(txs);
        assertLt(gasUsed, TX_GAS_CAP, "bundle under the per-transaction gas cap");
        assertEq(zerogSafe().nonce(), safeNonce + 1, "one Safe transaction");
        script.callAssertPostState();

        // 0G's deployers at Ethereum's creation count.
        assertEq(vm.getNonce(VAULT_DEPLOYER), vaultNonce, "0G's vault deployer at Ethereum's count");
        assertEq(vm.getNonce(WRAPPER_DEPLOYER), wrapperNonce, "0G's wrapper deployer at Ethereum's count");
        assertEq(
            vm.getNonce(LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1),
            zerogUnifiedNonce,
            "0G's unified deployer unchanged"
        );
        assertEq(zerogUnifiedNonce, unifiedNonce, "0G's unified deployer at Ethereum's nonce");

        for (uint256 i = 0; i < 2; i++) {
            EthereumSlotToken memory eth = ethereum[i];
            // Code at Ethereum's six addresses.
            assertGt(eth.receipt.code.length, 0, "receipt created");
            assertGt(eth.vault.code.length, 0, "vault created");
            assertGt(eth.wrapper.code.length, 0, "wrapper created");
            // Ethereum's names and symbols.
            assertEq(IERC20Metadata(eth.vault).name(), eth.name, "vault name");
            assertEq(IERC20Metadata(eth.vault).symbol(), eth.symbol, "vault symbol");
            assertEq(IERC20Metadata(eth.wrapper).name(), eth.wrapperName, "wrapper name");
            assertEq(IERC20Metadata(eth.wrapper).symbol(), eth.wrapperSymbol, "wrapper symbol");
            assertEq(IReceiptV3(eth.receipt).symbol(), eth.receiptSymbol, "receipt symbol");
            assertEq(IReceiptV3(eth.receipt).manager(), eth.vault, "receipt manager");
            // Zero supply.
            assertEq(IERC20Metadata(eth.vault).totalSupply(), 0, "vault supply");
            assertEq(IERC20Metadata(eth.wrapper).totalSupply(), 0, "wrapper supply");
            // No authoriser but the vault itself, which refuses everyone; only the timelock can change that.
            assertEq(Ownable(eth.vault).owner(), zerogTimelock(), "owner");
            assertEq(address(IAuthorisable(eth.vault).authorizer()), eth.vault, "vault is its own authoriser");
            assertMintRefused(eth.vault, eth.wrapper, address(zerogSafe()));
            assertMintRefused(eth.vault, eth.wrapper, zerogTimelock());
            assertMintRefused(eth.vault, eth.wrapper, LibAuthoriserInvariants.GRANTEE_SERVICE_3D0C);
            assertMintRefused(eth.vault, eth.wrapper, LibAuthoriserInvariants.GRANTEE_ORCHESTRATOR);
            assertMintRefused(eth.vault, eth.wrapper, LibAuthoriserInvariants.GRANTEE_EU_MINTER);
            assertMintRefused(eth.vault, eth.wrapper, address(0xBEEF));
            vm.prank(address(zerogSafe()));
            vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(zerogSafe())));
            Ownable(eth.vault).transferOwnership(address(zerogSafe()));
            vm.prank(address(zerogSafe()));
            vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(zerogSafe())));
            OffchainAssetReceiptVault(payable(eth.vault))
                .setAuthorizer(IAuthorizeV1(LibAuthoriserInvariants.authoriserForChainId(block.chainid)));
            assertEq(IERC20Metadata(eth.vault).totalSupply(), 0, "vault supply after the attempts");
        }
    }
}
