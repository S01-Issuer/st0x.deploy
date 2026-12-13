// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {DeployDeclaration, DeploySuite} from "rain-deploy-0.1.59/src/abstract/RainDeploySuitesBase.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.59/src/interface/IConfigRegistryV5.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.59/src/lib/LibRegistryAuthority.sol";
import {
    DeploySuiteIndex,
    LibRainDeployDeclaration,
    LocalDeployContext
} from "rain-deploy-0.1.59/src/lib/LibRainDeployDeclaration.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {LibRainDeployMemory} from "rain-deploy-0.1.59/src/lib/LibRainDeployMemory.sol";
import {BuildSuitesHarness} from "../../script/BuildSuitesHarness.sol";

/// @title StoxDeploySuitesBeaconOwnerSuitesTest
/// @notice `beaconOwnerSuites()` is exactly the candidates whose constructors read the beacon initial owner binding.
contract StoxDeploySuitesBeaconOwnerSuitesTest is Test, StoxDeploySuites {
    BuildSuitesHarness internal build;

    function setUp() external {
        build = new BuildSuitesHarness();
    }

    /// With every other address name bound and each candidate's dependencies on a network in place, a candidate is in the
    /// list exactly when its creation code reverts on the unbound beacon initial owner, and every other candidate deploys,
    /// on every declared network.
    function testBeaconOwnerSuitesAreTheCandidatesThatReadTheBinding() external {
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
        bytes memory unbound = abi.encodeWithSelector(
            IConfigRegistryV5.NameNotRegistered.selector,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.BEACON_INITIAL_OWNER_NAME
        );
        DeployDeclaration memory declared = declaration();
        DeploySuite[] memory candidates = build.candidateZoltuSuites();
        assertTrue(declared.networks.length > 0, "networks");
        DeploySuiteIndex memory index = LibRainDeployDeclaration.emptyIndex();
        LibRainDeployDeclaration.buildIndex(declared, index);
        for (uint256 n = 0; n < declared.networks.length; n++) {
            uint256 preEtch = vm.snapshotState();
            assertReadersOnNetwork(
                LocalDeployContext({d: declared, index: index, vm: vm, network: declared.networks[n]}),
                candidates,
                unbound
            );
            assertTrue(vm.revertToState(preEtch), declared.networks[n]);
        }
    }

    function assertReadersOnNetwork(
        LocalDeployContext memory ctx,
        DeploySuite[] memory candidates,
        bytes memory unbound
    ) internal {
        uint256 reading = 0;
        for (uint256 i = 0; i < candidates.length; i++) {
            uint256 pointer = LibRainDeployMemory.freeMemoryPointer();
            address[] memory own = new address[](1);
            own[0] = deployedAddress(ctx.d, candidates[i], 0);
            LibRainDeployDeclaration.etchDependencyClosure(ctx, candidates[i], own);
            bytes memory creationCode = candidates[i].creationCode;
            bytes memory reverted;
            bool deployed;
            assembly ("memory-safe") {
                deployed := iszero(iszero(create(0, add(creationCode, 0x20), mload(creationCode))))
                let size := returndatasize()
                reverted := mload(0x40)
                mstore(reverted, size)
                returndatacopy(add(reverted, 0x20), 0, size)
                mstore(0x40, add(add(reverted, 0x20), size))
            }
            bool readsOwner = !deployed && keccak256(reverted) == keccak256(unbound);
            string memory suite = string.concat(candidates[i].suite, " on ", ctx.network);
            assertTrue(deployed || readsOwner, string.concat("reverted before reading the owner: ", suite));
            assertEq(readsOwner, isBeaconOwnerSuite(keccak256(bytes(candidates[i].suite))), suite);
            if (readsOwner) {
                reading++;
            }
            LibRainDeployMemory.reclaim(pointer);
        }
        assertEq(
            reading,
            beaconOwnerSuites().length,
            string.concat("every listed suite is a candidate that reads the binding on ", ctx.network)
        );
    }

    /// The membership check matches each listed key and nothing else.
    function testIsBeaconOwnerSuite() external pure {
        string[] memory suites = beaconOwnerSuites();
        for (uint256 i = 0; i < suites.length; i++) {
            assertTrue(isBeaconOwnerSuite(keccak256(bytes(suites[i]))), suites[i]);
        }
        assertFalse(isBeaconOwnerSuite(keccak256(bytes(GOVERNANCE_TIMELOCK))), "timelock");
        assertFalse(isBeaconOwnerSuite(keccak256(bytes(RECEIPT_VAULT))), "implementation");
        assertFalse(isBeaconOwnerSuite(keccak256("")), "empty");
    }
}
