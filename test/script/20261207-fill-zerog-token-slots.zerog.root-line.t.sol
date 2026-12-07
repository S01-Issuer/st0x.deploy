// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IERC20} from "@openzeppelin-contracts-5.7.0/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibSafeFork} from "rain-deploy-0.1.47/src/lib/LibSafeFork.sol";
import {SafeTx} from "rain-deploy-0.1.47/src/lib/LibSafeTx.sol";
import {ICloneableV2} from "rain-factory-0.2.26/src/interface/ICloneableV2.sol";
import {OffchainAssetReceiptVaultConfigV2} from "rain-vats-0.2.30/src/abstract/OffchainAssetReceiptVault.sol";
import {ReceiptVaultConfigV2} from "rain-vats-0.2.30/src/abstract/ReceiptVault.sol";

import {
    ZerogSlotCopy,
    ZerogSlotMismatch,
    ZerogSlotOccupied,
    ZerogSlotsOutOfStep
} from "../../script/20261207-fill-zerog-token-slots.s.sol";
import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {IAuthorisable} from "../../src/interface/IAuthorisable.sol";
import {IStoxUnifiedDeployerV1} from "../../src/interface/IStoxUnifiedDeployerV1.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {TokenInstance} from "../../src/lib/LibTokenInvariants.sol";
import {IRecordScriptHooks} from "../lib/RootLineRecordScriptTest.sol";
import {FillZerogTokenSlotsHarness} from "./FillZerogTokenSlotsHarness.sol";
import {ZerogRootLineScriptTest} from "./ZerogRootLineScriptTest.sol";

/// @title FillZerogTokenSlotsZerogRootLineTest
/// @notice The fill on 0G, onto the authoriser initial admin binding of the walked line: the two probes, each copy's
/// creation and hand-off to the timelock, then the record. The pre-flight refuses deployers off the 65th creation and
/// an occupied slot; the post-state refuses a copy off its own authoriser, off the timelock, renamed or minted, and
/// deployers past the copies.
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

    function testPreflightRefusesAnOccupiedSlot() external {
        address wrapper = harness().callToken(66).wrappedTokenVault;
        vm.etch(wrapper, hex"00");
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotOccupied.selector, uint256(66), wrapper));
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
        vm.expectRevert(abi.encodeWithSelector(ZerogSlotsOutOfStep.selector, uint256(3 + 2 * 66), uint256(1 + 66)));
        sScript.callPreflight();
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
}
