// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IERC20} from "@openzeppelin-contracts-5.7.0/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC4626} from "@openzeppelin-contracts-5.7.0/interfaces/IERC4626.sol";
import {Initializable} from "@openzeppelin-contracts-upgradeable-5.7.0/proxy/utils/Initializable.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibSafeFork} from "rain-deploy-0.1.47/src/lib/LibSafeFork.sol";
import {SafeTx} from "rain-deploy-0.1.47/src/lib/LibSafeTx.sol";
import {ITimelockControllerState, LibTimelockController} from "rain-deploy-0.1.47/src/lib/LibTimelockController.sol";
import {ICloneableV2} from "rain-factory-0.2.26/src/interface/ICloneableV2.sol";
import {
    OffchainAssetReceiptVault,
    OffchainAssetReceiptVaultConfigV2
} from "rain-vats-0.2.30/src/abstract/OffchainAssetReceiptVault.sol";
import {ReceiptVaultConfigV2} from "rain-vats-0.2.30/src/abstract/ReceiptVault.sol";
import {ICertifiableV1} from "rain-vats-0.2.30/src/interface/ICertifiableV1.sol";
import {
    IOffchainAssetReceiptVaultBeaconSetDeployerV1
} from "rain-vats-0.2.30/src/interface/deprecated/IOffchainAssetReceiptVaultBeaconSetDeployerV1.sol";
import {IReceiptV3} from "rain-vats-0.2.30/src/interface/IReceiptV3.sol";
import {IReceiptVaultV3} from "rain-vats-0.2.30/src/interface/IReceiptVaultV3.sol";

import {
    ZerogNewToken,
    ZerogNewTokenMismatch,
    ZerogNewTokenSlotOccupied,
    ZerogNewTokensOutOfStep,
    ZerogNewTokensSlotsTaken
} from "../../script/20261208-create-zerog-ant-zerostack.s.sol";
import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {IAuthorisable} from "../../src/interface/IAuthorisable.sol";
import {IStoxUnifiedDeployerV1} from "../../src/interface/IStoxUnifiedDeployerV1.sol";
import {
    IStoxWrappedTokenVaultBeaconSetDeployerV1
} from "../../src/interface/IStoxWrappedTokenVaultBeaconSetDeployerV1.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {
    BeaconImplementationMismatch,
    BeaconOwnerMismatch,
    LibBeaconInvariants
} from "../../src/lib/LibBeaconInvariants.sol";
import {ClosureCodehashMismatch, ClosureNotDeployed} from "../../src/lib/LibClosureInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {TokenInstance} from "../../src/lib/LibTokenInvariants.sol";
import {IRecordScriptHooks} from "../lib/RootLineRecordScriptTest.sol";
import {CreateZerogAntZerostackHarness} from "./CreateZerogAntZerostackHarness.sol";
import {ZerogRootLineScriptTest} from "./ZerogRootLineScriptTest.sol";

