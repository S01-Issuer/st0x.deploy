// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployCandidate} from "rain-deploy-0.1.45/src/abstract/RainDeploySuitesBase.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.45/src/lib/LibRegistryAuthority.sol";
import {DeployDependency} from "rain-deploy-0.1.45/src/lib/LibRainDeploy.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";

/// @title StoxDeploySuitesBeaconInitialOwnerUnreadTest
/// @notice No candidate's constructor reads the beacon initial owner binding, which `Deploy` does not check.
contract StoxDeploySuitesBeaconInitialOwnerUnreadTest is Test, StoxDeploySuites {
    /// With every other address name bound, the beacon initial owner unbound and each candidate's dependencies in
    /// place, every candidate deploys.
    function testNoCandidateReadsTheBeaconInitialOwner() external {
        LibTestDeploy.etchConfigRegistry(vm);
        bytes32[6] memory others = [
            LibStoxConfig.VAULT_BEACON_NAME,
            LibStoxConfig.RECEIPT_BEACON_NAME,
            LibStoxConfig.WRAPPER_BEACON_NAME,
            LibStoxConfig.ORCHESTRATOR_BEACON_NAME,
            LibStoxConfig.TIMELOCK_INITIAL_PROPOSER_NAME,
            LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME
        ];
        for (uint256 i = 0; i < others.length; i++) {
            LibTestDeploy.bind(vm, LibRegistryAuthority.ROOT_AUTHORITY, others[i], "address", abi.encode(address(1)));
        }
        DeployCandidate[] memory candidates = candidateSuites();
        assertGt(candidates.length, 0);
        for (uint256 i = 0; i < candidates.length; i++) {
            DeployDependency[] memory dependencies = candidates[i].snapshot.dependencies;
            for (uint256 j = 0; j < dependencies.length; j++) {
                vm.etch(dependencies[j].deployedAddress, dependencies[j].runtimeCode);
            }
            bytes memory creationCode = candidates[i].snapshot.creationCode;
            address deployed;
            assembly ("memory-safe") {
                deployed := create(0, add(creationCode, 0x20), mload(creationCode))
            }
            assertTrue(deployed != address(0), candidates[i].snapshot.suite);
        }
    }
}
