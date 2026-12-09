// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {RainDeployVerifyDeclaration} from "rain-deploy-0.1.56/src/abstract/RainDeployVerifyDeclaration.sol";
import {UndeclaredDependency} from "rain-deploy-0.1.56/src/abstract/RainDeployDeclarationChecks.sol";
import {
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    RainDeploySuitesBase
<<<<<<< HEAD
} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
=======
} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.56/src/lib/LibRainDeployDeclaration.sol";
>>>>>>> origin/main

import {StoxDeploySuites} from "../../../src/abstract/StoxDeploySuites.sol";

/// @title StoxDeployDeclarationTest
/// @notice The suite fields only a dispatch, a verifier or a broadcast reads.
contract StoxDeployDeclarationTest is StoxDeploySuites, RainDeployVerifyDeclaration {
    function declaration()
        internal
        view
        override(StoxDeploySuites, RainDeploySuitesBase)
        returns (DeployDeclaration memory)
    {
        return super.declaration();
    }

<<<<<<< HEAD
    function expectedBytecodeHash(DeployDeclaration memory d, DeploySuite memory suite, uint256 chainId)
        internal
        view
        override(StoxDeploySuites, RainDeploySuitesBase)
        returns (bytes32)
    {
        return StoxDeploySuites.expectedBytecodeHash(d, suite, chainId);
    }

    function sourceCreationCode(string memory suite) internal pure returns (bytes memory) {
        bytes32 key = keccak256(bytes(suite));
        if (key == keccak256(bytes(FACET))) return type(StoxCorporateActionsFacet).creationCode;
        if (key == keccak256(bytes(RECEIPT))) return type(StoxReceipt).creationCode;
        if (key == keccak256(bytes(RECEIPT_VAULT))) return type(StoxReceiptVault).creationCode;
        if (key == keccak256(bytes(WRAPPED_TOKEN_VAULT))) return type(StoxWrappedTokenVault).creationCode;
        if (key == keccak256(bytes(WRAPPED_TOKEN_VAULT_BEACON))) return type(StoxWrappedTokenVaultBeacon).creationCode;
        if (key == keccak256(bytes(RECEIPT_BEACON))) return type(StoxReceiptBeacon).creationCode;
        if (key == keccak256(bytes(RECEIPT_VAULT_BEACON))) return type(StoxReceiptVaultBeacon).creationCode;
        if (key == keccak256(bytes(AUTHORIZER))) return type(StoxOffchainAssetReceiptVaultAuthorizerV1).creationCode;
        if (key == keccak256(bytes(PAYMENT_MINT_AUTHORIZER))) {
            return type(StoxOffchainAssetReceiptVaultPaymentMintAuthorizerV1).creationCode;
=======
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
>>>>>>> origin/main
        }
        revert("no released governance timelock");
    }

    function testCodeReleaseWithoutItsDependencyReverts() external {
        (DeploySuite memory timelock,) = firstTimelockRelease();
        assertEq(timelock.dependencies.length, 1);
        vm.expectRevert(
            abi.encodeWithSelector(
                UndeclaredDependency.selector, timelock.suite, timelock.dependencies[0].deployedAddress
            )
        );
        this.checkDeclarationWithoutTheFirstTimelockReleasesDependencies();
    }

    function checkDeclarationWithoutTheFirstTimelockReleasesDependencies() external view {
        DeployDeclaration memory d = declaration();
        (, uint256 index) = firstTimelockRelease();
        d.released[index].dependencies = new DeployDependency[](0);
        checkEmbeddedDeploymentsAreDependencies(d);
    }
}
