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
import {OffchainAssetReceiptVaultConfigV2} from "rain-vats-0.2.30/src/abstract/OffchainAssetReceiptVault.sol";
import {ReceiptVaultConfigV2} from "rain-vats-0.2.30/src/abstract/ReceiptVault.sol";
import {
    IOffchainAssetReceiptVaultBeaconSetDeployerV1
} from "rain-vats-0.2.30/src/interface/deprecated/IOffchainAssetReceiptVaultBeaconSetDeployerV1.sol";
import {IReceiptV3} from "rain-vats-0.2.30/src/interface/IReceiptV3.sol";
import {IReceiptVaultV3} from "rain-vats-0.2.30/src/interface/IReceiptVaultV3.sol";

import {
    ZerogSlotCopy,
    ZerogSlotMismatch,
    ZerogSlotOccupied,
    ZerogSlotsOutOfStep,
    ZerogSlotsTaken
} from "../../script/20261207-fill-zerog-token-slots.s.sol";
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
import {TokenInstance} from "../../src/lib/LibTokenInvariants.sol";
import {IRecordScriptHooks} from "../lib/RootLineRecordScriptTest.sol";
import {FillZerogTokenSlotsHarness} from "./FillZerogTokenSlotsHarness.sol";
import {ZerogRootLineScriptTest} from "./ZerogRootLineScriptTest.sol";

