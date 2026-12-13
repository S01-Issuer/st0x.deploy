// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {LibRainDeployMemory} from "rain-deploy-0.1.59/src/lib/LibRainDeployMemory.sol";
import {Test, Vm} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.59/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.59/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeploy} from "rain-deploy-0.1.59/src/lib/LibRainDeploy.sol";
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

    /// The hash of each `NAME = address(0x…)` address constant in the `tag` record.
    function recordAddressPins(string memory tag) internal view returns (bytes32[] memory) {
        Vm.DirEntry[] memory files = vm.readDir(string.concat(GENERATED, "/", tag));
        bytes32[][] memory perFile = new bytes32[][](files.length);
        uint256 length = 0;
        for (uint256 i = 0; i < files.length; i++) {
            if (files[i].isDir) continue;
            perFile[i] = this.addressPinsOf(files[i].path);
            length += perFile[i].length;
        }
        bytes32[] memory pins = new bytes32[](length);
        uint256 cursor = 0;
        for (uint256 i = 0; i < perFile.length; i++) {
            for (uint256 j = 0; j < perFile[i].length; j++) {
                pins[cursor++] = perFile[i][j];
            }
        }
        return pins;
    }

    /// The hash of each `NAME = address(0x…)` address constant in the file at `path`, read in its own frame.
    function addressPinsOf(string memory path) external view returns (bytes32[] memory) {
        string[] memory parts = vm.split(vm.readFile(path), "address constant ");
        bytes32[] memory pins = new bytes32[](parts.length - 1);
        for (uint256 i = 1; i < parts.length; i++) {
            bytes memory part = bytes(parts[i]);
            uint256 end = vm.indexOf(parts[i], ";");
            if (end > part.length) end = part.length;
            bytes32 pin;
            assembly ("memory-safe") {
                pin := keccak256(add(part, 0x20), end)
            }
            pins[i - 1] = pin;
        }
        return pins;
    }

    /// Whether `pins` hold `deployed` under `constantName`.
    function recordPins(bytes32[] memory pins, string memory constantName, address deployed)
        internal
        pure
        returns (bool)
    {
        bytes32 pin = keccak256(bytes(string.concat(constantName, " = address(", vm.toString(deployed), ")")));
        for (uint256 i = 0; i < pins.length; i++) {
            if (pins[i] == pin) return true;
        }
        return false;
    }

    /// A suite with no single address pins its address on each of its networks.
    function checkPerNetworkPins(DeployDeclaration memory declared, bytes32[] memory pins, DeploySuite memory suite)
        internal
        view
    {
        uint256[] memory chainIds = LibRainDeploy.networkChainIds(LibRainDeploy.declaredNetworkConfigs(suite.networks));
        assertGt(chainIds.length, 0, string.concat("no networks: ", suite.suite));
        for (uint256 c = 0; c < chainIds.length; c++) {
            assertTrue(
                recordPins(
                    pins,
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
        bytes32[][] memory records = new bytes32[][](tags.length);
        for (uint256 t = 0; t < tags.length; t++) {
            records[t] = recordAddressPins(tags[t]);
        }
        for (uint256 i = 0; i < declared.released.length; i++) {
            uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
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
            LibRainDeployMemory.reclaim(pointer);
        }
        for (uint256 t = 0; t < tags.length; t++) {
            assertTrue(tagUsed[t], string.concat("frozen record not declared: ", tags[t]));
        }
    }
}
