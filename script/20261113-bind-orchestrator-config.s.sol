// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeBundleScript} from "rain-deploy-0.1.43/src/abstract/SafeBundleScript.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.43/src/interface/IConfigRegistryV5.sol";
import {LibConfigRegistry} from "rain-deploy-0.1.43/src/lib/LibConfigRegistry.sol";
import {LibConfigRegistryDeploy} from "rain-deploy-0.1.43/src/lib/LibConfigRegistryDeploy.sol";
import {ConfigBinding} from "rain-deploy-0.1.43/src/lib/LibConfigRegistryRegister.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.43/src/lib/LibRegistryAuthority.sol";
import {LibRegistryDelegates} from "rain-deploy-0.1.43/src/lib/LibRegistryDelegates.sol";
import {SafeTx} from "rain-deploy-0.1.43/src/lib/LibSafeTx.sol";

import {StoxSafeBundleScript} from "../src/abstract/StoxSafeBundleScript.sol";
import {IStoxScript, ScriptDeclaration} from "../src/interface/IStoxScript.sol";
import {LibProdDeployCurrent} from "../src/generated/LibProdDeployCurrent.sol";
import {LibProdOrchestratorParams} from "../src/lib/LibProdOrchestratorParams.sol";
import {LibRootConfigBinding} from "../src/lib/LibRootConfigBinding.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibStoxConfig} from "../src/lib/LibStoxConfig.sol";
import {LibStoxMigrations} from "../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../src/lib/LibTimelockInvariants.sol";

/// @notice The orchestrator beacon has code that is not its pinned runtime
/// codehash.
/// @param beacon The beacon.
/// @param expected The pinned codehash.
/// @param actual The codehash on chain.
error OrchestratorBeaconCodehashMismatch(address beacon, bytes32 expected, bytes32 actual);

/// @notice The root authority has not approved the Safe to bind an
/// orchestrator config name.
/// @param name The name.
/// @param safe The Safe.
error SafeNotOrchestratorConfigDelegate(bytes32 name, address safe);

/// @notice After the bundle, an orchestrator config name is not bound to its
/// expected value.
/// @param name The name.
/// @param value The bound value.
/// @param registeredAt When it was bound.
error OrchestratorConfigBindingMismatch(bytes32 name, bytes value, uint256 registeredAt);

/// @notice This script's declaration on the root line, after the tQSEP
/// migration.
/// @return The declaration.
function bindOrchestratorConfigDeclaration() pure returns (ScriptDeclaration memory) {
    return ScriptDeclaration({
        id: LibStoxMigrations.BIND_ORCHESTRATOR_CONFIG,
        onto: LibStoxMigrations.QSEP_SET_FLEET_AUTHORISER,
        history: false
    });
}

/// @title BindOrchestratorConfig
/// @notice Authors the per-chain Safe bundle that binds
/// `LibStoxConfig.ORCHESTRATOR_BEACON_NAME` to the orchestrator proxy's beacon
/// and `LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME` to
/// `LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK` under the root authority, as
/// the root's approved delegate, each unless already bound to it, and records it. Refuses a name
/// bound to anything else.
contract BindOrchestratorConfig is StoxSafeBundleScript, IStoxScript {
    /// @inheritdoc IStoxScript
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return bindOrchestratorConfigDeclaration();
    }

    /// @inheritdoc SafeBundleScript
    function bundleName() internal pure override returns (string memory) {
        return "ST0x: bind the orchestrator config";
    }

    /// @inheritdoc SafeBundleScript
    function artifactPath() internal view virtual override returns (string memory) {
        return string.concat("out/20261113-bind-orchestrator-config-", vm.toString(block.chainid), ".json");
    }

    /// @inheritdoc SafeBundleScript
    function safe() internal view override returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
    }

    /// @inheritdoc SafeBundleScript
    function preflight() internal view override {
        LibConfigRegistry.checkCodeHash();
        address chainSafe = LibSafeInvariants.assertActiveChainTokenOwnerSafe(block.chainid);
        if (LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK.code.length != 0) {
            LibTimelockInvariants.assertTimelockState(LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK, chainSafe);
        }
        address beacon = LibProdOrchestratorParams.orchestratorParams().beacon;
        if (beacon.code.length != 0 && beacon.codehash != LibProdDeployCurrent.ST0X_ORCHESTRATOR_BEACON_CODEHASH) {
            revert OrchestratorBeaconCodehashMismatch(
                beacon, LibProdDeployCurrent.ST0X_ORCHESTRATOR_BEACON_CODEHASH, beacon.codehash
            );
        }

        LibStoxMigrations.assertNext(bindOrchestratorConfigDeclaration(), chainSafe);
        if (LibRootConfigBinding.needsBinding(LibStoxConfig.ORCHESTRATOR_BEACON_NAME, beaconBinding())) {
            assertDelegate(LibStoxConfig.ORCHESTRATOR_BEACON_NAME, chainSafe);
        }
        if (LibRootConfigBinding.needsBinding(LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, initialAdminBinding())) {
            assertDelegate(LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, chainSafe);
        }
    }

    function assertDelegate(bytes32 name, address chainSafe) internal view {
        IConfigRegistryV5 registry = IConfigRegistryV5(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        if (!LibRegistryDelegates.approved(registry, LibRegistryAuthority.ROOT_AUTHORITY, name, chainSafe)) {
            revert SafeNotOrchestratorConfigDelegate(name, chainSafe);
        }
    }

    /// @notice The orchestrator proxy's beacon as an `address`.
    function beaconBinding() internal pure returns (ConfigBinding memory) {
        return ConfigBinding("", "address", abi.encode(LibProdOrchestratorParams.orchestratorParams().beacon), "");
    }

    /// @notice `LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK` as an `address`.
    function initialAdminBinding() internal pure returns (ConfigBinding memory) {
        return ConfigBinding("", "address", abi.encode(LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK), "");
    }

    /// @inheritdoc SafeBundleScript
    function authorBundle() internal view override returns (SafeTx[] memory) {
        bool bindBeacon = LibRootConfigBinding.needsBinding(LibStoxConfig.ORCHESTRATOR_BEACON_NAME, beaconBinding());
        bool bindInitialAdmin =
            LibRootConfigBinding.needsBinding(LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, initialAdminBinding());
        SafeTx[] memory txs = new SafeTx[]((bindBeacon ? 1 : 0) + (bindInitialAdmin ? 1 : 0) + 1);
        uint256 i = 0;
        if (bindBeacon) {
            txs[i++] = LibRootConfigBinding.registerTx(LibStoxConfig.ORCHESTRATOR_BEACON_NAME, beaconBinding());
        }
        if (bindInitialAdmin) {
            txs[i++] =
                LibRootConfigBinding.registerTx(LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, initialAdminBinding());
        }
        txs[i] = LibStoxMigrations.recordTx(bindOrchestratorConfigDeclaration());
        return txs;
    }

    function assertBound(bytes32 name, ConfigBinding memory binding) internal view {
        (bool isBound, bytes memory value, uint256 registeredAt) = LibRootConfigBinding.bound(name, binding);
        if (!isBound) revert OrchestratorConfigBindingMismatch(name, value, registeredAt);
    }

    /// @inheritdoc SafeBundleScript
    function assertPostState() internal view override {
        assertBound(LibStoxConfig.ORCHESTRATOR_BEACON_NAME, beaconBinding());
        assertBound(LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME, initialAdminBinding());
        LibStoxMigrations.assertRecorded(bindOrchestratorConfigDeclaration());
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe());
    }
}