/// @title FillZerogTokenSlotsZerogRootLineTest
/// @notice The fill on 0G, onto the authoriser initial admin binding of the walked line: the two probes, each copy's
/// creation and hand-off to the timelock, then the record, or the probes and the record once the copies landed. The
/// pre-flight refuses deployers out of step, an outside creation in or past the slots, an occupied slot, the timelock
/// off its state, unpinned deployers, an empty facet and beacons off the timelock or their implementation; a front-run
/// through any of the three deployers reverts the whole bundle; the post-state refuses each copy field off what the
/// bundle creates, and deployers past the copies.
contract FillZerogTokenSlotsZerogRootLineTest is ZerogRootLineScriptTest {
    address internal constant VAULT_DEPLOYER =
        LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1;
    address internal constant WRAPPER_DEPLOYER = LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1;

    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new FillZerogTokenSlotsHarness("zerog-root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.BIND_AUTHORISER_INITIAL_ADMIN;
    }

    function harness() internal view returns (FillZerogTokenSlotsHarness) {
        return FillZerogTokenSlotsHarness(address(sScript));
    }

    function callTx(address to, bytes memory data) internal pure returns (SafeTx memory) {
        return SafeTx({to: to, value: 0, data: data, operation: Enum.Operation.Call});
    }

    function createTx(ZerogSlotCopy memory copy) internal pure returns (SafeTx memory) {
        return callTx(
            LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1,
            abi.encodeCall(
                IStoxUnifiedDeployerV1.newTokenAndWrapperVault,
                (OffchainAssetReceiptVaultConfigV2({
                        initialAdmin: address(zerogSafe()),
                        receiptVaultConfig: ReceiptVaultConfigV2({
                            asset: address(0), name: copy.name, symbol: copy.symbol, receipt: address(0)
                        })
                    }))
            )
        );
    }

    function expectedZerogBundle() internal view override returns (SafeTx[] memory txs) {
        ZerogSlotCopy[] memory slotCopies = harness().callCopies();
        TokenInstance memory first = harness().callToken(65);
        TokenInstance memory second = harness().callToken(66);
        bytes memory probe = abi.encodeCall(ICloneableV2.initialize, (""));
        bytes memory handOff = abi.encodeCall(Ownable.transferOwnership, (zerogTimelock()));
        txs = new SafeTx[](7);
        txs[0] = callTx(first.receiptVault, probe);
        txs[1] = callTx(first.wrappedTokenVault, probe);
        txs[2] = createTx(slotCopies[0]);
        txs[3] = callTx(first.receiptVault, handOff);
        txs[4] = createTx(slotCopies[1]);
        txs[5] = callTx(second.receiptVault, handOff);
        txs[6] = LibStoxMigrations.recordTx(declared());
    }

    function executeAsSafe(SafeTx[] memory txs) external {
        LibSafeFork.executeBundle(vm, zerogSafe(), txs);
    }

    function vault(uint256 slot) internal view returns (address) {
        return harness().callToken(slot).receiptVault;
    }

    function assertPostStateRefuses(uint256 slot, string memory field) internal {
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotMismatch.selector, slot, field));
        sScript.callAssertPostState();
    }

    function testPreflightRefusesDeployersPastTheProductionTokens() external {
        vm.setNonceUnsafe(VAULT_DEPLOYER, 3 + 2 * 66);
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotsOutOfStep.selector, uint256(3 + 2 * 66), uint256(1 + 65)));
        sScript.callPreflight();
    }

    function testPreflightRefusesAWrapperDeployerOutOfStep() external {
        vm.setNonceUnsafe(WRAPPER_DEPLOYER, 1 + 66);
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotsOutOfStep.selector, uint256(3 + 2 * 65), uint256(1 + 66)));
        sScript.callPreflight();
    }

    function assertPreflightRefusesCodeAt(uint256 slot, address occupied) internal {
        uint256 clean = vm.snapshotState();
        vm.etch(occupied, hex"00");
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotOccupied.selector, slot, occupied));
        sScript.callPreflight();
        vm.revertToState(clean);
    }

    /// @notice Code at any of the six addresses the copies take is refused, at its slot.
    function testPreflightRefusesAnOccupiedSlot() external {
        for (uint256 slot = 65; slot <= 66; slot++) {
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

    /// @notice A creation that lands after the bundle is authored takes the first slot, so the vault probe, and the
    /// whole bundle, reverts, and the next pre-flight refuses the deployers.
    function testFrontRunAfterAuthoringRevertsTheWholeBundle() external {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        vm.prank(address(0xBEEF));
        IStoxUnifiedDeployerV1(LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1)
            .newTokenAndWrapperVault(
                OffchainAssetReceiptVaultConfigV2({
                initialAdmin: address(0xBEEF),
                receiptVaultConfig: ReceiptVaultConfigV2({
                asset: address(0), name: "Front-run", symbol: "FR", receipt: address(0)
            })
            })
            );
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GS013"));
        this.executeAsSafe(txs);
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotsTaken.selector, uint256(66)));
        sScript.callPreflight();
    }

    function createAsOutsider(string memory name) internal {
        vm.prank(address(0xBEEF));
        IStoxUnifiedDeployerV1(LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1)
            .newTokenAndWrapperVault(frontRunConfig(name));
    }

    /// @notice Copies already landed, without the record, leave the probes at the slot after them and the record to
    /// author, and it passes the post-state.
    function testFilledSlotsAuthorTheProbesAndTheRecord() external {
        executeBundlePrefix(sScript.callAuthorBundle().length - 1);
        sScript.callPreflight();
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 3, "probes and record");
        TokenInstance memory next = harness().callToken(67);
        bytes memory probe = abi.encodeCall(ICloneableV2.initialize, (""));
        assertCall(txs[0], callTx(next.receiptVault, probe));
        assertCall(txs[1], callTx(next.wrappedTokenVault, probe));
        assertCall(txs[2], LibStoxMigrations.recordTx(declared()));
        LibSafeFork.executeBundle(vm, zerogSafe(), txs);
        sScript.callAssertPostState();
    }

    /// @notice A creation after the copies' record is authored takes the probed slot, so the record reverts.
    function testFrontRunOnFilledSlotsRevertsTheRecord() external {
        executeBundlePrefix(sScript.callAuthorBundle().length - 1);
        SafeTx[] memory txs = sScript.callAuthorBundle();
        createAsOutsider("Later");
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GS013"));
        this.executeAsSafe(txs);
    }

    /// @notice An outside creation in the first slot loses its addresses, so the pre-flight and the authoring refuse.
    function testOutsideCreationInTheFirstSlotIsRefused() external {
        createAsOutsider("Outside");
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotsTaken.selector, uint256(66)));
        sScript.callPreflight();
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotsTaken.selector, uint256(66)));
        sScript.callAuthorBundle();
    }

    /// @notice Outside creations in both slots bring the deployers to the copies' count but are not the copies.
    function testOutsideCreationsInBothSlotsAreRefused() external {
        createAsOutsider("Outside one");
        createAsOutsider("Outside two");
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotMismatch.selector, uint256(65), "owner"));
        sScript.callPreflight();
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotMismatch.selector, uint256(65), "owner"));
        sScript.callAuthorBundle();
    }

    /// @notice A creation after the copies took a slot past them, so the pre-flight refuses.
    function testOutsideCreationAfterTheCopiesIsRefused() external {
        executeBundlePrefix(sScript.callAuthorBundle().length - 1);
        createAsOutsider("Later");
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotsTaken.selector, uint256(68)));
        sScript.callPreflight();
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotsTaken.selector, uint256(68)));
        sScript.callAuthorBundle();
    }

    /// @notice Landed copies are checked to the last: a renamed second copy is refused before the record is authored.
    function testFilledSlotsWithARenamedSecondCopyAreRefused() external {
        executeBundlePrefix(sScript.callAuthorBundle().length - 1);
        vm.mockCall(vault(66), abi.encodeCall(IERC20Metadata.name, ()), abi.encode("Another"));
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotMismatch.selector, uint256(66), "name"));
        sScript.callPreflight();
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotMismatch.selector, uint256(66), "name"));
        sScript.callAuthorBundle();
    }

    function testPreflightRefusesDeployersBelowTheProductionTokens() external {
        vm.setNonceUnsafe(VAULT_DEPLOYER, 3 + 2 * 64);
        vm.setNonceUnsafe(WRAPPER_DEPLOYER, 1 + 64);
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotsOutOfStep.selector, uint256(3 + 2 * 64), uint256(1 + 64)));
        sScript.callPreflight();
    }

    /// @notice A vault deployer half way through a token, a receipt without its vault, is refused.
    function testPreflightRefusesAVaultDeployerMidToken() external {
        vm.setNonceUnsafe(VAULT_DEPLOYER, 3 + 2 * 65 + 1);
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotsOutOfStep.selector, uint256(3 + 2 * 65 + 1), uint256(1 + 65)));
        sScript.callPreflight();
    }

    function assertCall(SafeTx memory entry, SafeTx memory expected) internal pure {
        assertEq(entry.to, expected.to, "to");
        assertEq(entry.value, expected.value, "value");
        assertEq(entry.data, expected.data, "data");
        assertEq(uint8(entry.operation), uint8(expected.operation), "operation");
    }

    function testPostStateRefusesACopyOnAnAuthoriser() external {
        executeBundle();
        vm.mockCall(
            vault(66),
            abi.encodeCall(IAuthorisable.authorizer, ()),
            abi.encode(LibAuthoriserInvariants.authoriserForChainId(block.chainid))
        );
        assertPostStateRefuses(66, "authoriser");
    }

    function testPostStateRefusesACopyOffTheTimelock() external {
        executeBundle();
        vm.mockCall(vault(65), abi.encodeCall(Ownable.owner, ()), abi.encode(address(zerogSafe())));
        assertPostStateRefuses(65, "owner");
    }

    function testPostStateRefusesARenamedCopy() external {
        executeBundle();
        vm.mockCall(vault(66), abi.encodeCall(IERC20Metadata.name, ()), abi.encode("Another"));
        assertPostStateRefuses(66, "name");
    }

    function testPostStateRefusesAMintedCopy() external {
        executeBundle();
        vm.mockCall(vault(65), abi.encodeCall(IERC20.totalSupply, ()), abi.encode(uint256(1)));
        assertPostStateRefuses(65, "vault supply");
    }

    function testPostStateRefusesAMintedWrapper() external {
        executeBundle();
        vm.mockCall(
            harness().callToken(66).wrappedTokenVault, abi.encodeCall(IERC20.totalSupply, ()), abi.encode(uint256(1))
        );
        assertPostStateRefuses(66, "wrapper supply");
    }

    /// @notice A creation after the copies moves the deployers past Ethereum's count, which the post-state refuses.
    function testPostStateRefusesDeployersPastTheCopies() external {
        executeBundle();
        vm.prank(address(0xBEEF));
        IStoxUnifiedDeployerV1(LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1)
            .newTokenAndWrapperVault(
                OffchainAssetReceiptVaultConfigV2({
                initialAdmin: address(0xBEEF),
                receiptVaultConfig: ReceiptVaultConfigV2({
                asset: address(0), name: "Later", symbol: "L", receipt: address(0)
            })
            })
            );
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotsOutOfStep.selector, uint256(3 + 2 * 68), uint256(1 + 68)));
        sScript.callAssertPostState();
    }

    function frontRunConfig(string memory name) internal pure returns (OffchainAssetReceiptVaultConfigV2 memory) {
        return OffchainAssetReceiptVaultConfigV2({
            initialAdmin: address(0xBEEF),
            receiptVaultConfig: ReceiptVaultConfigV2({asset: address(0), name: name, symbol: "FR", receipt: address(0)})
        });
    }

    /// @notice A receipt and vault created through the vault deployer alone take the first slot's vault address, so
    /// the vault probe, and the whole bundle, reverts.
    function testVaultDeployerFrontRunRevertsTheWholeBundle() external {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        vm.prank(address(0xBEEF));
        IOffchainAssetReceiptVaultBeaconSetDeployerV1(VAULT_DEPLOYER)
            .newOffchainAssetReceiptVault(frontRunConfig("Vault front-run"));
        assertEq(harness().callToken(65).wrappedTokenVault.code.length, 0, "first wrapper still empty");
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        this.callAsSafe(txs[0]);
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GS013"));
        this.executeAsSafe(txs);
    }

    /// @notice A wrapper created through the wrapper deployer alone takes the first slot's wrapper address and leaves
    /// its vault address empty: the vault probe passes, the wrapper probe refuses, and the whole bundle reverts.
    function testWrapperDeployerFrontRunRevertsTheWholeBundle() external {
        SafeTx[] memory txs = sScript.callAuthorBundle();
        vm.prank(address(0xBEEF));
        IStoxWrappedTokenVaultBeaconSetDeployerV1(WRAPPER_DEPLOYER).newStoxWrappedTokenVault(vault(0));
        assertEq(vault(65).code.length, 0, "first vault still empty");
        this.callAsSafe(txs[0]);
        vm.expectRevert(Initializable.InvalidInitialization.selector);
        this.callAsSafe(txs[1]);
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GS013"));
        this.executeAsSafe(txs);
    }

    function callAsSafe(SafeTx memory entry) external {
        LibSafeFork.simulateCall(vm, zerogSafe(), entry.to, entry.data);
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

    function testPostStateRefusesAReceiptOffItsProxy() external {
        executeBundle();
        vm.etch(harness().callToken(65).receipt, hex"00");
        assertPostStateRefuses(65, "receipt proxy");
    }

    function testPostStateRefusesAVaultOffItsProxy() external {
        executeBundle();
        vm.etch(vault(66), hex"00");
        assertPostStateRefuses(66, "vault proxy");
    }

    function testPostStateRefusesAWrapperOffItsProxy() external {
        executeBundle();
        vm.etch(harness().callToken(65).wrappedTokenVault, hex"00");
        assertPostStateRefuses(65, "wrapper proxy");
    }

    function testPostStateRefusesAVaultOnAnotherReceipt() external {
        executeBundle();
        vm.mockCall(vault(66), abi.encodeCall(IReceiptVaultV3.receipt, ()), abi.encode(address(0xBEEF)));
        assertPostStateRefuses(66, "vault receipt");
    }

    function testPostStateRefusesAReceiptManagedByAnother() external {
        executeBundle();
        vm.mockCall(
            harness().callToken(65).receipt, abi.encodeCall(IReceiptV3.manager, ()), abi.encode(address(0xBEEF))
        );
        assertPostStateRefuses(65, "receipt manager");
    }

    function testPostStateRefusesAWrapperOfAnotherAsset() external {
        executeBundle();
        vm.mockCall(
            harness().callToken(66).wrappedTokenVault, abi.encodeCall(IERC4626.asset, ()), abi.encode(address(0xBEEF))
        );
        assertPostStateRefuses(66, "wrapper asset");
    }

    function testPostStateRefusesAResymbolledCopy() external {
        executeBundle();
        vm.mockCall(vault(65), abi.encodeCall(IERC20Metadata.symbol, ()), abi.encode("x"));
        assertPostStateRefuses(65, "symbol");
    }

    function testPostStateRefusesARenamedWrapper() external {
        executeBundle();
        vm.mockCall(harness().callToken(66).wrappedTokenVault, abi.encodeCall(IERC20Metadata.name, ()), abi.encode("x"));
        assertPostStateRefuses(66, "wrapper name");
    }

    function testPostStateRefusesAResymbolledWrapper() external {
        executeBundle();
        vm.mockCall(
            harness().callToken(65).wrappedTokenVault, abi.encodeCall(IERC20Metadata.symbol, ()), abi.encode("x")
        );
        assertPostStateRefuses(65, "wrapper symbol");
    }

    function testPostStateRefusesAResymbolledReceipt() external {
        executeBundle();
        vm.mockCall(harness().callToken(66).receipt, abi.encodeCall(IReceiptV3.symbol, ()), abi.encode("x"));
        assertPostStateRefuses(66, "receipt symbol");
    }

    function testArtifactNamesTheBundleForItsSigners() external {
        harness().run();
        assertEq(
            vm.parseJsonString(vm.readFile(harness().callArtifactPath()), ".meta.name"),
            "ST0x: create the 66th and 67th 0G tokens as zero-supply tSALT copies through the 0.1.1 unified deployer"
        );
        assertEq(harness().callArtifactPath(), "out/20261207-fill-zerog-token-slots-16661-zerog-root-line.json");
    }
}
