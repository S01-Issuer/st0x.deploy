// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {AuthorMigrationChain} from "../../script/20261213-author-migration-chain.s.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";

/// @dev Writes under a tagged directory, because tests run in parallel and each run rewrites its directory. Reads
/// its Safe queue from a path the test sets, not the process-wide `SAFE_QUEUE`, and can leave one script out.
contract AuthorMigrationChainHarness is AuthorMigrationChain {
    string internal sOutDir;
    string internal sQueuePath;
    string internal sLeftOut;

    constructor(string memory tag) {
        sOutDir = string.concat("out/migration-chain-test-", tag);
    }

    /// @inheritdoc AuthorMigrationChain
    function outDir() internal view override returns (string memory) {
        return sOutDir;
    }

    /// @inheritdoc AuthorMigrationChain
    function queuePath() internal view override returns (string memory) {
        return sQueuePath;
    }

    /// @inheritdoc AuthorMigrationChain
    function chainScripts() internal view override returns (string[] memory names, string[] memory contractIds) {
        (names, contractIds) = super.chainScripts();
        if (bytes(sLeftOut).length == 0) return (names, contractIds);
        uint256 kept = 0;
        for (uint256 i = 0; i < names.length; i++) {
            if (keccak256(bytes(names[i])) == keccak256(bytes(sLeftOut))) continue;
            (names[kept], contractIds[kept]) = (names[i], contractIds[i]);
            kept++;
        }
        assembly ("memory-safe") {
            mstore(names, kept)
            mstore(contractIds, kept)
        }
    }

    function setQueuePath(string memory path) external {
        sQueuePath = path;
    }

    function leaveOut(string memory script) external {
        sLeftOut = script;
    }

    function callOutDir() external view returns (string memory) {
        return sOutDir;
    }

    function callSummaryPath() external view returns (string memory) {
        return string.concat(sOutDir, "/migration-chain-", vm.toString(block.chainid), ".json");
    }

    function callSuccessor(ScriptDeclaration[] memory declarations, bytes32 head)
        external
        pure
        returns (bool, uint256)
    {
        return successor(declarations, head);
    }

    function callDescribe(bytes memory reason) external pure returns (string memory) {
        return describe(reason);
    }

    function callArtifactName(uint256 index, string memory script, uint256 nonce)
        external
        view
        returns (string memory)
    {
        return artifactName(index, script, nonce);
    }
}
