// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {IERC165} from "@openzeppelin-contracts-5.7.0/utils/introspection/IERC165.sol";
import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {
    OFFCHAIN_ASSET_RECEIPT_VAULT_STORAGE_LOCATION,
    OffchainAssetReceiptVault,
    OffchainAssetReceiptVaultConfigV2
} from "rain-vats-0.2.42/src/abstract/OffchainAssetReceiptVault.sol";
import {ReceiptVaultConfigV2} from "rain-vats-0.2.42/src/abstract/ReceiptVault.sol";
import {IAuthorizeV1} from "rain-vats-0.2.42/src/interface/IAuthorizeV1.sol";

import {
    ParityDeployerNonce,
    ParityTokenMismatch,
    ParityWrongChain
} from "../../script/CheckZerogEthereumDeployerParity.sol";
import {zerogAioToken} from "../../script/20261223-create-zerog-aio.s.sol";
import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {IStoxUnifiedDeployerV1} from "../../src/interface/IStoxUnifiedDeployerV1.sol";
import {LibAuthoriserInvariants} from "../../src/lib/LibAuthoriserInvariants.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {PermissiveAuthorizer} from "../src/concrete/PermissiveAuthorizer.sol";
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
        createFor(admin, name, symbol);
    }

    /// @notice An outsider creates on the selected fork, naming `admin` as the vault's owner.
    function createFor(address admin, string memory name, string memory symbol) internal {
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
        expectTokenMismatchOn(LibStoxDeployNetworks.ETHEREUM, slot);
    }

    function expectTokenMismatchOn(string memory network, uint256 slot) internal {
        vm.expectRevert(abi.encodeWithSelector(ParityTokenMismatch.selector, network, slot, vaultAt(slot)));
    }

    /// @notice The vault at creation index `slot`, at the same address on both chains.
    function vaultAt(uint256 slot) internal pure returns (address) {
        return vm.computeCreateAddress(VAULT_DEPLOYER, 3 + 2 * slot + 1);
    }

    /// @notice An outsider creates `name` and `symbol` at creation index `slot` on Ethereum as its own admin and points
    /// the vault at an authoriser that permits everything.
    function createOnOutsidersAuthoriser(uint256 slot, string memory name, string memory symbol)
        internal
        returns (OffchainAssetReceiptVault vault)
    {
        createOnEthereumFor(address(0xBEEF), name, symbol);
        vault = OffchainAssetReceiptVault(payable(vaultAt(slot)));
        PermissiveAuthorizer authoriser = new PermissiveAuthorizer();
        vm.mockCall(
            address(authoriser),
            abi.encodeCall(IERC165.supportsInterface, (type(IAuthorizeV1).interfaceId)),
            abi.encode(true)
        );
        // The vault takes only an authoriser with an admin over its corporate-action roles.
        vm.mockCall(
            address(authoriser),
            abi.encodeWithSelector(IAccessControl.getRoleAdmin.selector),
            abi.encode(keccak256("admin"))
        );
        vm.prank(address(0xBEEF));
        vault.setAuthorizer(authoriser);
    }

    /// @notice The outsider gives its vault to Ethereum's governance timelock.
    function giveToTheTimelock(OffchainAssetReceiptVault vault) internal {
        vm.prank(address(0xBEEF));
        Ownable(address(vault))
            .transferOwnership(LibTimelockInvariants.timelockForChainId(LibSafeInvariants.ETHEREUM_CHAIN_ID));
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

    /// @notice tAIO, created on 0G alone after tANT and tZSTK, leaves Ethereum's next two creations theirs.
    function testInStepAfterZerogAlsoCreatesTaio() external {
        vm.selectFork(sZerogFork);
        landZerogLineThrough(LibStoxMigrations.CREATE_ZEROG_AIO);
        sCheck.checkZerogCreated();
        createOnEthereum("Anthropic, PBC ST0x", "tANT");
        createOnEthereum("ZeroStack Corp. ST0x", "tZSTK");
        sCheck.checkBothCreated();
        expectNonce(LibStoxDeployNetworks.ZEROG, VAULT_DEPLOYER, 3 + 2 * 67, 3 + 2 * 70);
        sCheck.checkBeforeCreation();
    }

    /// @notice A creation in tAIO's slot without tAIO's record moves 0G past tZSTK, which the check refuses.
    function testRefusesAZerogCreationInTheTaioSlotWithoutTheRecord() external {
        landTheTokensOnZerog();
        createFor(address(0xBEEF), "Outside", "OUT");
        expectNonce(LibStoxDeployNetworks.ZEROG, VAULT_DEPLOYER, 3 + 2 * 69, 3 + 2 * 70);
        sCheck.checkZerogCreated();
    }

    /// @notice After 0G lands tANT and tZSTK, creates `name` and `symbol` in tAIO's slot, writes tAIO's record over
    /// it, and expects the check to refuse the slot.
    function expectTaioSlotRefused(string memory name, string memory symbol) internal {
        landTheTokensOnZerog();
        createFor(LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_ZEROG, name, symbol);
        LibTestRootLine.write(
            vm,
            LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_ZEROG,
            LibStoxMigrations.CREATE_ZEROG_AIO,
            LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK
        );
        expectTokenMismatchOn(LibStoxDeployNetworks.ZEROG, 69);
        sCheck.checkZerogCreated();
    }

    /// @notice tAIO's record over another token in tAIO's slot does not make that token tAIO, which the check refuses.
    function testRefusesAnotherTokenInTheTaioSlotUnderTheRecord() external {
        expectTaioSlotRefused("Outside", "OUT");
    }

    function testRefusesTaiosNameWithAnotherSymbolInTheTaioSlot() external {
        expectTaioSlotRefused(zerogAioToken().name, "OUT");
    }

    function testRefusesTaiosSymbolWithAnotherNameInTheTaioSlot() external {
        expectTaioSlotRefused("Outside", zerogAioToken().symbol);
    }

    /// @notice tAIO's record on Ethereum does not move Ethereum's count: it still stands at 69 after tANT and tZSTK.
    function testInStepWithTheTaioRecordOnEthereum() external {
        landTheTokensOnZerog();
        vm.selectFork(sEthereumFork);
        LibTestRootLine.write(
            vm,
            LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_ETHEREUM,
            LibStoxMigrations.CREATE_ZEROG_AIO,
            LibStoxMigrations.head()
        );
        createOnEthereum("Anthropic, PBC ST0x", "tANT");
        createOnEthereum("ZeroStack Corp. ST0x", "tZSTK");
        sCheck.checkBothCreated();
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

    /// @notice An outsider's tANT, on the outsider's own authoriser, is not the team's once given to the timelock: the
    /// outsider can still mint through its authoriser.
    function testRefusesAnOutsidersTokenOnItsOwnAuthoriserGivenToTheTimelock() external {
        landTheTokensOnZerog();
        OffchainAssetReceiptVault vault = createOnOutsidersAuthoriser(67, "Anthropic, PBC ST0x", "tANT");
        giveToTheTimelock(vault);
        createOnEthereum("ZeroStack Corp. ST0x", "tZSTK");
        expectTokenMismatch(67);
        sCheck.checkBothCreated();
    }

    /// @notice An outsider's tANT minted through its own authoriser, then back on itself and given to the timelock,
    /// has the team's owner and authoriser but a supply nobody on the team minted. The vault takes only an authoriser
    /// with corporate-action admins, which it is not, so the test writes the slot: the check refuses the state anyway.
    function testRefusesAnOutsidersMintedTokenGivenToTheTimelockAsItsOwnAuthoriser() external {
        landTheTokensOnZerog();
        OffchainAssetReceiptVault vault = createOnOutsidersAuthoriser(67, "Anthropic, PBC ST0x", "tANT");
        vm.startPrank(address(0xBEEF));
        vault.certify(block.timestamp + 1 days, false, "");
        vault.mint(1e18, address(0xBEEF), 0, "");
        vm.stopPrank();
        vm.store(
            address(vault), OFFCHAIN_ASSET_RECEIPT_VAULT_STORAGE_LOCATION, bytes32(uint256(uint160(address(vault))))
        );
        assertEq(vault.totalSupply(), 1e18, "outsider minted");
        assertEq(address(vault.authorizer()), address(vault), "back on itself");
        giveToTheTimelock(vault);
        createOnEthereum("ZeroStack Corp. ST0x", "tZSTK");
        expectTokenMismatch(67);
        sCheck.checkBothCreated();
    }

    /// @notice An outsider moves its vault from its own authoriser to the chain's and gives it to the timelock.
    function moveToTheChainsAuthoriserAndGiveToTheTimelock(OffchainAssetReceiptVault vault) internal {
        vm.prank(address(0xBEEF));
        vault.setAuthorizer(
            IAuthorizeV1(LibAuthoriserInvariants.authoriserForChainId(LibSafeInvariants.ETHEREUM_CHAIN_ID))
        );
        giveToTheTimelock(vault);
    }

    /// @notice An outsider's tANT minted through its own authoriser, then moved to the chain's authoriser and given to
    /// the timelock, has the team's owner and authoriser but a supply nobody on the team minted.
    function testRefusesAnOutsidersMintedTokenMovedToTheChainsAuthoriser() external {
        landTheTokensOnZerog();
        OffchainAssetReceiptVault vault = createOnOutsidersAuthoriser(67, "Anthropic, PBC ST0x", "tANT");
        vm.startPrank(address(0xBEEF));
        vault.certify(block.timestamp + 1 days, false, "");
        vault.mint(1e18, address(0xBEEF), 0, "");
        vm.stopPrank();
        moveToTheChainsAuthoriserAndGiveToTheTimelock(vault);
        createOnEthereum("ZeroStack Corp. ST0x", "tZSTK");
        expectTokenMismatch(67);
        sCheck.checkBothCreated();
    }

    /// @notice The same with the whole supply burned again: the receipt ids it minted still show the vault minted.
    function testRefusesAnOutsidersBurnedTokenMovedToTheChainsAuthoriser() external {
        landTheTokensOnZerog();
        OffchainAssetReceiptVault vault = createOnOutsidersAuthoriser(67, "Anthropic, PBC ST0x", "tANT");
        vm.startPrank(address(0xBEEF));
        vault.certify(block.timestamp + 1 days, false, "");
        vault.mint(1e18, address(0xBEEF), 0, "");
        vault.redeem(1e18, address(0xBEEF), address(0xBEEF), vault.highwaterId(), "");
        vm.stopPrank();
        assertEq(vault.totalSupply(), 0, "all burned");
        assertEq(vault.highwaterId(), 1, "one receipt id minted");
        moveToTheChainsAuthoriserAndGiveToTheTimelock(vault);
        createOnEthereum("ZeroStack Corp. ST0x", "tZSTK");
        expectTokenMismatch(67);
        sCheck.checkBothCreated();
    }

    /// @notice A token the team points at the chain's authoriser before the first mint is still the team's.
    function testInStepWithEthereumsUnmintedTokenOnTheChainsAuthoriser() external {
        landTheTokensOnZerog();
        address timelock = LibTimelockInvariants.timelockForChainId(LibSafeInvariants.ETHEREUM_CHAIN_ID);
        createOnEthereumFor(timelock, "Anthropic, PBC ST0x", "tANT");
        createOnEthereumFor(timelock, "ZeroStack Corp. ST0x", "tZSTK");
        OffchainAssetReceiptVault vault = OffchainAssetReceiptVault(payable(vaultAt(67)));
        address authoriser = LibAuthoriserInvariants.authoriserForChainId(LibSafeInvariants.ETHEREUM_CHAIN_ID);
        vm.prank(timelock);
        vault.setAuthorizer(IAuthorizeV1(authoriser));
        assertEq(address(vault.authorizer()), authoriser, "on the chain's authoriser");
        sCheck.checkBothCreated();
    }

    /// @notice tANT and tZSTK created on 0G by anyone but the bundle, which records with the creation, are not the
    /// team's, even unminted, each its own authoriser and owned by the timelock.
    function testRefusesZerogTokensCreatedWithoutTheRecord() external {
        vm.selectFork(sZerogFork);
        address timelock = LibTimelockInvariants.timelockForChainId(LibSafeInvariants.ZEROG_CHAIN_ID);
        createFor(timelock, "Anthropic, PBC ST0x", "tANT");
        createFor(timelock, "ZeroStack Corp. ST0x", "tZSTK");
        expectTokenMismatchOn(LibStoxDeployNetworks.ZEROG, 67);
        sCheck.checkZerogCreated();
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
