// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";

import {IChainedScript, LibMigrationChainScripts} from "../../script/MigrationChainScripts.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";

/// @title MigrationChainScriptsTest
/// @notice The migration chain knows every `run-script` choice that authors a Safe bundle with a hash, each under
/// its own declaration.
contract MigrationChainScriptsTest is Test {
    string internal constant RUN_SCRIPT = ".github/workflows/run-script.yaml";

    /// The `run-script` choices the chain does not drive: itself, and the two whose `run()` returns no hash, both
    /// applied on every chain long before the chain existed.
    function notChained() internal pure returns (string[] memory names) {
        names = new string[](3);
        names[0] = "20261213-author-migration-chain";
        names[1] = "20260619-migrate-multisig-threshold";
        names[2] = "20260729-migrate-governance-to-timelock";
    }

    function contains(string[] memory list, string memory value) internal pure returns (bool) {
        for (uint256 i = 0; i < list.length; i++) {
            if (keccak256(bytes(list[i])) == keccak256(bytes(value))) return true;
        }
        return false;
    }

    /// The dated `- YYYYMMDD-...` items of `run-script.yaml`: its script choices.
    function scriptChoices() internal view returns (string[] memory choices) {
        string[] memory lines = vm.split(vm.readFile(RUN_SCRIPT), "\n");
        choices = new string[](lines.length);
        uint256 count = 0;
        for (uint256 i = 0; i < lines.length; i++) {
            string memory line = vm.trim(lines[i]);
            bytes memory raw = bytes(line);
            if (raw.length < 3 || raw[0] != "-" || raw[1] != " " || raw[2] < "0" || raw[2] > "9") continue;
            choices[count++] = vm.trim(vm.replace(line, "- ", ""));
        }
        assembly ("memory-safe") {
            mstore(choices, count)
        }
    }

    function testEveryHashingChoiceIsChained() external view {
        (string[] memory names,) = LibMigrationChainScripts.scripts();
        string[] memory choices = scriptChoices();
        string[] memory skipped = notChained();
        uint256 chained = 0;
        for (uint256 i = 0; i < choices.length; i++) {
            if (contains(skipped, choices[i])) continue;
            assertTrue(contains(names, choices[i]), string.concat("not chained: ", choices[i]));
            chained++;
        }
        assertEq(chained, names.length, "every chained script is a choice");
    }

    function testEachChainedScriptDeclaresItsOwnFile() external {
        (string[] memory names, string[] memory contractIds) = LibMigrationChainScripts.scripts();
        for (uint256 i = 0; i < names.length; i++) {
            IChainedScript script = IChainedScript(vm.deployCode(contractIds[i]));
            assertEq(
                script.declaration(LibSafeInvariants.BASE_CHAIN_ID).id,
                keccak256(bytes(string.concat("script/", names[i], ".s.sol"))),
                names[i]
            );
        }
    }
}
