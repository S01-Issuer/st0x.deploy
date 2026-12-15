// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {ExternalDeployment} from "rain-deploy-0.1.61/src/abstract/RainDeploySuitesBase.sol";
import {LazyBytes, LazyKeyOutOfRange} from "rain-deploy-0.1.61/src/lib/LibLazyBytes.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    BYTECODE_HASH as CLONE_FACTORY_V8_CODEHASH,
    RUNTIME_CODE as CLONE_FACTORY_V8_RUNTIME_CODE
} from "rain-factory-deploy-0.2.28/src/generated/0_2_5/CloneFactory.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    BYTECODE_HASH as CONFIG_REGISTRY_CODEHASH,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "rain-deploy-0.1.61/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_ADDRESS,
    BYTECODE_HASH as CLONE_FACTORY_CODEHASH,
    RUNTIME_CODE as CLONE_FACTORY_RUNTIME_CODE
} from "rain-factory-deploy-0.2.28/src/generated/0_1_15/CloneFactory.sol";
import {
    DEPLOYED_ADDRESS as TOFU_DECIMALS_ADDRESS,
    BYTECODE_HASH as TOFU_DECIMALS_CODEHASH,
    RUNTIME_CODE as TOFU_DECIMALS_RUNTIME_CODE
} from "rain-tofu-erc20-decimals-deploy-0.1.10/src/generated/0_1_0/TOFUTokenDecimals.sol";
import {LibBeaconInvariants} from "./LibBeaconInvariants.sol";
import {LibProdDeployV1} from "./LibProdDeployV1.sol";
import {LibProdDeployV4} from "../generated/LibProdDeployV4.sol";

/// @title LibStoxExternalDeployments
/// @notice Dependencies no suite deploys: Base's V1 beacons were created by a constructor outside every suite.
library LibStoxExternalDeployments {
    /// @return The external deployments.
    function deployments() internal pure returns (ExternalDeployment[] memory) {
        ExternalDeployment[] memory externals = new ExternalDeployment[](7);
        externals[0] = ExternalDeployment(CLONE_FACTORY_ADDRESS, CLONE_FACTORY_CODEHASH, LazyBytes(runtimeCode, 0));
        externals[1] = ExternalDeployment(TOFU_DECIMALS_ADDRESS, TOFU_DECIMALS_CODEHASH, LazyBytes(runtimeCode, 1));
        externals[2] =
            ExternalDeployment(CLONE_FACTORY_V8_ADDRESS, CLONE_FACTORY_V8_CODEHASH, LazyBytes(runtimeCode, 2));
        externals[3] = ExternalDeployment(CONFIG_REGISTRY_ADDRESS, CONFIG_REGISTRY_CODEHASH, LazyBytes(runtimeCode, 3));
        externals[4] = ExternalDeployment(
            LibProdDeployV1.STOX_RECEIPT_BEACON_V1,
            LibBeaconInvariants.UPGRADEABLE_BEACON_CODEHASH,
            LazyBytes(runtimeCode, 4)
        );
        externals[5] = ExternalDeployment(
            LibProdDeployV1.STOX_RECEIPT_VAULT_BEACON_V1,
            LibBeaconInvariants.UPGRADEABLE_BEACON_CODEHASH,
            LazyBytes(runtimeCode, 5)
        );
        externals[6] = ExternalDeployment(
            LibProdDeployV1.STOX_WRAPPED_TOKEN_VAULT_BEACON_V1,
            LibBeaconInvariants.UPGRADEABLE_BEACON_CODEHASH,
            LazyBytes(runtimeCode, 6)
        );
        return externals;
    }

    /// @param i The index into `deployments`.
    /// @return That deployment's runtime code.
    function runtimeCode(uint256 i) internal pure returns (bytes memory) {
        if (i == 0) return CLONE_FACTORY_RUNTIME_CODE;
        if (i == 1) return TOFU_DECIMALS_RUNTIME_CODE;
        if (i == 2) return CLONE_FACTORY_V8_RUNTIME_CODE;
        if (i == 3) return CONFIG_REGISTRY_RUNTIME_CODE;
        if (i < 7) return LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_BEACON_RUNTIME_CODE_0_1_1;
        revert LazyKeyOutOfRange(i);
    }
}
