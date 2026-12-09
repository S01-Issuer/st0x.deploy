// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
<<<<<<< HEAD
import {LibConfigRegistry} from "rain-deploy-0.1.56/src/lib/LibConfigRegistry.sol";
import {LibRainDeploy} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
=======
import {LibConfigRegistry} from "rain-deploy-0.1.56/src/lib/LibConfigRegistry.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.56/src/lib/LibRegistryAuthority.sol";
>>>>>>> origin/main

import {LibBeaconInvariants} from "../../src/lib/LibBeaconInvariants.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibTestConfigRegistryDelegates} from "./LibTestConfigRegistryDelegates.sol";
<<<<<<< HEAD
import {LibTestOrchestratorDeploy} from "./LibTestOrchestratorDeploy.sol";
=======
>>>>>>> origin/main

/// @title LibTestOrchestratorConfigBind
/// @notice The orchestrator config bind's ConfigRegistry state on a fork.
library LibTestOrchestratorConfigBind {
    /// @notice The root approves `safe` unscoped, as on chain.
    function approveSafe(Vm vm, address safe) internal {
        LibTestConfigRegistryDelegates.approveUnscoped(vm, safe);
    }

<<<<<<< HEAD
    /// @notice The active chain's live orchestrator beacon, built unless the
    /// chain has it.
    function deployBeacon(Vm vm) internal {
        LibRainDeploy.etchZoltuFactory(vm);
        LibTestOrchestratorDeploy.deployBeacon(vm);
    }

    /// @notice Deploys the governance timelock with `safe` as its proposer,
    /// then the live orchestrator beacon.
    function deployTargets(Vm vm, address safe) internal {
        LibTestBeaconInitialOwnerBind.deployTimelock(vm, safe);
        deployBeacon(vm);
=======
    /// @notice The chain's live orchestrator beacon.
    function liveBeacon() internal view returns (address) {
        return
            LibBeaconInvariants.prodDerivedBeaconsForChainId(
                block.chainid
            )[LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX];
    }

    /// @notice The pinned runtime codehash of the chain's live orchestrator
    /// beacon.
    function liveBeaconCodehash() internal view returns (bytes32) {
        return LibBeaconInvariants.prodBeaconCodehashesForChainId(
            block.chainid
        )[LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX];
>>>>>>> origin/main
    }

    /// @notice The active chain's live orchestrator beacon.
    function liveBeacon() internal view returns (address) {
        return LibBeaconInvariants.prodBeaconsForChainId(block.chainid)[LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX];
    }

    /// @notice The bound orchestrator beacon.
    function boundBeacon() internal view returns (address) {
        (bytes memory value,) = LibConfigRegistry.resolve(
            LibRegistryAuthority.ROOT_AUTHORITY, LibStoxConfig.ORCHESTRATOR_BEACON_NAME, keccak256("address")
        );
        return abi.decode(value, (address));
    }
}
