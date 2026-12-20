// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeTx} from "rain-deploy-0.1.62/src/lib/LibSafeTx.sol";

import {Authored, Part, ProposePendingBundles} from "../../script/ProposePendingBundles.sol";
import {ScriptDeclaration} from "../../src/interface/IStoxScript.sol";
import {Touched} from "../../src/lib/LibPendingBundles.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";

/// @notice `ProposePendingBundles` over a given set of scripts (the repo's when none is given, or only those of the
/// repo's it is told to keep), gas budget and data limit (the defaults when zero), output directory and queue file.
contract ProposePendingBundlesHarness is ProposePendingBundles {
    string[] internal sPaths;
    ScriptDeclaration[] internal sDeclared;
    address[] internal sInstances;
    uint256 internal sBudget;
    uint256 internal sDataLimit;
    string internal sOutDir;
    string internal sQueueFile;
    string[] internal sKeep;

    constructor(string memory dir, string memory queue, uint256 budget) {
        sOutDir = dir;
        sQueueFile = queue;
        sBudget = budget;
    }

    function addScript(string memory path, ScriptDeclaration memory declared, address instance) external {
        sPaths.push(path);
        sDeclared.push(declared);
        sInstances.push(instance);
    }

    /// @param paths The repo's scripts to keep; the others are left out as if not declared.
    function keepOnly(string[] memory paths) external {
        sKeep = paths;
    }

    function setQueueFile(string memory queue) external {
        sQueueFile = queue;
    }

    function setBudget(uint256 budget) external {
        sBudget = budget;
    }

    function setDataLimit(uint256 limit) external {
        sDataLimit = limit;
    }

    /// @notice `assertCombined` on the chain's Safe for `ids` authored, and one transaction at `lastNonce` when
    /// `parts` is one.
    function assertCombinedWith(bytes32[] memory ids, uint256 parts, uint256 lastNonce) external view {
        Authored memory authored;
        authored.ids = ids;
        authored.paths = new string[](ids.length);
        authored.bundles = new SafeTx[][](ids.length);
        Part[] memory combined = new Part[](parts);
        if (parts > 0) combined[parts - 1].nonce = lastNonce;
        assertCombined(Safe(payable(LibSafeInvariants.safeForChainId(block.chainid))), authored, combined);
    }

    /// @return gas The gas estimate of `bundle` as one Safe transaction at the chain's Safe's nonce.
    function estimate(SafeTx[] memory bundle) external returns (uint256 gas) {
        SafeTx[][] memory bundles = new SafeTx[][](1);
        bundles[0] = bundle;
        vm.startStateDiffRecording();
        gas = measured(Safe(payable(LibSafeInvariants.safeForChainId(block.chainid))), bundles, 0, 1);
        vm.stopAndReturnStateDiff();
    }

    /// @notice `checkpoint()`: what was changed since state diff recording started counts as written earlier.
    function markWrittenEarlier() external {
        checkpoint();
    }

    /// @return What the estimate charges for `accesses`.
    function touchedBy(VmSafe.AccountAccess[] memory accesses) external returns (Touched memory) {
        return touched(accesses);
    }

    function scripts(uint256 chainId)
        internal
        override
        returns (string[] memory, ScriptDeclaration[] memory, address[] memory)
    {
        if (sInstances.length > 0) return (sPaths, sDeclared, sInstances);
        (string[] memory paths, ScriptDeclaration[] memory declared, address[] memory instances) =
            super.scripts(chainId);
        if (sKeep.length == 0) return (paths, declared, instances);
        string[] memory keptPaths = new string[](sKeep.length);
        ScriptDeclaration[] memory keptDeclared = new ScriptDeclaration[](sKeep.length);
        address[] memory keptInstances = new address[](sKeep.length);
        uint256 kept = 0;
        for (uint256 i = 0; i < paths.length; i++) {
            for (uint256 j = 0; j < sKeep.length; j++) {
                if (keccak256(bytes(paths[i])) != keccak256(bytes(sKeep[j]))) continue;
                keptPaths[kept] = paths[i];
                keptDeclared[kept] = declared[i];
                keptInstances[kept] = instances[i];
                kept++;
            }
        }
        require(kept == sKeep.length, "a kept script is not in the repo");
        return (keptPaths, keptDeclared, keptInstances);
    }

    function txGasBudget() internal view override returns (uint256) {
        return sBudget == 0 ? super.txGasBudget() : sBudget;
    }

    function txDataLimit() internal view override returns (uint256) {
        return sDataLimit == 0 ? super.txDataLimit() : sDataLimit;
    }

    function outDir() internal view override returns (string memory) {
        return sOutDir;
    }

    function queueFile() internal view override returns (string memory) {
        return sQueueFile;
    }
}
