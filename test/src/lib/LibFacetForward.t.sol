// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";

import {CorporateActionsFacetNotDeployed} from "../../../src/error/ErrCorporateAction.sol";
import {ForwardProbeFacet} from "./ForwardProbeFacet.sol";
import {LibFacetForwardHarness} from "./LibFacetForwardHarness.sol";

contract LibFacetForwardTest is Test {
    ForwardProbeFacet internal probe;
    LibFacetForwardHarness internal harness;

    function setUp() external {
        probe = new ForwardProbeFacet();
        harness = new LibFacetForwardHarness(address(probe));
    }

    function isProbeSelector(bytes4 selector) internal pure returns (bool) {
        return selector == ForwardProbeFacet.lastSender.selector || selector == ForwardProbeFacet.lastValue.selector
            || selector == ForwardProbeFacet.lastWord.selector || selector == ForwardProbeFacet.record.selector
            || selector == ForwardProbeFacet.returnRaw.selector || selector == ForwardProbeFacet.returnRepeated.selector
            || selector == ForwardProbeFacet.revertRaw.selector;
    }

    function testForwardToCodelessFacetRevertsNotDeployed(address facet, bytes memory data, uint256 value) external {
        vm.assume(facet.code.length == 0);
        vm.assume(facet != vm.computeCreateAddress(address(this), vm.getNonce(address(this))));
        LibFacetForwardHarness codeless = new LibFacetForwardHarness(facet);
        vm.deal(address(this), value);

        (bool success, bytes memory returned) = address(codeless).call{value: value}(data);

        assertFalse(success);
        assertEq(returned, abi.encodeWithSelector(CorporateActionsFacetNotDeployed.selector, facet));
    }

    function testForwardReturnsFacetReturndataRaw(bytes memory data) external {
        (bool success, bytes memory returned) =
            address(harness).call(abi.encodeCall(ForwardProbeFacet.returnRaw, (data)));

        assertTrue(success);
        assertEq(returned, data);
    }

    function testForwardReturnsEmptyFacetReturndata() external {
        (bool success, bytes memory returned) =
            address(harness).call(abi.encodeCall(ForwardProbeFacet.returnRaw, ("")));

        assertTrue(success);
        assertEq(returned.length, 0);
    }

    function testForwardReturnsReturndataLongerThanCalldata(bytes32 word, uint256 count) external {
        count = bound(count, 3, 64);
        bytes memory expected;
        for (uint256 i = 0; i < count; i++) {
            expected = bytes.concat(expected, word);
        }
        bytes memory data = abi.encodeCall(ForwardProbeFacet.returnRepeated, (word, count));

        (bool success, bytes memory returned) = address(harness).call(data);

        assertTrue(success);
        assertGt(returned.length, data.length);
        assertEq(returned, expected);
    }

    function testForwardBubblesFacetRevertDataUnchanged(bytes memory data) external {
        (bool success, bytes memory returned) =
            address(harness).call(abi.encodeCall(ForwardProbeFacet.revertRaw, (data)));

        assertFalse(success);
        assertEq(returned, data);
    }

    function testForwardBubblesEmptyFacetRevertData() external {
        (bool success, bytes memory returned) =
            address(harness).call(abi.encodeCall(ForwardProbeFacet.revertRaw, ("")));

        assertFalse(success);
        assertEq(returned.length, 0);
    }

    function testForwardPassesFullCalldataToFacet(bytes memory data) external {
        vm.assume(data.length < 4 || !isProbeSelector(bytes4(data)));

        (bool success, bytes memory returned) = address(harness).call(data);

        assertTrue(success);
        assertEq(returned, data);
    }

    function testForwardRunsInCallerContext(address sender, uint256 value, uint256 word) external {
        assumeNotForgeAddress(sender);
        vm.deal(sender, value);

        vm.prank(sender);
        (bool success, bytes memory returned) =
            address(harness).call{value: value}(abi.encodeCall(ForwardProbeFacet.record, (word)));

        assertTrue(success);
        assertEq(abi.decode(returned, (address)), address(harness));
        assertEq(address(uint160(uint256(vm.load(address(harness), bytes32(uint256(0)))))), sender);
        assertEq(uint256(vm.load(address(harness), bytes32(uint256(1)))), value);
        assertEq(uint256(vm.load(address(harness), bytes32(uint256(2)))), word);
        assertEq(address(harness).balance, value);
        assertEq(address(probe).balance, 0);
        assertEq(probe.lastSender(), address(0));
        assertEq(probe.lastValue(), 0);
        assertEq(probe.lastWord(), 0);
    }

    function testForwardServesViewFacetFunctionUnderStaticcall(uint256 word) external {
        vm.store(address(harness), bytes32(uint256(2)), bytes32(word));

        (bool success, bytes memory returned) =
            address(harness).staticcall(abi.encodeCall(ForwardProbeFacet.lastWord, ()));

        assertTrue(success);
        assertEq(abi.decode(returned, (uint256)), word);
    }
}
