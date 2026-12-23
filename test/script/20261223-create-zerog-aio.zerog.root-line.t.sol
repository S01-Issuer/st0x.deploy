// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IERC20} from "@openzeppelin-contracts-5.7.0/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC4626} from "@openzeppelin-contracts-5.7.0/interfaces/IERC4626.sol";
import {Initializable} from "@openzeppelin-contracts-upgradeable-5.7.0/proxy/utils/Initializable.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {OwnerManager} from "safe-global-safe-smart-account-1.4.1-3/contracts/base/OwnerManager.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibSafe} from "rain-deploy-0.1.62/src/lib/LibSafe.sol";
import {LibSafeFork} from "rain-deploy-0.1.62/src/lib/LibSafeFork.sol";
import {SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {ITimelockControllerState, LibTimelockController} from "rain-deploy-0.1.62/src/lib/LibTimelockController.sol";
import {ICloneableV2} from "rain-factory-0.2.40/src/interface/ICloneableV2.sol";
import {
    OffchainAssetReceiptVault,
    OffchainAssetReceiptVaultConfigV2
} from "rain-vats-0.2.42/src/abstract/OffchainAssetReceiptVault.sol";
import {ReceiptVaultConfigV2} from "rain-vats-0.2.42/src/abstract/ReceiptVault.sol";
import {ICertifiableV1} from "rain-vats-0.2.42/src/interface/ICertifiableV1.sol";
import {
    IOffchainAssetReceiptVaultBeaconSetDeployerV1
} from "rain-vats-0.2.42/src/interface/deprecated/IOffchainAssetReceiptVaultBeaconSetDeployerV1.sol";
import {IReceiptV3} from "rain-vats-0.2.42/src/interface/IReceiptV3.sol";
import {IReceiptVaultV3} from "rain-vats-0.2.42/src/interface/IReceiptVaultV3.sol";

import {
    ZerogNewToken,
    ZerogNewTokenMismatch,
    ZerogNewTokensOutOfStep,
    ZerogNewTokensSlotsTaken
} from "../../script/20261208-create-zerog-ant-zerostack.s.sol";
import {zerogAioToken} from "../../script/20261223-create-zerog-aio.s.sol";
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
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {TokenInstance} from "../../src/lib/LibTokenInvariants.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {IRecordScriptHooks} from "../lib/RootLineRecordScriptTest.sol";
import {CreateZerogAioHarness} from "./CreateZerogAioHarness.sol";
import {ZerogRootLineScriptTest} from "./ZerogRootLineScriptTest.sol";

/// @title CreateZerogAioZerogRootLineTest
/// @notice tAIO on 0G, onto tANT and tZSTK on the walked line: the two probes, the creation and hand-off to the
/// timelock, then the record. The pre-flight refuses deployers out of step or short of the slot, any creation in or
/// past it, the timelock off its state, unpinned deployers, an empty facet and beacons off the timelock or their
/// implementation; a front-run through any of the three deployers reverts the whole bundle; the post-state refuses
/// each token field off what the bundle creates, and deployers off the token's count.
contract CreateZerogAioZerogRootLineTest is ZerogRootLineScriptTest {
    address internal constant VAULT_DEPLOYER =
        LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1;
    address internal constant WRAPPER_DEPLOYER = LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1;

    /// @notice tAIO's creation index: after the 65 tokens, the two placeholders, tANT and tZSTK.
    uint256 internal constant SLOT = 69;

    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new CreateZerogAioHarness("zerog-root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.CREATE_ZEROG_AIO;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK;
    }

    function harness() internal view returns (CreateZerogAioHarness) {
        return CreateZerogAioHarness(address(sScript));
    }

    function callTx(address to, bytes memory data) internal pure returns (SafeTx memory) {
        return SafeTx({to: to, value: 0, data: data, operation: Enum.Operation.Call});
    }

    function expectedZerogBundle() internal view override returns (SafeTx[] memory txs) {
        ZerogNewToken memory aio = zerogAioToken();
        TokenInstance memory instance = harness().callToken(SLOT);
        bytes memory probe = abi.encodeCall(ICloneableV2.initialize, (""));
        txs = new SafeTx[](5);
        txs[0] = callTx(instance.receiptVault, probe);
        txs[1] = callTx(instance.wrappedTokenVault, probe);
        txs[2] = callTx(
            LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1,
            abi.encodeCall(
                IStoxUnifiedDeployerV1.newTokenAndWrapperVault,
                (OffchainAssetReceiptVaultConfigV2({
                        initialAdmin: address(zerogSafe()),
                        receiptVaultConfig: ReceiptVaultConfigV2({
                            asset: address(0), name: aio.name, symbol: aio.symbol, receipt: address(0)
                        })
                    }))
            )
        );
        txs[3] = callTx(instance.receiptVault, abi.encodeCall(Ownable.transferOwnership, (zerogTimelock())));
        txs[4] = LibStoxMigrations.recordTx(declared());
    }

    function executeAsSafe(SafeTx[] memory txs) external {
        LibSafeFork.executeBundle(vm, zerogSafe(), txs);
    }

    function callAsSafe(SafeTx memory entry) external {
        LibSafeFork.simulateCall(vm, zerogSafe(), entry.to, entry.data);
    }

    function vault() internal view returns (address) {
        return harness().callToken(SLOT).receiptVault;
    }

    function wrapper() internal view returns (address) {
        return harness().callToken(SLOT).wrappedTokenVault;
    }

    function receipt() internal view returns (address) {
        return harness().callToken(SLOT).receipt;
    }

    function assertPostStateRefuses(string memory field) internal {
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokenMismatch.selector, SLOT, field));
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

    function testNewTokenIsTaio() external pure {
        ZerogNewToken memory aio = zerogAioToken();
        assertEq(aio.name, "Virtus Artificial Intelligence & Technology Opportunities Fund ST0x", "name");
        assertEq(aio.symbol, "tAIO", "symbol");
    }

    /// @notice Short of tANT and tZSTK, 0G's deployers sit at the slot fill's count, which the pre-flight refuses even
    /// on a line that claims both.
    function testPreflightRefusesDeployersAtTheFill() external {
        vm.setNonceUnsafe(VAULT_DEPLOYER, 3 + 2 * 67);
        vm.setNonceUnsafe(WRAPPER_DEPLOYER, 1 + 67);
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensOutOfStep.selector, uint256(3 + 2 * 67), uint256(1 + 67)));
        sScript.callPreflight();
    }

    function testPreflightRefusesAVaultDeployerOutOfStep() external {
        vm.setNonceUnsafe(VAULT_DEPLOYER, 3 + 2 * 70);
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensOutOfStep.selector, uint256(3 + 2 * 70), uint256(1 + 69)));
        sScript.callPreflight();
    }

    function testPreflightRefusesAWrapperDeployerOutOfStep() external {
        vm.setNonceUnsafe(WRAPPER_DEPLOYER, 1 + 70);
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensOutOfStep.selector, uint256(3 + 2 * 69), uint256(1 + 70)));
        sScript.callPreflight();
    }

    /// @notice A vault deployer half way through a token, a receipt without its vault, is refused.
    function testPreflightRefusesAVaultDeployerMidToken() external {
        vm.setNonceUnsafe(VAULT_DEPLOYER, 3 + 2 * 69 + 1);
        vm.expectRevert(
            abi.encodeWithSelector(ZerogNewTokensOutOfStep.selector, uint256(3 + 2 * 69 + 1), uint256(1 + 69))
        );
        sScript.callPreflight();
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

    /// @notice A creation that lands after the bundle is authored takes tAIO's slot, so the vault probe, and the whole
    /// bundle, reverts, and the next pre-flight refuses the taken slot.
    function testFrontRunAfterAuthoringRevertsTheWholeBundle() external {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        createAsOutsider("Front-run");
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        this.callAsSafe(txs[0]);
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GS013"));
        this.executeAsSafe(txs);
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(70)));
        sScript.callPreflight();
    }

    /// @notice A receipt and vault created through the vault deployer alone take tAIO's vault address, so the vault
    /// probe, and the whole bundle, reverts.
    function testVaultDeployerFrontRunRevertsTheWholeBundle() external {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        vm.prank(address(0xBEEF));
        IOffchainAssetReceiptVaultBeaconSetDeployerV1(VAULT_DEPLOYER)
            .newOffchainAssetReceiptVault(frontRunConfig("Vault front-run"));
        assertEq(wrapper().code.length, 0, "wrapper still empty");
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        this.callAsSafe(txs[0]);
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GS013"));
        this.executeAsSafe(txs);
    }

    /// @notice A wrapper created through the wrapper deployer alone takes tAIO's wrapper address and leaves its vault
    /// address empty: the vault probe passes, the wrapper probe refuses, and the whole bundle reverts.
    function testWrapperDeployerFrontRunRevertsTheWholeBundle() external {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        vm.prank(address(0xBEEF));
        IStoxWrappedTokenVaultBeaconSetDeployerV1(WRAPPER_DEPLOYER)
            .newStoxWrappedTokenVault(harness().callToken(0).receiptVault);
        assertEq(vault().code.length, 0, "vault still empty");
        this.callAsSafe(txs[0]);
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        this.callAsSafe(txs[1]);
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GS013"));
        this.executeAsSafe(txs);
    }

    /// @notice A token in the slot without the record is not the bundle's own, so it is refused, not recorded over.
    function testTokenWithoutTheRecordIsRefused() external {
        executeBundlePrefix(sScript.callAuthorBundle().length - 1);
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(70)));
        sScript.callPreflight();
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(70)));
        sScript.callAuthorBundle();
    }

    /// @notice An outside creation in tAIO's slot takes its addresses, so the pre-flight and the authoring refuse.
    function testOutsideCreationInTheSlotIsRefused() external {
        createAsOutsider("Outside");
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(70)));
        sScript.callPreflight();
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(70)));
        sScript.callAuthorBundle();
    }

    /// @notice A creation after the token took a slot past it, so the pre-flight and the authoring refuse.
    function testOutsideCreationAfterTheTokenIsRefused() external {
        executeBundlePrefix(sScript.callAuthorBundle().length - 1);
        createAsOutsider("Later");
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(71)));
        sScript.callPreflight();
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(71)));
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

    function testPostStateRefusesABeaconOffTheTimelock() external {
        executeBundle();
        address beacon = vaultBeacon();
        vm.prank(zerogTimelock());
        Ownable(beacon).transferOwnership(address(0xBEEF));
        vm.expectRevert(abi.encodeWithSelector(BeaconOwnerMismatch.selector, beacon, zerogTimelock(), address(0xBEEF)));
        sScript.callAssertPostState();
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

    function testPreflightRefusesAWrapperBeaconOffItsImplementation() external {
        uint256 index = LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX;
        address beacon = LibBeaconInvariants.prodBeaconsForChainId(block.chainid)[index];
        address expected = LibBeaconInvariants.prodExpectedImplementationsForChainId(block.chainid)[index];
        vm.prank(zerogTimelock());
        (bool ok,) =
            beacon.call(abi.encodeWithSignature("upgradeTo(address)", LibProdDeployV4.STOX_RECEIPT_VAULT_0_1_30));
        assertTrue(ok, "beacon moved");
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconImplementationMismatch.selector, beacon, expected, LibProdDeployV4.STOX_RECEIPT_VAULT_0_1_30
            )
        );
        sScript.callPreflight();
    }

    /// @notice Moves the receipt beacon to the vault implementation and expects the next check to refuse it.
    function expectReceiptBeaconRefused() internal {
        uint256 index = LibBeaconInvariants.RECEIPT_BEACON_INDEX;
        address beacon = LibBeaconInvariants.prodBeaconsForChainId(block.chainid)[index];
        address expected = LibBeaconInvariants.prodExpectedImplementationsForChainId(block.chainid)[index];
        vm.prank(zerogTimelock());
        (bool ok,) =
            beacon.call(abi.encodeWithSignature("upgradeTo(address)", LibProdDeployV4.STOX_RECEIPT_VAULT_0_1_30));
        assertTrue(ok, "beacon moved");
        vm.expectRevert(
            abi.encodeWithSelector(
                BeaconImplementationMismatch.selector, beacon, expected, LibProdDeployV4.STOX_RECEIPT_VAULT_0_1_30
            )
        );
    }

    function testPreflightRefusesAReceiptBeaconOffItsImplementation() external {
        expectReceiptBeaconRefused();
        sScript.callPreflight();
    }

    function testPostStateRefusesAReceiptBeaconOffItsImplementation() external {
        executeBundle();
        expectReceiptBeaconRefused();
        sScript.callAssertPostState();
    }

    function testPostStateRefusesASafeOffPolicy() external {
        executeBundle();
        vm.mockCall(safeAddress(), abi.encodeCall(OwnerManager.getThreshold, ()), abi.encode(uint256(1)));
        vm.expectRevert(
            abi.encodeWithSelector(
                LibSafe.SafeThresholdMismatch.selector,
                safeAddress(),
                LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD,
                1
            )
        );
        sScript.callAssertPostState();
    }

    function testPostStateRefusesATokenOnAnAuthoriser() external {
        executeBundle();
        vm.mockCall(
            vault(),
            abi.encodeCall(IAuthorisable.authorizer, ()),
            abi.encode(LibAuthoriserInvariants.authoriserForChainId(block.chainid))
        );
        assertPostStateRefuses("authoriser");
    }

    function testPostStateRefusesATokenOffTheTimelock() external {
        executeBundle();
        vm.mockCall(vault(), abi.encodeCall(Ownable.owner, ()), abi.encode(address(zerogSafe())));
        assertPostStateRefuses("owner");
    }

    function testPostStateRefusesARenamedToken() external {
        executeBundle();
        vm.mockCall(vault(), abi.encodeCall(IERC20Metadata.name, ()), abi.encode("Another"));
        assertPostStateRefuses("name");
    }

    function testPostStateRefusesAResymbolledToken() external {
        executeBundle();
        vm.mockCall(vault(), abi.encodeCall(IERC20Metadata.symbol, ()), abi.encode("x"));
        assertPostStateRefuses("symbol");
    }

    function testPostStateRefusesAMintedToken() external {
        executeBundle();
        vm.mockCall(vault(), abi.encodeCall(IERC20.totalSupply, ()), abi.encode(uint256(1)));
        assertPostStateRefuses("vault supply");
    }

    function testPostStateRefusesAMintedWrapper() external {
        executeBundle();
        vm.mockCall(wrapper(), abi.encodeCall(IERC20.totalSupply, ()), abi.encode(uint256(1)));
        assertPostStateRefuses("wrapper supply");
    }

    function testPostStateRefusesAReceiptOffItsProxy() external {
        executeBundle();
        vm.etch(receipt(), hex"00");
        assertPostStateRefuses("receipt proxy");
    }

    function testPostStateRefusesAVaultOffItsProxy() external {
        executeBundle();
        vm.etch(vault(), hex"00");
        assertPostStateRefuses("vault proxy");
    }

    function testPostStateRefusesAWrapperOffItsProxy() external {
        executeBundle();
        vm.etch(wrapper(), hex"00");
        assertPostStateRefuses("wrapper proxy");
    }

    function testPostStateRefusesAVaultOnAnotherReceipt() external {
        executeBundle();
        vm.mockCall(vault(), abi.encodeCall(IReceiptVaultV3.receipt, ()), abi.encode(address(0xBEEF)));
        assertPostStateRefuses("vault receipt");
    }

    function testPostStateRefusesAReceiptManagedByAnother() external {
        executeBundle();
        vm.mockCall(receipt(), abi.encodeCall(IReceiptV3.manager, ()), abi.encode(address(0xBEEF)));
        assertPostStateRefuses("receipt manager");
    }

    function testPostStateRefusesAWrapperOfAnotherAsset() external {
        executeBundle();
        vm.mockCall(wrapper(), abi.encodeCall(IERC4626.asset, ()), abi.encode(address(0xBEEF)));
        assertPostStateRefuses("wrapper asset");
    }

    function testPostStateRefusesARenamedWrapper() external {
        executeBundle();
        vm.mockCall(wrapper(), abi.encodeCall(IERC20Metadata.name, ()), abi.encode("x"));
        assertPostStateRefuses("wrapper name");
    }

    function testPostStateRefusesAResymbolledWrapper() external {
        executeBundle();
        vm.mockCall(wrapper(), abi.encodeCall(IERC20Metadata.symbol, ()), abi.encode("x"));
        assertPostStateRefuses("wrapper symbol");
    }

    function testPostStateRefusesAResymbolledReceipt() external {
        executeBundle();
        vm.mockCall(receipt(), abi.encodeCall(IReceiptV3.symbol, ()), abi.encode("x"));
        assertPostStateRefuses("receipt symbol");
    }

    function testPostStateRefusesATokenMintedBefore() external {
        executeBundle();
        vm.mockCall(vault(), abi.encodeCall(OffchainAssetReceiptVault.highwaterId, ()), abi.encode(uint256(1)));
        assertPostStateRefuses("minted before");
    }

    function testPostStateRefusesACertifiedToken() external {
        executeBundle();
        vm.mockCall(vault(), abi.encodeCall(ICertifiableV1.isCertificationExpired, ()), abi.encode(false));
        assertPostStateRefuses("certified");
    }

    /// @notice The record without the creation leaves the deployers at tAIO's slot, which the post-state refuses.
    function testPostStateRefusesTheRecordWithoutTheToken() external {
        LibTestRootLine.write(vm, address(zerogSafe()), declaredId(), declaredOnto());
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(69)));
        sScript.callAssertPostState();
    }

    /// @notice A creation after the token moves the deployers past its count, which the post-state refuses.
    function testPostStateRefusesDeployersPastTheToken() external {
        executeBundle();
        createAsOutsider("Later");
        vm.expectRevert(abi.encodeWithSelector(ZerogNewTokensSlotsTaken.selector, uint256(71)));
        sScript.callAssertPostState();
    }

    /// @notice After the hand-off, the Safe schedules an owner call on tAIO's vault through the timelock: it cannot
    /// execute inside the delay, executes after it, and moves the vault to the next owner.
    function testTimelockCanTransferTheVaultOnward() external {
        executeBundle();
        address aioVault = vault();
        address nextOwner = makeAddr("aio-next-owner");
        TimelockController controller = TimelockController(payable(zerogTimelock()));
        bytes memory data = abi.encodeCall(Ownable.transferOwnership, (nextOwner));
        bytes32 salt = keccak256("aio-next-owner");
        uint256 delay = controller.getMinDelay();
        assertEq(delay, LibTimelockInvariants.TIMELOCK_MIN_DELAY, "timelock delay");
        bytes32 operation = controller.hashOperation(aioVault, 0, data, bytes32(0), salt);
        uint256 scheduledAt = block.timestamp;
        LibSafeFork.simulateNPlus1(
            vm,
            zerogSafe(),
            address(controller),
            abi.encodeCall(TimelockController.schedule, (aioVault, 0, data, bytes32(0), salt, delay))
        );
        assertTrue(controller.isOperationPending(operation), "scheduled");
        assertFalse(controller.isOperationReady(operation), "not ready inside the delay");

        vm.warp(scheduledAt + delay - 1);
        vm.prank(address(zerogSafe()));
        vm.expectPartialRevert(TimelockController.TimelockUnexpectedOperationState.selector);
        controller.execute(aioVault, 0, data, bytes32(0), salt);
        assertEq(Ownable(aioVault).owner(), zerogTimelock(), "still the timelock's inside the delay");

        vm.warp(scheduledAt + delay);
        LibSafeFork.simulateNPlus1(
            vm,
            zerogSafe(),
            address(controller),
            abi.encodeCall(TimelockController.execute, (aioVault, 0, data, bytes32(0), salt))
        );
        assertTrue(controller.isOperationDone(operation), "executed");
        assertEq(Ownable(aioVault).owner(), nextOwner, "next owner");
        assertEq(address(IAuthorisable(aioVault).authorizer()), aioVault, "still its own authoriser");
        assertEq(IERC20(aioVault).totalSupply(), 0, "still unminted");
    }

    function testArtifactNamesTheBundleForItsSigners() external {
        harness().run();
        assertEq(
            vm.parseJsonString(vm.readFile(harness().callArtifactPath()), ".meta.name"),
            "ST0x: create tAIO on 0G, unmintable, through the 0.1.1 unified deployer"
        );
        assertEq(harness().callArtifactPath(), "out/20261223-create-zerog-aio-16661-zerog-root-line.json");
    }
}
