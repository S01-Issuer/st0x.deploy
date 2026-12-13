// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {RainDeployVerifySnapshot} from "rain-deploy-0.1.58/src/abstract/RainDeployVerifySnapshot.sol";
import {DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS} from "rain-deploy-0.1.58/src/generated/0_1_29/ConfigRegistry.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.58/src/lib/LibRegistryAuthority.sol";
import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "rain-deploy-0.1.58/src/abstract/RainDeploySuitesBase.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {LibBeaconInvariants} from "../../../src/lib/LibBeaconInvariants.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibLocalProdState} from "../../lib/LibLocalProdState.sol";
import {LibTestTokenEnvironment} from "../../lib/LibTestTokenEnvironment.sol";

contract StoxDeploySnapshotTest is StoxDeploySuites, RainDeployVerifySnapshot {
    function expectedBytecodeHash(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        pure
        override(StoxDeploySuites, RainDeploySuitesBase)
        returns (bytes32)
    {
        return super.expectedBytecodeHash(d, suite, chainId);
    }

    /// The timelock candidate's constructor resolves the governance Safe and
    /// a beacon candidate's constructor its initial owner; values other than
    /// the build's check the snapshot does not depend on them. Every chain's
    /// live beacons serve the upgrade implementations. The registry
    /// code goes again so only a suite's declared dependency etches it back.
    function setUp() public {
        LibTestDeploy.bindOrchestratorInitialAdmin(vm, makeAddr("timelock"));
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.TIMELOCK_INITIAL_PROPOSER_NAME,
            "address",
            abi.encode(address(0x5AFE))
        );
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.BEACON_INITIAL_OWNER_NAME,
            "address",
            abi.encode(address(0xBEAC0))
        );
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME,
            "address",
            abi.encode(address(0xAD31))
        );
        LibTestTokenEnvironment.bindRbac(
            vm, LibStoxConfig.RBAC_US_NAME, address(0x05), LibTestTokenEnvironment.newAuthorizer(vm, address(0xAD31))
        );
        LibTestTokenEnvironment.bindRbac(
            vm, LibStoxConfig.RBAC_EU_NAME, address(0xE0), LibTestTokenEnvironment.newAuthorizer(vm, address(0xAD32))
        );
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.RECEIPT_BEACON_NAME,
            "address",
            abi.encode(
                LibBeaconInvariants.prodDerivedBeaconsForChainId(
                    LibSafeInvariants.BASE_CHAIN_ID
                )[LibBeaconInvariants.RECEIPT_BEACON_INDEX]
            )
        );
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        for (uint256 i = 0; i < chainIds.length; i++) {
            LibLocalProdState.upgradedBeacons(vm, chainIds[i]);
        }
        vm.etch(CONFIG_REGISTRY_ADDRESS, hex"");
    }
}
