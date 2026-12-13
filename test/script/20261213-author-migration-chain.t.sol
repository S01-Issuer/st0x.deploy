// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";

import {MigrationChainAmbiguousSuccessor} from "../../script/20261213-author-migration-chain.s.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";
import {LibScriptPath} from "../../src/lib/LibScriptPath.sol";
import {AuthorMigrationChainHarness} from "./AuthorMigrationChainHarness.sol";

/// @title AuthorMigrationChainTest
/// @notice The migration chain's parts that need no fork: the Safe whose queue the dispatcher fetches, how it picks
/// the next migration, and how it names artifacts and stops.
contract AuthorMigrationChainTest is Test {
    AuthorMigrationChainHarness internal chain = new AuthorMigrationChainHarness("offline");

    function externalSuccessor(ScriptDeclaration[] memory declarations, bytes32 head)
        external
        view
        returns (bool, uint256)
    {
        return chain.callSuccessor(declarations, head);
    }

    /// The dispatcher fetches the queue of each chain's token-owner Safe.
    function testQueueSafeIsTheChainSafe() external {
        vm.chainId(8453);
        assertEq(chain.queueSafe(), 0xe70d821f3462a074e63b42d0AaC6523faAe1d611, "Base");
        uint256[5] memory others = [uint256(1), 999, 4663, 56, 16661];
        for (uint256 i = 0; i < others.length; i++) {
            vm.chainId(others[i]);
            assertEq(chain.queueSafe(), 0x3840aeDaEc8e82f79d8F6a8F6ADCa271E13E0329, vm.toString(others[i]));
        }
    }

    function declaration(bytes32 id, bytes32 onto, bool history) internal pure returns (ScriptDeclaration memory) {
        return ScriptDeclaration({id: id, onto: onto, history: history});
    }

    /// The next migration is the one declared onto the head; a history declaration onto the head is not.
    function testSuccessorIsTheDeclarationOntoTheHead() external view {
        ScriptDeclaration[] memory declarations = new ScriptDeclaration[](3);
        declarations[0] = declaration("b", "a", false);
        declarations[1] = declaration("h", "b", true);
        declarations[2] = declaration("c", "b", false);
        (bool found, uint256 index) = chain.callSuccessor(declarations, "b");
        assertTrue(found, "found");
        assertEq(index, 2, "the non-history one");
        (found,) = chain.callSuccessor(declarations, "c");
        assertFalse(found, "nothing follows c");
    }

    /// Two migrations declared onto one head refuse.
    function testTwoSuccessorsRefuse() external {
        ScriptDeclaration[] memory declarations = new ScriptDeclaration[](2);
        declarations[0] = declaration("b", "a", false);
        declarations[1] = declaration("c", "a", false);
        bytes32 head = "a";
        vm.expectRevert(abi.encodeWithSelector(MigrationChainAmbiguousSuccessor.selector, head));
        this.externalSuccessor(declarations, head);
    }

    /// A revert reason reads as its message, or as hex for a custom error.
    function testDescribe() external view {
        assertEq(chain.callDescribe(abi.encodeWithSignature("Error(string)", "x")), "x", "Error(string)");
        assertEq(chain.callDescribe(hex"928fe571"), "0x928fe571", "custom error");
        assertEq(chain.callDescribe(""), "", "empty");
        assertEq(chain.callDescribe(abi.encodeWithSignature("Error(string)", "")), "", "empty Error(string)");
        bytes memory short = abi.encodePacked(bytes4(keccak256("Error(string)")), new bytes(63));
        assertEq(chain.callDescribe(short), vm.toString(short), "67 bytes shown as hex");
    }

    /// Artifacts are named by place, script, chain and nonce.
    function testArtifactName() external {
        vm.chainId(8453);
        assertEq(chain.callArtifactName(1, "s", 711), "01-s-8453-nonce711.json", "one digit padded");
        assertEq(chain.callArtifactName(9, "s", 7), "09-s-8453-nonce7.json", "last padded");
        assertEq(chain.callArtifactName(10, "s", 7), "10-s-8453-nonce7.json", "first unpadded");
        assertEq(chain.callArtifactName(12, "s", 7), "12-s-8453-nonce7.json", "two digits");
        assertEq(chain.callArtifactName(100, "s", 7), "100-s-8453-nonce7.json", "three digits");
    }

    /// Paths split at the last slash.
    function testPaths() external pure {
        assertEq(LibScriptPath.dirname("a/b/c.json"), "a/b/", "dirname");
        assertEq(LibScriptPath.dirname("c.json"), "", "no directory");
        assertEq(LibScriptPath.basename("a/b/c.json"), "c.json", "basename");
        assertEq(LibScriptPath.basename("c.json"), "c.json", "bare name");
    }
}
