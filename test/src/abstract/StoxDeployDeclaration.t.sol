// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {RainDeployVerifyDeclaration} from "rain-deploy-0.1.62/src/abstract/RainDeployVerifyDeclaration.sol";
import {UndeclaredDependency} from "rain-deploy-0.1.62/src/abstract/RainDeployDeclarationChecks.sol";
import {
    DeployDeclaration,
    NetworkDependency,
    DeploySuite,
    RainDeploySuitesBase
} from "rain-deploy-0.1.62/src/abstract/RainDeploySuitesBase.sol";
import {LibLazyBytes} from "rain-deploy-0.1.62/src/lib/LibLazyBytes.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.62/src/lib/LibRainDeployDeclaration.sol";

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";

/// @title StoxDeployDeclarationTest
/// @notice The suite fields only a dispatch, a verifier or a broadcast reads.
contract StoxDeployDeclarationTest is StoxDeploySuites, RainDeployVerifyDeclaration {
    function expectedBytecodeHash(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override(StoxDeploySuites, RainDeploySuitesBase)
        returns (bytes32)
    {
        return super.expectedBytecodeHash(d, suite, chainId);
    }

    function declaration()
        internal
        view
        override(StoxDeploySuites, RainDeploySuitesBase)
        returns (DeployDeclaration memory)
    {
        return super.declaration();
    }

    /// The first released governance timelock and its index in `released`.
    function firstTimelockRelease() internal view returns (DeploySuite memory, uint256) {
        DeploySuite[] memory released = declaration().released;
        for (uint256 i = 0; i < released.length; i++) {
            if (
                keccak256(bytes(LibRainDeployDeclaration.suiteKeyName(released[i].suite)))
                    == keccak256(bytes(GOVERNANCE_TIMELOCK))
            ) {
                return (released[i], i);
            }
        }
        revert("no released governance timelock");
    }

    function testCodeReleaseWithoutItsDependencyReverts() external {
        (DeploySuite memory timelock,) = firstTimelockRelease();
        NetworkDependency[] memory dependencies = timelock.dependencies.get();
        assertEq(dependencies.length, 1);
        assertEq(dependencies[0].networks, timelock.networks);
        vm.expectRevert(
            abi.encodeWithSelector(
                UndeclaredDependency.selector, timelock.suite, dependencies[0].dependency.deployedAddress
            )
        );
        this.checkDeclarationWithoutTheFirstTimelockReleasesDependencies();
    }

    function checkDeclarationWithoutTheFirstTimelockReleasesDependencies() external view {
        DeployDeclaration memory d = declaration();
        (, uint256 index) = firstTimelockRelease();
        d.released[index].dependencies = LibLazyBytes.inlined(new NetworkDependency[](0));
        checkEmbeddedDeploymentsAreDependencies(d);
    }
}
