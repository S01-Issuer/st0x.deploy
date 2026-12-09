// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

<<<<<<< HEAD
import {RainDeployVerifyChain} from "rain-deploy-0.1.56/src/abstract/RainDeployVerifyChain.sol";
import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
import {DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS} from "rain-deploy-0.1.56/src/generated/0_1_29/ConfigRegistry.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
=======
import {RainDeployVerifyChain} from "rain-deploy-0.1.56/src/abstract/RainDeployVerifyChain.sol";
import {DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS} from "rain-deploy-0.1.56/src/generated/0_1_29/ConfigRegistry.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
>>>>>>> origin/main
import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";

contract StoxDeployChainTest is StoxDeploySuites, RainDeployVerifyChain {
    /// Released suites derive on this bare EVM before any fork, and a released
    /// timelock's constructor resolves the governance Safe and a beacon's
    /// constructor its initial owner. The registry code goes again so only a
    /// suite's declared dependency etches it back.
    function setUp() public {
        LibTestDeploy.etchConfigRegistry(vm);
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
            abi.encode(address(1))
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
