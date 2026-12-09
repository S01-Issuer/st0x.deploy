// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Safe} from "safe-global-safe-smart-account-1.4.1-3/contracts/Safe.sol";
import {SafeBundleScript} from "rain-deploy-0.1.57/src/abstract/SafeBundleScript.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.57/src/interface/IConfigRegistryV5.sol";
import {LibConfigRegistry} from "rain-deploy-0.1.57/src/lib/LibConfigRegistry.sol";
import {LibConfigRegistryDeploy} from "rain-deploy-0.1.57/src/generated/LibConfigRegistryDeploy.sol";
import {ConfigBinding} from "rain-deploy-0.1.57/src/lib/LibConfigRegistryRegister.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.57/src/lib/LibRegistryAuthority.sol";
import {LibRegistryDelegates} from "rain-deploy-0.1.57/src/lib/LibRegistryDelegates.sol";
import {SafeTx} from "rain-deploy-0.1.57/src/lib/LibSafeTx.sol";

import {StoxSafeBundleScript} from "../src/abstract/StoxSafeBundleScript.sol";
import {IStoxScript, ScriptDeclaration} from "../src/interface/IStoxScript.sol";
import {LibRootConfigBinding} from "../src/lib/LibRootConfigBinding.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibStoxConfig} from "../src/lib/LibStoxConfig.sol";
import {LibStoxMigrations} from "../src/lib/LibStoxMigrations.sol";
import {LibTimelockInvariants} from "../src/lib/LibTimelockInvariants.sol";

/// @notice The root authority has not approved the Safe to bind the
/// authoriser initial admin.
/// @param safe The Safe.
error SafeNotAuthoriserInitialAdminDelegate(address safe);

/// @notice After the bundle, `LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME` is
/// not bound under the root to the chain's governance timelock.
/// @param value The bound value.
/// @param registeredAt When it was bound.
error AuthoriserInitialAdminBindingMismatch(bytes value, uint256 registeredAt);

/// @notice This script's declaration on the root line, after the orchestrator
/// config binding.
/// @return The declaration.
function bindAuthoriserInitialAdminDeclaration() pure returns (ScriptDeclaration memory) {
    return ScriptDeclaration({
        id: LibStoxMigrations.BIND_AUTHORISER_INITIAL_ADMIN,
        onto: LibStoxMigrations.BIND_ORCHESTRATOR_CONFIG,
        history: false
    });
}

/// @title BindAuthoriserInitialAdmin
/// @notice Authors the per-chain Safe bundle that binds
/// `LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME` under the root authority to
/// `LibTimelockInvariants.timelockForChainId(block.chainid)`, as the root's
/// approved delegate, unless it is already bound to it, and records it. A
/// name bound to any other value is refused.
contract BindAuthoriserInitialAdmin is StoxSafeBundleScript, IStoxScript {
    /// @inheritdoc IStoxScript
    function declaration(uint256) external pure returns (ScriptDeclaration memory) {
        return bindAuthoriserInitialAdminDeclaration();
    }

    /// @inheritdoc SafeBundleScript
    function bundleName() internal pure override returns (string memory) {
        return "ST0x: bind the authoriser initial admin";
    }

    /// @inheritdoc SafeBundleScript
    function artifactPath() internal view virtual override returns (string memory) {
        return string.concat("out/20261130-bind-authoriser-initial-admin-", vm.toString(block.chainid), ".json");
    }

    /// @inheritdoc SafeBundleScript
    function safe() internal view override returns (Safe) {
        return Safe(payable(LibSafeInvariants.safeForChainId(block.chainid)));
    }

    /// @inheritdoc SafeBundleScript
    function preflight() internal view override {
        LibConfigRegistry.checkCodeHash();
        address chainSafe = LibSafeInvariants.assertActiveChainTokenOwnerSafe(block.chainid);
        LibTimelockInvariants.assertTimelockState(LibTimelockInvariants.timelockForChainId(block.chainid), chainSafe);

        LibStoxMigrations.assertNext(bindAuthoriserInitialAdminDeclaration(), chainSafe);
        if (!LibRootConfigBinding.needsBinding(LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME, timelockBinding())) return;
        IConfigRegistryV5 registry = IConfigRegistryV5(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS);
        if (!LibRegistryDelegates.approved(
                registry, LibRegistryAuthority.ROOT_AUTHORITY, LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME, chainSafe
            )) {
            revert SafeNotAuthoriserInitialAdminDelegate(chainSafe);
        }
    }

    /// @notice The chain's governance timelock as an `address`.
    function timelockBinding() internal view returns (ConfigBinding memory) {
        return ConfigBinding("", "address", abi.encode(LibTimelockInvariants.timelockForChainId(block.chainid)), "");
    }

    /// @inheritdoc SafeBundleScript
    function authorBundle() internal view override returns (SafeTx[] memory) {
        if (!LibRootConfigBinding.needsBinding(LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME, timelockBinding())) {
            return LibStoxMigrations.recordOnlyBundle(bindAuthoriserInitialAdminDeclaration());
        }
        SafeTx[] memory txs = new SafeTx[](2);
        txs[0] = LibRootConfigBinding.registerTx(LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME, timelockBinding());
        txs[1] = LibStoxMigrations.recordTx(bindAuthoriserInitialAdminDeclaration());
        return txs;
    }

    /// @inheritdoc SafeBundleScript
    function assertPostState() internal view override {
        (bool isBound, bytes memory value, uint256 registeredAt) =
            LibRootConfigBinding.bound(LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME, timelockBinding());
        if (!isBound) revert AuthoriserInitialAdminBindingMismatch(value, registeredAt);
        LibStoxMigrations.assertRecorded(bindAuthoriserInitialAdminDeclaration());
        LibSafeInvariants.assertTokenOwnerSafePolicy(safe());
    }
}
