// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

<<<<<<< HEAD
import {RainDeployVerifySnapshot} from "rain-deploy-0.1.56/src/abstract/RainDeployVerifySnapshot.sol";
import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
import {DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS} from "rain-deploy-0.1.56/src/generated/0_1_29/ConfigRegistry.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
=======
import {RainDeployVerifySnapshot} from "rain-deploy-0.1.56/src/abstract/RainDeployVerifySnapshot.sol";
import {DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS} from "rain-deploy-0.1.56/src/generated/0_1_29/ConfigRegistry.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
>>>>>>> origin/main
import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {LibProdDeployV4} from "../../../src/generated/LibProdDeployV4.sol";
import {LibTestTokenEnvironment} from "../../lib/LibTestTokenEnvironment.sol";

contract StoxDeploySnapshotTest is StoxDeploySuites, RainDeployVerifySnapshot {
    /// The timelock candidate's constructor resolves the governance Safe and
    /// a beacon candidate's constructor its initial owner; values other than
    /// the build's check the snapshot does not depend on them. The registry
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
            abi.encode(LibProdDeployV4.STOX_RECEIPT_BEACON_0_1_32)
        );
        vm.etch(CONFIG_REGISTRY_ADDRESS, hex"");
    }

    function expectedBytecodeHash(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override(RainDeploySuitesBase, StoxDeploySuites)
        returns (bytes32)
    {
        return StoxDeploySuites.expectedBytecodeHash(d, suite, chainId);
    }
}
