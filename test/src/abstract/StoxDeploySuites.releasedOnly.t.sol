// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test, Vm} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.57/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.57/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeploy} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";
import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";

contract StoxDeploySuitesReleasedOnlyTest is StoxDeploySuites, Test {
    string constant GENERATED = "src/generated";
    string constant CANDIDATE = "candidate";

    /// The frozen record directories, read from disk.
    function frozenTags() internal view returns (string[] memory) {
        Vm.DirEntry[] memory entries = vm.readDir(GENERATED);
        string[] memory tags = new string[](entries.length);
        uint256 count = 0;
        for (uint256 i = 0; i < entries.length; i++) {
            if (!entries[i].isDir) continue;
            string memory tag = vm.split(entries[i].path, "/")[vm.split(entries[i].path, "/").length - 1];
            if (keccak256(bytes(tag)) == keccak256(bytes(CANDIDATE))) continue;
            tags[count++] = tag;
        }
        assembly ("memory-safe") {
            mstore(tags, count)
        }
        return tags;
    }

    function tagOf(string memory suite) internal pure returns (string memory) {
        uint256 nameLength = bytes(LibRainDeployDeclaration.suiteKeyName(suite)).length;
        bytes memory key = bytes(suite);
        bytes memory tag = new bytes(key.length - nameLength - 1);
        for (uint256 i = 0; i < tag.length; i++) {
            tag[i] = key[nameLength + 1 + i];
        }
        return string(tag);
    }

    /// The text of every file in the `tag` record, read once.
    function recordFiles(string memory tag) internal view returns (string[] memory) {
        Vm.DirEntry[] memory files = vm.readDir(string.concat(GENERATED, "/", tag));
        string[] memory texts = new string[](files.length);
        for (uint256 i = 0; i < files.length; i++) {
            if (!files[i].isDir) texts[i] = vm.readFile(files[i].path);
        }
        return texts;
    }

    /// Whether one of `texts` pins `deployed` under `constantName`.
    function recordPins(string[] memory texts, string memory constantName, address deployed)
        internal
        pure
        returns (bool)
    {
        string memory pin = string.concat("address constant ", constantName, " = address(", vm.toString(deployed), ");");
        for (uint256 i = 0; i < texts.length; i++) {
            if (vm.contains(texts[i], pin)) return true;
        }
        return false;
    }

    /// A suite with no single address pins its address on each of its networks.
    function checkPerNetworkPins(DeployDeclaration memory declared, string[] memory texts, DeploySuite memory suite)
        internal
        view
    {
        uint256[] memory chainIds = LibRainDeploy.networkChainIds(LibRainDeploy.declaredNetworkConfigs(suite.networks));
        assertGt(chainIds.length, 0, string.concat("no networks: ", suite.suite));
        for (uint256 c = 0; c < chainIds.length; c++) {
            assertTrue(
                recordPins(
                    texts,
                    string.concat("DEPLOYED_ADDRESS_", vm.toString(chainIds[c])),
                    deployedAddress(declared, suite, chainIds[c])
                ),
                string.concat("record does not pin: ", suite.suite, " on ", vm.toString(chainIds[c]))
            );
        }
    }

    function testEveryDeclaredSuiteIsAFrozenRelease() external view {
        DeployDeclaration memory declared = declaration();
        string[] memory tags = frozenTags();
        assertGt(tags.length, 0, "frozen records");
        assertGt(declared.released.length, 0, "released");
        bool[] memory tagUsed = new bool[](tags.length);
        string[][] memory records = new string[][](tags.length);
        for (uint256 t = 0; t < tags.length; t++) {
            records[t] = recordFiles(tags[t]);
        }
        for (uint256 i = 0; i < declared.released.length; i++) {
            DeploySuite memory suite = declared.released[i];
            string memory name = LibRainDeployDeclaration.suiteKeyName(suite.suite);
            assertLt(bytes(name).length, bytes(suite.suite).length, string.concat("untagged: ", suite.suite));
            assertGt(bytes(name).length, 0, string.concat("unnamed: ", suite.suite));
            string memory tag = tagOf(suite.suite);
            assertEq(suite.suite, string.concat(name, "@", tag), "shape");
            bool found = false;
            uint256 tagIndex = 0;
            for (uint256 t = 0; t < tags.length; t++) {
                if (keccak256(bytes(tags[t])) == keccak256(bytes(tag))) {
                    found = true;
                    tagIndex = t;
                    tagUsed[t] = true;
                    break;
                }
            }
            assertTrue(found, string.concat("no frozen record for: ", suite.suite));
            if (suite.storedDeployedAddress != address(0)) {
                assertTrue(
                    recordPins(records[tagIndex], "DEPLOYED_ADDRESS", suite.storedDeployedAddress),
                    string.concat("record does not pin: ", suite.suite)
                );
            } else {
                checkPerNetworkPins(declared, records[tagIndex], suite);
            }
        }
        for (uint256 t = 0; t < tags.length; t++) {
            assertTrue(tagUsed[t], string.concat("frozen record not declared: ", tags[t]));
        }
    }
}
