// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {OffchainAssetReceiptVaultConfigV2} from "rain-vats-0.2.30/src/abstract/OffchainAssetReceiptVault.sol";
import {ReceiptVaultConfigV2} from "rain-vats-0.2.30/src/abstract/ReceiptVault.sol";

import {
    ParityDeployerNonce,
    ParityTokenMismatch,
    ParityWrongChain
} from "../../script/CheckZerogEthereumDeployerParity.sol";
import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {IStoxUnifiedDeployerV1} from "../../src/interface/IStoxUnifiedDeployerV1.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {CheckZerogEthereumDeployerParityHarness} from "./CheckZerogEthereumDeployerParityHarness.sol";
import {ZerogRootLineFixture} from "./ZerogRootLineFixture.sol";

/// @title CheckZerogEthereumDeployerParityTest
/// @notice The parity check on 0G after the slot fill and Ethereum at a block with 67 tokens: in step it passes at
/// each rollout step, and it names the chain and the deployer when either chain is off its count.
contract CheckZerogEthereumDeployerParityTest is ZerogRootLineFixture {
    /// @notice A recent Ethereum block, its deployers at 67 tokens.
    uint256 internal constant ETHEREUM_BLOCK = 26586000;

    address internal constant VAULT_DEPLOYER =
        LibProdDeployV4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1;
    address internal constant WRAPPER_DEPLOYER = LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_0_1_1;

    uint256 internal sZerogFork;
    uint256 internal sEthereumFork;
    CheckZerogEthereumDeployerParityHarness internal sCheck;

    function setUp() public {
        sEthereumFork = vm.createFork(LibStoxDeployNetworks.ETHEREUM, ETHEREUM_BLOCK);
        forkZerogAtTheTokenRecord();
        landZerogLineThrough(LibStoxMigrations.FILL_ZEROG_TOKEN_SLOTS);
        sZerogFork = vm.activeFork();
        sCheck = newCheck(sZerogFork, sEthereumFork);
    }

    function newCheck(uint256 zerogFork, uint256 ethereumFork)
        internal
        returns (CheckZerogEthereumDeployerParityHarness)
    {
        CheckZerogEthereumDeployerParityHarness check =
            new CheckZerogEthereumDeployerParityHarness(zerogFork, ethereumFork);
        vm.makePersistent(address(check));
        return check;
    }

    /// @notice Creates on Ethereum as an outsider, for Ethereum's token-owner Safe.
    function createOnEthereum(string memory name, string memory symbol) internal {
        createOnEthereumFor(LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_ETHEREUM, name, symbol);
    }

    /// @notice The unified deployer is open: an outsider creates, naming any `admin` as the vault's owner.
    function createOnEthereumFor(address admin, string memory name, string memory symbol) internal {
        vm.selectFork(sEthereumFork);
        vm.prank(address(0xBEEF));
        IStoxUnifiedDeployerV1(LibProdDeployV4.STOX_UNIFIED_DEPLOYER_0_1_1)
            .newTokenAndWrapperVault(
                OffchainAssetReceiptVaultConfigV2({
                initialAdmin: admin,
                receiptVaultConfig: ReceiptVaultConfigV2({
                asset: address(0), name: name, symbol: symbol, receipt: address(0)
            })
            })
            );
    }

    function expectNonce(string memory network, address deployer, uint256 expected, uint256 actual) internal {
        vm.expectRevert(abi.encodeWithSelector(ParityDeployerNonce.selector, network, deployer, expected, actual));
    }

    function expectTokenMismatch(uint256 slot) internal {
        vm.expectRevert(
            abi.encodeWithSelector(
                ParityTokenMismatch.selector,
                LibStoxDeployNetworks.ETHEREUM,
                slot,
                vm.computeCreateAddress(VAULT_DEPLOYER, 3 + 2 * slot + 1)
            )
        );
    }

    function testInStepBeforeTheCreation() external {
        sCheck.checkBeforeCreation();
        expectNonce(LibStoxDeployNetworks.ZEROG, VAULT_DEPLOYER, 3 + 2 * 69, 3 + 2 * 67);
        sCheck.checkZerogCreated();
    }

    /// @notice One outside creation on Ethereum moves its next addresses, so the check refuses Ethereum's deployers.
    function testRefusesEthereumAheadByOneCreation() external {
        createOnEthereum("Outside", "OUT");
        expectNonce(LibStoxDeployNetworks.ETHEREUM, VAULT_DEPLOYER, 3 + 2 * 67, 3 + 2 * 68);
        sCheck.checkBeforeCreation();
    }

    /// @notice 0G without the slot fill sits at its 65 production tokens.
    function testRefusesZerogBeforeTheFill() external {
        vm.selectFork(sZerogFork);
        vm.setNonceUnsafe(VAULT_DEPLOYER, 3 + 2 * 65);
        vm.setNonceUnsafe(WRAPPER_DEPLOYER, 1 + 65);
        expectNonce(LibStoxDeployNetworks.ZEROG, VAULT_DEPLOYER, 3 + 2 * 67, 3 + 2 * 65);
        sCheck.checkBeforeCreation();
    }

    function testRefusesAZerogWrapperDeployerOutOfStep() external {
        vm.selectFork(sZerogFork);
        vm.setNonceUnsafe(WRAPPER_DEPLOYER, 1 + 68);
        expectNonce(LibStoxDeployNetworks.ZEROG, WRAPPER_DEPLOYER, 1 + 67, 1 + 68);
        sCheck.checkBeforeCreation();
    }

    /// @dev A refused check reverts across a fork switch, after which the forks are not reliable, so each test expects
    /// one refusal, last.
    function landTheTokensOnZerog() internal {
        vm.selectFork(sZerogFork);
        landZerogLineThrough(LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK);
    }

    /// @notice After 0G lands tANT and tZSTK, Ethereum's next two creations are theirs, and Ethereum has not made them.
    function testInStepAfterZerogCreates() external {
        landTheTokensOnZerog();
        sCheck.checkZerogCreated();
        expectNonce(LibStoxDeployNetworks.ETHEREUM, VAULT_DEPLOYER, 3 + 2 * 69, 3 + 2 * 67);
        sCheck.checkBothCreated();
    }

    function testRefusesTheCreationStepAfterZerogCreates() external {
        landTheTokensOnZerog();
        expectNonce(LibStoxDeployNetworks.ZEROG, VAULT_DEPLOYER, 3 + 2 * 67, 3 + 2 * 69);
        sCheck.checkBeforeCreation();
    }

    /// @notice After Ethereum also creates tANT and tZSTK, both chains stand at 69.
    function testInStepAfterBothCreate() external {
        landTheTokensOnZerog();
        createOnEthereum("Anthropic, PBC ST0x", "tANT");
        createOnEthereum("ZeroStack Corp. ST0x", "tZSTK");
        sCheck.checkBothCreated();
        expectNonce(LibStoxDeployNetworks.ETHEREUM, VAULT_DEPLOYER, 3 + 2 * 67, 3 + 2 * 69);
        sCheck.checkZerogCreated();
    }

    /// @notice Two other tokens bring Ethereum to 69 too, with the wrong tokens in the slots, which the check refuses.
    function testRefusesOtherTokensInEthereumsSlots() external {
        landTheTokensOnZerog();
        createOnEthereum("Outside one", "OUT1");
        createOnEthereum("Outside two", "OUT2");
        expectTokenMismatch(67);
        sCheck.checkBothCreated();
    }

    /// @notice The governance timelock owning Ethereum's tokens is the team's too.
    function testInStepWithEthereumsTokensOwnedByTheTimelock() external {
        landTheTokensOnZerog();
        address timelock = LibTimelockInvariants.timelockForChainId(LibSafeInvariants.ETHEREUM_CHAIN_ID);
        createOnEthereumFor(timelock, "Anthropic, PBC ST0x", "tANT");
        createOnEthereumFor(timelock, "ZeroStack Corp. ST0x", "tZSTK");
        sCheck.checkBothCreated();
    }

    /// @notice Anyone can create the right tokens in Ethereum's slots; one the team does not own is refused.
    function testRefusesEthereumsTokensOwnedByAnOutsider() external {
        landTheTokensOnZerog();
        createOnEthereumFor(address(0xBEEF), "Anthropic, PBC ST0x", "tANT");
        createOnEthereumFor(address(0xBEEF), "ZeroStack Corp. ST0x", "tZSTK");
        expectTokenMismatch(67);
        sCheck.checkBothCreated();
    }

    /// @notice The right symbol under another name is another token.
    function testRefusesAnotherNameWithTheSymbolOnEthereum() external {
        landTheTokensOnZerog();
        createOnEthereum("Outside one", "tANT");
        createOnEthereum("ZeroStack Corp. ST0x", "tZSTK");
        expectTokenMismatch(67);
        sCheck.checkBothCreated();
    }

    /// @notice The right name under another symbol is another token.
    function testRefusesAnotherSymbolWithTheNameOnEthereum() external {
        landTheTokensOnZerog();
        createOnEthereum("Anthropic, PBC ST0x", "tANTX");
        createOnEthereum("ZeroStack Corp. ST0x", "tZSTK");
        expectTokenMismatch(67);
        sCheck.checkBothCreated();
    }

    /// @notice tANT in the first slot does not excuse another token in the second.
    function testRefusesAnotherTokenInEthereumsSecondSlot() external {
        landTheTokensOnZerog();
        createOnEthereum("Anthropic, PBC ST0x", "tANT");
        createOnEthereum("Outside two", "OUT2");
        expectTokenMismatch(68);
        sCheck.checkBothCreated();
    }

    /// @notice tZSTK then tANT puts each at the other's address.
    function testRefusesTheTokensSwappedOnEthereum() external {
        landTheTokensOnZerog();
        createOnEthereum("ZeroStack Corp. ST0x", "tZSTK");
        createOnEthereum("Anthropic, PBC ST0x", "tANT");
        expectTokenMismatch(67);
        sCheck.checkBothCreated();
    }

    function testRefusesAnAliasOnAnotherChain() external {
        CheckZerogEthereumDeployerParityHarness check = newCheck(sEthereumFork, sEthereumFork);
        vm.expectRevert(
            abi.encodeWithSelector(
                ParityWrongChain.selector, LibStoxDeployNetworks.ZEROG, LibSafeInvariants.ETHEREUM_CHAIN_ID
            )
        );
        check.checkBeforeCreation();
    }
}
