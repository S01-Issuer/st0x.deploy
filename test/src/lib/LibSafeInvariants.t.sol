// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {LibSafe} from "rain-deploy-0.1.62/src/lib/LibSafe.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxDeployNetworks} from "../../../src/lib/LibStoxDeployNetworks.sol";
import {LibLocalProdState} from "../../lib/LibLocalProdState.sol";
import {LibTestSafeOwnerRoster} from "../../lib/LibTestSafeOwnerRoster.sol";

/// @title LibSafeInvariantsTest
/// @notice The ST0x token-owner Safe's pins: every factory-derived pin equals
/// the derivation from the pinned initializer, and the chain-id lookup
/// resolves Base and Ethereum to their own pins.
contract LibSafeInvariantsTest is Test {
    /// @notice Every factory-derived chain's Safe pin equals the derivation
    /// from the pinned initializer, and Base's (created differently) does not.
    /// Fork-free: a mistyped pin fails here, not as a "Safe not yet created"
    /// red in the chain's parity test.
    function testTokenOwnerSafePinsMatchDerivation() external pure {
        address derived = LibSafeInvariants.expectedTokenOwnerSafeAddress();
        assertEq(LibSafeInvariants.safeForChainId(LibSafeInvariants.ETHEREUM_CHAIN_ID), derived, "ethereum");
        assertEq(LibSafeInvariants.safeForChainId(LibSafeInvariants.HYPEREVM_CHAIN_ID), derived, "hyperevm");
        assertEq(LibSafeInvariants.safeForChainId(LibSafeInvariants.ROBINHOOD_CHAIN_ID), derived, "robinhood");
        assertEq(LibSafeInvariants.safeForChainId(LibSafeInvariants.BSC_CHAIN_ID), derived, "bsc");
        assertEq(LibSafeInvariants.safeForChainId(LibSafeInvariants.ZEROG_CHAIN_ID), derived, "zerog");
        assertNotEq(LibSafeInvariants.safeForChainId(LibSafeInvariants.BASE_CHAIN_ID), derived, "base");
    }

    function testSafeForChainIdResolvesBaseAndEthereumPins() external pure {
        assertEq(
            LibSafeInvariants.safeForChainId(LibSafeInvariants.BASE_CHAIN_ID),
            LibSafeInvariants.STOX_TOKEN_OWNER_SAFE,
            "base"
        );
        assertEq(
            LibSafeInvariants.safeForChainId(LibSafeInvariants.ETHEREUM_CHAIN_ID),
            LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_ETHEREUM,
            "ethereum"
        );
    }

    /// @notice The pinned roster is the five confirmed owners, none of the three retired creation owners, at
    /// threshold 3.
    function testExpectedOwnersAreTheConfirmedFive() external pure {
        address[] memory owners = LibSafeInvariants.expectedOwners();
        assertEq(owners.length, 5, "count");
        assertEq(owners[0], 0x90ce917cC920C1d8BedFc5a78aE6518c99336f17, "owner 0");
        assertEq(owners[1], 0xAAC066bf8999a234Ecf9c88C2D696055F8A7448E, "owner 1");
        assertEq(owners[2], 0x4746095B1Ea1A84446d34448f44e74D3d51f92F2, "owner 2");
        assertEq(owners[3], 0xAB92b327c97A6E7461cBd76E2a789E5e106FF87e, "owner 3");
        assertEq(owners[4], 0x5CCd3cE683b66ff271DDB8915fF528b8fcFa23c2, "owner 4");
        assertEq(LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_THRESHOLD, 3, "threshold");
    }

    /// @notice Every chain's Safe built at its pin in the policy passes the
    /// policy assertion.
    function testTokenOwnerSafePolicyHoldsOnEveryChain() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshot = vm.snapshotState();
            Safe safe = LibLocalProdState.safe(vm, chainIds[i], LibSafeInvariants.expectedOwners());
            LibSafeInvariants.assertTokenOwnerSafePolicy(safe);
            vm.revertToState(snapshot);
        }
    }

    /// @notice The owner check is a set check: a Safe listing the owners as
    /// Ethereum's does, the added owners ahead of the creation order, rather
    /// than in `expectedOwners()` order still passes.
    function testTokenOwnerSafePolicyAcceptsCreationOwnerOrder() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshot = vm.snapshotState();
            Safe safe = LibLocalProdState.safe(vm, chainIds[i], LibTestSafeOwnerRoster.pinnedOwnersInCreationOrder());
            assertNotEq(safe.getOwners()[2], LibSafeInvariants.expectedOwners()[2], "owner order differs");
            LibSafeInvariants.assertTokenOwnerSafePolicy(safe);
            vm.revertToState(snapshot);
        }
    }

    /// @notice A Safe still holding the eight owners it held before the
    /// removal is refused on the owner count on every chain.
    function testTokenOwnerSafePolicyRefusesTheEightOwnersBeforeTheRemoval() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshot = vm.snapshotState();
            Safe safe = LibLocalProdState.safe(vm, chainIds[i], LibTestSafeOwnerRoster.eightOwnersBeforeTheRemoval());
            vm.expectRevert(
                abi.encodeWithSelector(LibSafe.SafeOwnerCountMismatch.selector, address(safe), uint256(5), uint256(8))
            );
            this.assertPolicy(safe);
            vm.revertToState(snapshot);
        }
    }

    /// @notice A Safe still holding only the six creation owners is refused on
    /// the owner count.
    function testTokenOwnerSafePolicyRefusesTheCreationOwnersAlone() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshot = vm.snapshotState();
            Safe safe = LibLocalProdState.safe(vm, chainIds[i], LibSafeInvariants.tokenOwnerSafeCreationOwners());
            vm.expectRevert(
                abi.encodeWithSelector(LibSafe.SafeOwnerCountMismatch.selector, address(safe), uint256(5), uint256(6))
            );
            this.assertPolicy(safe);
            vm.revertToState(snapshot);
        }
    }

    /// @notice A Safe holding four pinned owners and a retired one in place
    /// of the fifth is refused on the retired owner.
    function testTokenOwnerSafePolicyRefusesARetiredOwnerInPlaceOfAPinnedOne() external {
        address retired = LibSafeInvariants.STOX_TOKEN_OWNER_SAFE_OWNER_2;
        address[] memory owners = LibSafeInvariants.expectedOwners();
        owners[4] = retired;
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshot = vm.snapshotState();
            Safe safe = LibLocalProdState.safe(vm, chainIds[i], owners);
            vm.expectRevert(abi.encodeWithSelector(LibSafe.SafeUnexpectedOwner.selector, address(safe), retired));
            this.assertPolicy(safe);
            vm.revertToState(snapshot);
        }
    }

    /// @notice A Safe holding four pinned owners and an unknown fifth is
    /// refused on the unknown owner.
    function testTokenOwnerSafePolicyRefusesAnUnknownFifthOwner() external {
        address unknown = makeAddr("unknown owner");
        address[] memory owners = LibSafeInvariants.expectedOwners();
        owners[4] = unknown;
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshot = vm.snapshotState();
            Safe safe = LibLocalProdState.safe(vm, chainIds[i], owners);
            vm.expectRevert(abi.encodeWithSelector(LibSafe.SafeUnexpectedOwner.selector, address(safe), unknown));
            this.assertPolicy(safe);
            vm.revertToState(snapshot);
        }
    }

    /// @notice A Safe holding the five pinned owners and a sixth is refused
    /// on the owner count.
    function testTokenOwnerSafePolicyRefusesASixthOwner() external {
        address unknown = makeAddr("unknown owner");
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshot = vm.snapshotState();
            Safe safe = LibLocalProdState.safe(vm, chainIds[i], withOwner(LibSafeInvariants.expectedOwners(), unknown));
            vm.expectRevert(
                abi.encodeWithSelector(LibSafe.SafeOwnerCountMismatch.selector, address(safe), uint256(5), uint256(6))
            );
            this.assertPolicy(safe);
            vm.revertToState(snapshot);
        }
    }

    /// @dev `owners` with `owner` appended.
    function withOwner(address[] memory owners, address owner) internal pure returns (address[] memory extended) {
        extended = new address[](owners.length + 1);
        for (uint256 i = 0; i < owners.length; i++) {
            extended[i] = owners[i];
        }
        extended[owners.length] = owner;
    }

    /// @dev External so a test can expect the policy assertion to revert.
    function assertPolicy(Safe safe) external view {
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe);
    }

    /// @notice On every chain the active-chain entry point asserts that
    /// chain's Safe and returns its pin.
    function testActiveChainTokenOwnerSafeReturnsTheChainPin() external {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            uint256 snapshot = vm.snapshotState();
            vm.chainId(chainIds[i]);
            LibLocalProdState.safe(vm, chainIds[i], LibSafeInvariants.expectedOwners());
            assertEq(
                LibSafeInvariants.assertActiveChainTokenOwnerSafe(block.chainid),
                LibSafeInvariants.safeForChainId(chainIds[i])
            );
            vm.revertToState(snapshot);
        }
    }

    /// @notice The 0G chain id is the one the `rain-deploy` catalogue gives
    /// the `zerog` network, under both this repo's name and `rain-deploy`'s.
    function testZerogChainIdIsTheCatalogueChainId() external pure {
        string[] memory names = new string[](2);
        names[0] = LibStoxDeployNetworks.ZEROG;
        names[1] = LibRainDeploy.ZEROG;
        SupportedNetwork[] memory configs = LibRainDeploy.declaredNetworkConfigs(names);
        assertEq(configs[0].chainId, LibSafeInvariants.ZEROG_CHAIN_ID, "st0x name");
        assertEq(configs[1].chainId, LibSafeInvariants.ZEROG_CHAIN_ID, "rain-deploy name");
    }
}
