// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {Enum} from "safe-global-safe-smart-account-1.4.1-3/contracts/common/Enum.sol";
import {LibSafe} from "rain-deploy-0.1.62/src/lib/LibSafe.sol";
import {LibSafeTx, SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";
import {LibSafeTxBuilderJson} from "rain-deploy-0.1.62/src/lib/LibSafeTxBuilderJson.sol";

import {
    ProposalMismatch,
    ProposalOverDataLimit,
    ProposalOverGasBudget,
    SafeProposer
} from "../../script/SafeProposer.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../../src/lib/LibStoxMigrations.sol";
import {LibLocalProdState} from "../lib/LibLocalProdState.sol";
import {LibTestRootLine} from "../lib/LibTestRootLine.sol";
import {SafeProposerHarness} from "./SafeProposerHarness.sol";

/// @title SafeProposerTest
/// @notice `SafeProposer` takes an input that no script of this repo authored, holding only the fields the header of
/// `script/propose-pending-bundles.sh` requires, and refuses one over the chain's gas or data limit.
contract SafeProposerTest is Test {
    string internal constant ROOT = "out/test-safe-proposer/";

    /// A chain with a local token-owner Safe and registry.
    function prepareChain(uint256 chainId) internal returns (Safe chainSafe) {
        vm.chainId(chainId);
        chainSafe = LibLocalProdState.safe(vm, chainId, LibSafeInvariants.expectedOwners());
        vm.etch(LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY, LibSafe.SAFE_V1_4_1_MULTI_SEND_CALL_ONLY_RUNTIME_CODE);
        LibTestRootLine.etchRegistry(vm);
        LibTestRootLine.approve(vm, address(chainSafe));
    }

    /// Two calls to the Safe, the first carrying `length` bytes of data.
    function calls(Safe chainSafe, uint256 length) internal pure returns (SafeTx[] memory txs) {
        txs = new SafeTx[](2);
        txs[0] = SafeTx({to: address(chainSafe), value: 0, data: new bytes(length), operation: Enum.Operation.Call});
        txs[1] = SafeTx({to: address(chainSafe), value: 0, data: hex"1234", operation: Enum.Operation.Call});
    }

    /// Writes an input on an empty queue whose transaction `k` is `calls(chainSafe, lengths[k])` with the estimate
    /// `gas[k]`.
    function write(string memory name, Safe chainSafe, uint256[] memory lengths, uint256[] memory gas)
        internal
        returns (SafeProposer script)
    {
        string memory dir = string.concat(ROOT, name);
        vm.createDir(dir, true);
        SafeTx[] memory outers = new SafeTx[](lengths.length);
        for (uint256 k = 0; k < lengths.length; k++) {
            SafeTx[] memory txs = calls(chainSafe, lengths[k]);
            outers[k] = LibSafeTx.bundleTx(txs);
            vm.writeFile(
                string.concat(dir, "/part-", vm.toString(k), ".json"),
                LibSafeTxBuilderJson.toJson(vm, address(chainSafe), block.chainid, "Another author", txs)
            );
        }
        vm.serializeUint(name, "chainId", block.chainid);
        vm.serializeAddress(name, "safe", address(chainSafe));
        vm.serializeUint(name, "liveNonce", chainSafe.nonce());
        vm.serializeBytes32(name, "liveHead", LibStoxMigrations.head());
        vm.serializeUint(name, "queueNonces", new uint256[](0));
        vm.serializeBytes32(name, "queueSafeTxHashes", new bytes32[](0));
        serializeParts(name, chainSafe, outers);
        vm.serializeUint(name, "partGas", gas);
        vm.writeJson(vm.serializeString(name, "stoppedAt", ""), string.concat(dir, "/summary.json"));

        string memory queue = string.concat(ROOT, name, "-queue.json");
        vm.writeFile(queue, '{"nonce":[],"safeTxHash":[],"to":[],"value":[],"data":[],"operation":[]}');
        script = new SafeProposerHarness(queue);
    }

    /// The summary's fields of `outers`, proposed from the Safe's nonce on.
    function serializeParts(string memory key, Safe chainSafe, SafeTx[] memory outers) internal {
        uint256 count = outers.length;
        uint256[] memory nonces = new uint256[](count);
        bytes32[] memory hashes = new bytes32[](count);
        address[] memory to = new address[](count);
        bytes[] memory data = new bytes[](count);
        uint256[] memory operation = new uint256[](count);
        for (uint256 k = 0; k < count; k++) {
            nonces[k] = chainSafe.nonce() + k;
            hashes[k] = LibSafeTx.safeTxHash(chainSafe, outers[k], nonces[k]);
            to[k] = outers[k].to;
            data[k] = outers[k].data;
            operation[k] = uint256(outers[k].operation);
        }
        vm.serializeUint(key, "partNonces", nonces);
        vm.serializeBytes32(key, "partSafeTxHashes", hashes);
        vm.serializeAddress(key, "partTo", to);
        vm.serializeUint(key, "partValue", new uint256[](count));
        vm.serializeBytes(key, "partData", data);
        vm.serializeUint(key, "partOperation", operation);
    }

    function one(uint256 gas) internal pure returns (uint256[] memory list) {
        list = new uint256[](1);
        list[0] = gas;
    }

    function two(uint256 first, uint256 second) internal pure returns (uint256[] memory list) {
        list = new uint256[](2);
        list[0] = first;
        list[1] = second;
    }

    /// The first call's data length that makes the transaction's data `target` bytes.
    function lengthFor(Safe chainSafe, uint256 target) internal view returns (uint256 length) {
        while (LibSafeTx.bundleTx(calls(chainSafe, length + 32)).data.length <= target) {
            length += 32;
        }
    }

    /// The least estimate accepted for `calls(chainSafe, length)`: what its data alone costs.
    function floorFor(Safe chainSafe, uint256 length) internal view returns (uint256) {
        return 21_000 + 40 * LibSafeTx.bundleTx(calls(chainSafe, length)).data.length;
    }

    /// On `chainId`, estimates at `budget` are accepted, and one over it, on the second transaction, refused.
    function assertGasBudget(string memory name, uint256 chainId, uint256 budget) internal {
        Safe chainSafe = prepareChain(chainId);
        string memory dir = string.concat(ROOT, name);
        write(name, chainSafe, two(4, 36), two(budget, budget)).checkProposal(dir);

        SafeProposer script = write(name, chainSafe, two(4, 36), two(budget, budget + 1));
        vm.expectRevert(abi.encodeWithSelector(ProposalOverGasBudget.selector, 1, budget + 1, budget));
        script.checkProposal(dir);
    }

    /// An estimate over 90% of the per-transaction cap is refused.
    function testRefusesAnEstimateOverTheGasBudget() external {
        assertGasBudget("gas", LibSafeInvariants.ZEROG_CHAIN_ID, 15_099_494);
    }

    /// On HyperEVM the budget is 90% of a small block.
    function testRefusesAnEstimateOverTheHyperevmGasBudget() external {
        assertGasBudget("gas-hyperevm", LibSafeInvariants.HYPEREVM_CHAIN_ID, 2_700_000);
    }

    /// A transaction with as much data as the limit allows is accepted, and one with the next word over it refused.
    function testRefusesDataOverTheLimit() external {
        Safe chainSafe = prepareChain(LibSafeInvariants.ZEROG_CHAIN_ID);
        uint256 length = lengthFor(chainSafe, 65_536);
        write("data", chainSafe, one(length), one(15_000_000)).checkProposal(string.concat(ROOT, "data"));

        SafeProposer script = write("data", chainSafe, one(length + 32), one(15_000_000));
        uint256 over = LibSafeTx.bundleTx(calls(chainSafe, length + 32)).data.length;
        assertGt(over, 65_536, "over the limit");
        vm.expectRevert(abi.encodeWithSelector(ProposalOverDataLimit.selector, 0, over, 65_536));
        script.checkProposal(string.concat(ROOT, "data"));
    }

    /// An estimate below what the transaction's `partData` alone costs is refused, zero included.
    function testRefusesAnEstimateThatWasNotMeasured() external {
        Safe chainSafe = prepareChain(LibSafeInvariants.ZEROG_CHAIN_ID);
        uint256 least = floorFor(chainSafe, 4);
        write("unmeasured", chainSafe, one(4), one(least)).checkProposal(string.concat(ROOT, "unmeasured"));

        uint256[2] memory estimates = [least - 1, 0];
        for (uint256 i = 0; i < estimates.length; i++) {
            SafeProposer script = write("unmeasured", chainSafe, one(4), one(estimates[i]));
            vm.expectRevert(abi.encodeWithSelector(ProposalMismatch.selector, 0, "gas"));
            script.checkProposal(string.concat(ROOT, "unmeasured"));
        }
    }

    /// Each transaction is held to the limits by its own data: a small first one lets neither an oversized nor an
    /// unmeasured second one through, and a large first one does not raise what a small second one needs.
    function testEachTransactionIsHeldToItsOwnData() external {
        Safe chainSafe = prepareChain(LibSafeInvariants.ZEROG_CHAIN_ID);
        string memory dir = string.concat(ROOT, "own-data");
        uint256 length = lengthFor(chainSafe, 65_536) + 32;
        uint256 over = LibSafeTx.bundleTx(calls(chainSafe, length)).data.length;
        SafeProposer script = write("own-data", chainSafe, two(4, length), two(15_000_000, 15_000_000));
        vm.expectRevert(abi.encodeWithSelector(ProposalOverDataLimit.selector, 1, over, 65_536));
        script.checkProposal(dir);

        uint256 small = floorFor(chainSafe, 4);
        uint256 large = floorFor(chainSafe, 4_000);
        script = write("own-data", chainSafe, two(4, 4_000), two(small, large - 1));
        vm.expectRevert(abi.encodeWithSelector(ProposalMismatch.selector, 1, "gas"));
        script.checkProposal(dir);

        write("own-data", chainSafe, two(4_000, 4), two(large, small)).checkProposal(dir);
    }
}
