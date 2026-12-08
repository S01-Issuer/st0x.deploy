// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {IERC4626} from "@openzeppelin-contracts-5.7.0/interfaces/IERC4626.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.47/src/lib/LibSafeTx.sol";
import {OffchainAssetReceiptVault} from "rain-vats-0.2.30/src/abstract/OffchainAssetReceiptVault.sol";
import {Unauthorized} from "rain-vats-0.2.30/src/interface/IAuthorizeV1.sol";

import {ZerogOrchestratorRolesFixture} from "./ZerogOrchestratorRolesFixture.sol";

/// @title ZerogUnmintableTokenFixture
/// @notice Lands a 0G token bundle as the signers will, and checks that nobody can mint a token left on its own
/// authoriser.
abstract contract ZerogUnmintableTokenFixture is ZerogOrchestratorRolesFixture {
    /// @notice The per-transaction gas cap the token bundles stay under (EIP-7825).
    uint256 internal constant TX_GAS_CAP = 16_777_216;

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
        OffchainAssetReceiptVault(payable(vault)).deposit(1e18, caller, 0, "");
        vm.prank(caller);
        vm.expectPartialRevert(Unauthorized.selector);
        OffchainAssetReceiptVault(payable(vault)).mint(1e18, caller, 0, "");
        vm.prank(caller);
        vm.expectPartialRevert(Unauthorized.selector);
        IERC4626(wrapper).deposit(0, caller);
    }
}
