// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Ownable} from "@openzeppelin-contracts-5.7.0/access/Ownable.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {SafeTx} from "rain-deploy-0.1.50/src/lib/LibSafeTx.sol";

import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibTokenInvariants, ReceiptVaultOwnerMismatch, TokenInstance} from "../../src/lib/LibTokenInvariants.sol";
import {IRecordScriptHooks} from "../lib/RootLineRecordScriptTest.sol";
import {HandSafeOwnedBaseVaultsToTimelockHarness} from "./HandSafeOwnedBaseVaultsToTimelockHarness.sol";
import {ZerogRootLineScriptTest} from "./ZerogRootLineScriptTest.sol";

/// @title HandSafeOwnedBaseVaultsToTimelockZerogRootLineTest
/// @notice The hand-over on 0G, onto the orchestrator admin move's record: every vault in 0G's token table is on the
/// timelock, so the bundle is the record alone; a vault moved onto the Safe is transferred back before the record.
contract HandSafeOwnedBaseVaultsToTimelockZerogRootLineTest is ZerogRootLineScriptTest {
    function newScript() internal override returns (IRecordScriptHooks) {
        return IRecordScriptHooks(address(new HandSafeOwnedBaseVaultsToTimelockHarness("zerog-root-line")));
    }

    function declaredId() internal pure override returns (bytes32) {
        return LibStoxMigrations.HAND_SAFE_OWNED_BASE_VAULTS_TO_TIMELOCK;
    }

    function declaredOnto() internal pure override returns (bytes32) {
        return LibStoxMigrations.ORCHESTRATOR_ADMIN_TO_TIMELOCK;
    }

    function testZerogHandsNothingOver() external {
        assertEq(
            HandSafeOwnedBaseVaultsToTimelockHarness(address(sScript)).callVaultsOnSafe().length,
            0,
            "nothing on the Safe"
        );
        executeBundle();
        LibTokenInvariants.assertUniformOwnership(LibTokenInvariants.productionTokensZerog(), zerogTimelock());
        sScript.callAssertPostState();
    }

    function testZerogHandsAVaultOnTheSafeToTheTimelock(uint256 index) external {
        TokenInstance[] memory tokens = LibTokenInvariants.productionTokensZerog();
        address vault = tokens[bound(index, 0, tokens.length - 1)].receiptVault;
        vm.prank(zerogTimelock());
        Ownable(vault).transferOwnership(address(zerogSafe()));

        sScript.callPreflight();
        SafeTx[] memory txs = sScript.callAuthorBundle();
        assertEq(txs.length, 2, "the transfer then the record");
        assertEq(txs[0].to, vault, "transfer target");
        assertEq(txs[0].value, 0, "transfer value");
        assertEq(txs[0].data, abi.encodeCall(Ownable.transferOwnership, (zerogTimelock())), "transfer calldata");
        assertEq(uint8(txs[0].operation), uint8(Enum.Operation.Call), "transfer operation");
        assertEq(txs[1].data, LibStoxMigrations.recordTx(declared()).data, "record calldata");

        executeBundle();
        sScript.callAssertPostState();
        assertEq(Ownable(vault).owner(), zerogTimelock(), "vault on the timelock");
    }

    function testZerogPostStateRefusesAVaultOffTheTimelock() external {
        executeBundle();
        address vault = LibTokenInvariants.productionTokensZerog()[0].receiptVault;
        vm.prank(zerogTimelock());
        Ownable(vault).transferOwnership(address(zerogSafe()));
        vm.expectRevert(
            abi.encodeWithSelector(ReceiptVaultOwnerMismatch.selector, vault, zerogTimelock(), address(zerogSafe()))
        );
        sScript.callAssertPostState();
    }
}