/// @title CreateZerogAntZerostackZerogRootLineTest
/// @notice tANT and tZSTK on 0G, onto the slot fill of the walked line: the two probes, each token's creation and
/// hand-off to the timelock, then the record, or the probes and the record once both landed. The pre-flight refuses
/// the line before the fill, deployers out of step or short of the fill, an outside creation in or past the slots, an
/// occupied slot, the timelock off its state, unpinned deployers, an empty facet and beacons off the timelock or their
/// implementation; a front-run through any of the three deployers reverts the whole bundle; the post-state refuses
/// each token field off what the bundle creates, and deployers past the tokens.
contract CreateZerogAntZerostackZerogRootLineTest is ZerogRootLineScriptTest {
    address internal constant VAULT_DEPLOYER =
        LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1;
    address internal constant WRAPPER_DEPLOYER = LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1;

    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new CreateZerogAntZerostackHarness("zerog-root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS;
    }

    function harness() internal view returns (CreateZerogAntZerostackHarness) {
        return CreateZerogAntZerostackHarness(address(sScript));
    }

    function callTx(address to, bytes memory data) internal pure returns (SafeTx memory) {
        return SafeTx({to: to, value: 0, data: data, operation: Enum.Operation.Call});
    }

    function createTx(ZerogNewToken memory newToken) internal pure returns (SafeTx memory) {
        return callTx(
            LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1,
            abi.encodeCall(
                IStoxUnifiedDeployerV1.newTokenAndWrapperVault,
                (OffchainAssetReceiptVaultConfigV2({
                        initialAdmin: address(zerogSafe()),
                        receiptVaultConfig: ReceiptVaultConfigV2({
                            asset: address(0), name: newToken.name, symbol: newToken.symbol, receipt: address(0)
                        })
                    }))
            )
        );
    }

    function expectedZerogBundle() internal view override returns (SafeTx[] memory txs) {
        ZerogNewToken[] memory tokens = harness().callNewTokens();
        TokenInstance memory first = harness().callToken(67);
        TokenInstance memory second = harness().callToken(68);
        bytes memory probe = abi.encodeCall(ICloneableV2.initialize, (""));
        bytes memory handOff = abi.encodeCall(Ownable.transferOwnership, (zerogTimelock()));
        txs = new SafeTx[](7);
        txs[0] = callTx(first.receiptVault, probe);
        txs[1] = callTx(first.wrappedTokenVault, probe);
        txs[2] = createTx(tokens[0]);
        txs[3] = callTx(first.receiptVault, handOff);
        txs[4] = createTx(tokens[1]);
        txs[5] = callTx(second.receiptVault, handOff);
        txs[6] = LibStoxMigrations.recordTx(declared());
    }

    function executeAsSafe(SafeTx[] memory txs) external {
        LibSafeFork.executeBundle(vm, zerogSafe(), txs);
    }

    function callAsSafe(SafeTx memory entry) external {
        LibSafeFork.simulateCall(vm, zerogSafe(), entry.to, entry.data);
    }

    function vault(uint256 slot) internal view returns (address) {
        return harness().callToken(slot).receiptVault;
    }

    function assertPostStateRefuses(uint256 slot, string memory field) internal {
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokenMismatch.selector, slot, field));
        sScript.callAssertPostState();
    }

    function frontRunConfig(string memory name) internal pure returns (OffchainAssetReceiptVaultConfigV2 memory) {
        return OffchainAssetReceiptVaultConfigV2({
            initialAdmin: address(0xBEEF),
            receiptVaultConfig: ReceiptVaultConfigV2({asset: address(0), name: name, symbol: "FR", receipt: address(0)})
        });
    }

    function createAsOutsider(string memory name) internal {
        vm.prank(address(0xBEEF));
        IStoxUnifiedDeployerV1(LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1)
            .newTokenAndWrapperVault(frontRunConfig(name));
    }

    function testNewTokensAreTantThenTzstk() external view {
        ZerogNewToken[] memory tokens = harness().callNewTokens();
        assertEq(tokens.length, 2, "two tokens");
        assertEq(tokens[0].name, "Anthropic, PBC ST0x", "first name");
        assertEq(tokens[0].symbol, "tANT", "first symbol");
        assertEq(tokens[1].name, "ZeroStack Corp. ST0x", "second name");
        assertEq(tokens[1].symbol, "tZSTK", "second symbol");
    }

    /// @notice Without the fill, 0G's deployers sit at the 65 production tokens, which the pre-flight refuses even on
    /// a line that claims the fill.
    function testPreflightRefusesDeployersAtTheProductionTokens() external {
        vm.setNonceUnsafe(VAULT_DEPLOYER, 3 + 2 * 65);
        vm.setNonceUnsafe(WRAPPER_DEPLOYER, 1 + 65);
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensOutOfStep.selector, uint256(3 + 2 * 65), uint256(1 + 65)));
        sScript.callPreflight();
    }

    function testPreflightRefusesAVaultDeployerOutOfStep() external {
        vm.setNonceUnsafe(VAULT_DEPLOYER, 3 + 2 * 68);
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensOutOfStep.selector, uint256(3 + 2 * 68), uint256(1 + 67)));
        sScript.callPreflight();
    }

    function testPreflightRefusesAWrapperDeployerOutOfStep() external {
        vm.setNonceUnsafe(WRAPPER_DEPLOYER, 1 + 68);
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensOutOfStep.selector, uint256(3 + 2 * 67), uint256(1 + 68)));
        sScript.callPreflight();
    }

    /// @notice A vault deployer half way through a token, a receipt without its vault, is refused.
    function testPreflightRefusesAVaultDeployerMidToken() external {
        vm.setNonceUnsafe(VAULT_DEPLOYER, 3 + 2 * 67 + 1);
        vm.expectRevert(
            abi.encodeWithSelector(ZerogNewTokensOutOfStep.selector, uint256(3 + 2 * 67 + 1), uint256(1 + 67))
        );
        sScript.callPreflight();
    }

    function assertPreflightRefusesCodeAt(uint256 slot, address occupied) internal {
        uint256 clean = vm.snapshotState();
        vm.etch(occupied, hex"00");
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokenSlotOccupied.selector, slot, occupied));
        sScript.callPreflight();
        vm.revertToState(clean);
    }

    /// @notice Code at any of the six addresses the tokens take is refused, at its slot.
    function testPreflightRefusesAnOccupiedSlot() external {
        for (uint256 slot = 67; slot <= 68; slot++) {
            TokenInstance memory next = harness().callToken(slot);
            assertPreflightRefusesCodeAt(slot, next.receipt);
            assertPreflightRefusesCodeAt(slot, next.receiptVault);
            assertPreflightRefusesCodeAt(slot, next.wrappedTokenVault);
        }
    }

    function testPreflightRefusesTheTimelockOffState() external {
        vm.mockCall(zerogTimelock(), abi.encodeCall(ITimelockControllerState.getMinDelay, ()), abi.encode(uint256(1)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibTimelockController.TimelockMinDelayMismatch.selector,
                zerogTimelock(),
                LibTimelockInvariants.TIMELOCK_MIN_DELAY,
                1
            )
        );
        sScript.callPreflight();
    }

    /// @notice A creation that lands after the bundle is authored takes tANT's slot, so the vault probe, and the
    /// whole bundle, reverts, and the next pre-flight refuses the taken slot.
    function testFrontRunAfterAuthoringRevertsTheWholeBundle() external {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        createAsOutsider("Front-run");
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        this.callAsSafe(txs[0]);
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GS013"));
        this.executeAsSafe(txs);
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(68)));
        sScript.callPreflight();
    }

    /// @notice A receipt and vault created through the vault deployer alone take tANT's vault address, so the vault
    /// probe, and the whole bundle, reverts.
    function testVaultDeployerFrontRunRevertsTheWholeBundle() external {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        vm.prank(address(0xBEEF));
        IOffchainAssetReceiptVaultBeaconSetDeployerV1(VAULT_DEPLOYER)
            .newOffchainAssetReceiptVault(frontRunConfig("Vault front-run"));
        assertEq(harness().callToken(67).wrappedTokenVault.code.length, 0, "first wrapper still empty");
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        this.callAsSafe(txs[0]);
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GS013"));
        this.executeAsSafe(txs);
    }

    /// @notice A wrapper created through the wrapper deployer alone takes tANT's wrapper address and leaves its vault
    /// address empty: the vault probe passes, the wrapper probe refuses, and the whole bundle reverts.
    function testWrapperDeployerFrontRunRevertsTheWholeBundle() external {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        vm.prank(address(0xBEEF));
        IStoxWrappedTokenVaultBeaconSetDeployerV1(WRAPPER_DEPLOYER).newStoxWrappedTokenVault(vault(0));
        assertEq(vault(67).code.length, 0, "first vault still empty");
        this.callAsSafe(txs[0]);
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        this.callAsSafe(txs[1]);
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GS013"));
        this.executeAsSafe(txs);
    }

    /// @notice Tokens already landed, without the record, leave the probes at the slot after them and the record to
    /// author, and it passes the post-state.
    function testLandedTokensAuthorTheProbesAndTheRecord() external {
        executeBundlePrefix(sScript.callAuthorBundle().length - 1);
        sScript.callPreflight();
        SafeTx[] memory txs = sScript.callAuthorBundle();
        TokenInstance memory next = harness().callToken(69);
        bytes memory probe = abi.encodeCall(ICloneableV2.initialize, (""));
        SafeTx[] memory expected = new SafeTx[](3);
        expected[0] = callTx(next.receiptVault, probe);
        expected[1] = callTx(next.wrappedTokenVault, probe);
        expected[2] = LibStoxMigrations.recordTx(declared());
        assertExpectedZerogBundle(txs, expected);
        LibSafeFork.executeBundle(vm, zerogSafe(), txs);
        sScript.callAssertPostState();
    }

    /// @notice A creation after the tokens' record is authored takes the probed slot, so the vault probe, and the
    /// whole bundle with the record, reverts.
    function testFrontRunOnLandedTokensRevertsTheRecord() external {
        executeBundlePrefix(sScript.callAuthorBundle().length - 1);
        SafeTx[] memory txs = sScript.callAuthorBundle();
        createAsOutsider("Later");
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        this.callAsSafe(txs[0]);
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GS013"));
        this.executeAsSafe(txs);
    }

    /// @notice An outside creation in tANT's slot takes its addresses, so the pre-flight and the authoring refuse.
    function testOutsideCreationInTheFirstSlotIsRefused() external {
        createAsOutsider("Outside");
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(68)));
        sScript.callPreflight();
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(68)));
        sScript.callAuthorBundle();
    }

    /// @notice Outside creations in both slots bring the deployers to the tokens' count but are not the tokens.
    function testOutsideCreationsInBothSlotsAreRefused() external {
        createAsOutsider("Outside one");
        createAsOutsider("Outside two");
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokenMismatch.selector, uint256(67), "owner"));
        sScript.callPreflight();
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokenMismatch.selector, uint256(67), "owner"));
        sScript.callAuthorBundle();
    }

    /// @notice A creation after the tokens took a slot past them, so the pre-flight and the authoring refuse.
    function testOutsideCreationAfterTheTokensIsRefused() external {
        executeBundlePrefix(sScript.callAuthorBundle().length - 1);
        createAsOutsider("Later");
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(70)));
        sScript.callPreflight();
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(70)));
        sScript.callAuthorBundle();
    }

    /// @notice Landed tokens are checked to the last: a renamed tZSTK is refused before the record is authored.
    function testLandedTokensWithARenamedSecondAreRefused() external {
        executeBundlePrefix(sScript.callAuthorBundle().length - 1);
        vm.mockCall(vault(68), abi.encodeCall(IERC20Metadata.name, ()), abi.encode("Another"));
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokenMismatch.selector, uint256(68), "name"));
        sScript.callPreflight();
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokenMismatch.selector, uint256(68), "name"));
        sScript.callAuthorBundle();
    }

    function assertPreflightRefusesForeignCodeAt(address pinned, bytes32 codehash) internal {
        vm.etch(pinned, hex"00");
        vm.expectRevert(abi.encodeWithSelector(ClosureCodehashMismatch.selector, pinned, codehash, keccak256(hex"00")));
        sScript.callPreflight();
    }

    function testPreflightRefusesAnUnpinnedUnifiedDeployer() external {
        assertPreflightRefusesForeignCodeAt(
            LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1, LibProdDeployV4.STOX_UNIFIED_DEPLOYER_CODEHASH_0_1_1
        );
    }

    function testPreflightRefusesAnUnpinnedVaultDeployer() external {
        assertPreflightRefusesForeignCodeAt(
            VAULT_DEPLOYER, LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_CODEHASH_0_1_1
        );
    }

    function testPreflightRefusesAnUnpinnedWrapperDeployer() external {
        assertPreflightRefusesForeignCodeAt(
            WRAPPER_DEPLOYER, LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_CODEHASH_0_1_1
        );
    }

    /// @notice The 0.1.30 vault's `fallback()` delegatecalls the facet, so a facet with no code is refused.
    function testPreflightRefusesAnEmptyFacet() external {
        vm.etch(LibProdDeployV4.STOX_CORPORATE_ACTIONS_FACET_0_1_30, "");
        vm.expectRevert(
            abi.encodeWithSelector(ClosureNotDeployed.selector, LibProdDeployV4.STOX_CORPORATE_ACTIONS_FACET_0_1_30)
        );
        sScript.callPreflight();
    }

    function vaultBeacon() internal view returns (address) {
        return LibBeaconInvariants.prodBeaconsForChainId(block.chainid)[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX];
    }

    function testPreflightRefusesABeaconOffTheTimelock() external {
        address beacon = vaultBeacon();
        vm.prank(zerogTimelock());
        Ownable(beacon).transferOwnership(address(0xBEEF));
        vm.expectRevert(abi.encodeWithSelector(BeaconOwnerMismatch.selector, beacon, zerogTimelock(), address(0xBEEF)));
        sScript.callPreflight();
    }

    function testPreflightRefusesAVaultBeaconOffItsImplementation() external {
        address beacon = vaultBeacon();
        vm.prank(zerogTimelock());
        (bool ok,) =
            beacon.call(abi.encodeWithSignature("upgradeTo(address)", LibProdDeployV4.STOX_RECEIPT_VAULT_0_1_1));
        assertTrue(ok, "beacon moved back");
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconImplementationMismatch.selector,
                beacon,
                LibProdDeployV4.STOX_RECEIPT_VAULT_0_1_30,
                LibProdDeployV4.STOX_RECEIPT_VAULT_0_1_1
            )
        );
        sScript.callPreflight();
    }

    function testPostStateRefusesATokenOnAnAuthoriser() external {
        executeBundle();
        vm.mockCall(
            vault(68),
            abi.encodeCall(IAuthorisable.authorizer, ()),
            abi.encode(LibAuthoriserInvariants.authoriserForChainId(block.chainid))
        );
        assertPostStateRefuses(68, "authoriser");
    }

    function testPostStateRefusesATokenOffTheTimelock() external {
        executeBundle();
        vm.mockCall(vault(67), abi.encodeCall(Ownable.owner, ()), abi.encode(address(zerogSafe())));
        assertPostStateRefuses(67, "owner");
    }

    function testPostStateRefusesARenamedToken() external {
        executeBundle();
        vm.mockCall(vault(68), abi.encodeCall(IERC20Metadata.name, ()), abi.encode("Another"));
        assertPostStateRefuses(68, "name");
    }

    function testPostStateRefusesAResymbolledToken() external {
        executeBundle();
        vm.mockCall(vault(67), abi.encodeCall(IERC20Metadata.symbol, ()), abi.encode("x"));
        assertPostStateRefuses(67, "symbol");
    }

    function testPostStateRefusesAMintedToken() external {
        executeBundle();
        vm.mockCall(vault(67), abi.encodeCall(IERC20.totalSupply, ()), abi.encode(uint256(1)));
        assertPostStateRefuses(67, "vault supply");
    }

    function testPostStateRefusesAMintedWrapper() external {
        executeBundle();
        vm.mockCall(
            harness().callToken(68).wrappedTokenVault, abi.encodeCall(IERC20.totalSupply, ()), abi.encode(uint256(1))
        );
        assertPostStateRefuses(68, "wrapper supply");
    }

    function testPostStateRefusesAReceiptOffItsProxy() external {
        executeBundle();
        vm.etch(harness().callToken(67).receipt, hex"00");
        assertPostStateRefuses(67, "receipt proxy");
    }

    function testPostStateRefusesAVaultOffItsProxy() external {
        executeBundle();
        vm.etch(vault(68), hex"00");
        assertPostStateRefuses(68, "vault proxy");
    }

    function testPostStateRefusesAWrapperOffItsProxy() external {
        executeBundle();
        vm.etch(harness().callToken(67).wrappedTokenVault, hex"00");
        assertPostStateRefuses(67, "wrapper proxy");
    }

    function testPostStateRefusesAVaultOnAnotherReceipt() external {
        executeBundle();
        vm.mockCall(vault(68), abi.encodeCall(IReceiptVaultV3.receipt, ()), abi.encode(address(0xBEEF)));
        assertPostStateRefuses(68, "vault receipt");
    }

    function testPostStateRefusesAReceiptManagedByAnother() external {
        executeBundle();
        vm.mockCall(
            harness().callToken(67).receipt, abi.encodeCall(IReceiptV3.manager, ()), abi.encode(address(0xBEEF))
        );
        assertPostStateRefuses(67, "receipt manager");
    }

    function testPostStateRefusesAWrapperOfAnotherAsset() external {
        executeBundle();
        vm.mockCall(
            harness().callToken(68).wrappedTokenVault, abi.encodeCall(IERC4626.asset, ()), abi.encode(address(0xBEEF))
        );
        assertPostStateRefuses(68, "wrapper asset");
    }

    function testPostStateRefusesARenamedWrapper() external {
        executeBundle();
        vm.mockCall(harness().callToken(68).wrappedTokenVault, abi.encodeCall(IERC20Metadata.name, ()), abi.encode("x"));
        assertPostStateRefuses(68, "wrapper name");
    }

    function testPostStateRefusesAResymbolledWrapper() external {
        executeBundle();
        vm.mockCall(
            harness().callToken(67).wrappedTokenVault, abi.encodeCall(IERC20Metadata.symbol, ()), abi.encode("x")
        );
        assertPostStateRefuses(67, "wrapper symbol");
    }

    function testPostStateRefusesAResymbolledReceipt() external {
        executeBundle();
        vm.mockCall(harness().callToken(68).receipt, abi.encodeCall(IReceiptV3.symbol, ()), abi.encode("x"));
        assertPostStateRefuses(68, "receipt symbol");
    }

    /// @notice A look-alike minted and burnt back to zero before it was handed to the timelock is refused before the
    /// record is authored.
    function testLandedTokensMintedBeforeAreRefused() external {
        executeBundlePrefix(sScript.callAuthorBundle().length - 1);
        vm.mockCall(vault(67), abi.encodeCall(OffchainAssetReceiptVault.highwaterId, ()), abi.encode(uint256(1)));
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokenMismatch.selector, uint256(67), "minted before"));
        sScript.callPreflight();
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokenMismatch.selector, uint256(67), "minted before"));
        sScript.callAuthorBundle();
    }

    function testPostStateRefusesATokenMintedBefore() external {
        executeBundle();
        vm.mockCall(vault(68), abi.encodeCall(OffchainAssetReceiptVault.highwaterId, ()), abi.encode(uint256(1)));
        assertPostStateRefuses(68, "minted before");
    }

    function testPostStateRefusesACertifiedToken() external {
        executeBundle();
        vm.mockCall(vault(67), abi.encodeCall(ICertifiableV1.isCertificationExpired, ()), abi.encode(false));
        assertPostStateRefuses(67, "certified");
    }

    /// @notice The record without the creations leaves the deployers at the fill's count, which the post-state refuses.
    function testPostStateRefusesTheRecordWithoutTheTokens() external {
        LibTestRootLine.write(vm, address(zerogSafe()), declaredId(), declaredOnto());
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(67)));
        sScript.callAssertPostState();
    }

    /// @notice A creation after the tokens moves the deployers past Ethereum's count, which the post-state refuses.
    function testPostStateRefusesDeployersPastTheTokens() external {
        executeBundle();
        createAsOutsider("Later");
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(70)));
        sScript.callAssertPostState();
    }

    function testArtifactNamesTheBundleForItsSigners() external {
        harness().run();
        assertEq(
            vm.parseJsonString(vm.readFile(harness().callArtifactPath()), ".meta.name"),
            "ST0x: create tANT and tZSTK on 0G, unmintable, through the 0.1.1 unified deployer"
        );
        assertEq(harness().callArtifactPath(), "out/20261208-create-zerog-ant-zerostack-16661-zerog-root-line.json");
    }
}
