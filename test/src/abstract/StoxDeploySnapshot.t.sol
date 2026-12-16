// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {RainDeployVerifySnapshot} from "rain-deploy-0.1.61/src/abstract/RainDeployVerifySnapshot.sol";
import {DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS} from "rain-deploy-0.1.61/src/generated/0_1_29/ConfigRegistry.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.61/src/lib/LibRegistryAuthority.sol";
import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.61/src/lib/LibRainDeployDeclaration.sol";
import {REGISTRY_BEACON_PROXY_MECHANISM} from "rain-factory-0.2.39/src/lib/LibRainDeployCloneMechanism.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.39/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {ICloneableV2, ICLONEABLE_V2_SUCCESS} from "rain-factory-0.2.39/src/interface/ICloneableV2.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";
import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";

contract StoxDeploySnapshotTest is StoxDeploySuites, RainDeployVerifySnapshot {
    function expectedBytecodeHash(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override(StoxDeploySuites, RainDeploySuitesBase)
        returns (bytes32)
    {
        return super.expectedBytecodeHash(d, suite, chainId);
    }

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
        vm.etch(CONFIG_REGISTRY_ADDRESS, hex"");
    }

    /// Registry beacon proxies derive without `initialize`, which reads each network's live registry.
    function declaration()
        internal
        view
        override(StoxDeploySuites, RainDeploySuitesBase)
        returns (DeployDeclaration memory)
    {
        DeployDeclaration memory d = super.declaration();
        d.mechanisms[LibRainDeployDeclaration.mechanismIndexById(
                d, REGISTRY_BEACON_PROXY_MECHANISM, ""
            )].deployStepLocally = uninitializedStep;
        return d;
    }

    function uninitializedStep(DeployDeclaration memory, DeploySuite memory)
        internal
        pure
        returns (function(Vm, address, bytes memory) internal returns (address))
    {
        return deployUninitialized;
    }

    function deployUninitialized(Vm localVm, address deployer, bytes memory paramsData) internal returns (address) {
        address proxy = LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployedAddress(
            abi.decode(paramsData, (RegistryBeaconProxyParams))
        );
        localVm.mockCall(
            proxy, abi.encodeWithSelector(ICloneableV2.initialize.selector), abi.encode(ICLONEABLE_V2_SUCCESS)
        );
        address deployed =
            LibRainDeployRegistryBeaconProxy.registryBeaconProxyDeployStepLocally(localVm, deployer, paramsData);
        localVm.clearMockedCalls();
        return deployed;
    }
}
