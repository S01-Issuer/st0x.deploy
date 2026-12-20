// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {LibConfigRegistry} from "rain-deploy-0.1.62/src/lib/LibConfigRegistry.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.62/src/lib/LibRegistryAuthority.sol";
import {
    INITIAL_ADMIN_VALUE_TYPE_HASH,
    LibOffchainAssetReceiptVaultInitialAdmin
} from "rain-vats-0.2.42/src/lib/LibOffchainAssetReceiptVaultInitialAdmin.sol";

error ZeroOrchestratorInitialAdmin();

/// @title LibStoxConfig
/// @notice st0x's bindings in rain-deploy's `ConfigRegistry` V5, all under the
/// root authority: the same account on every chain, so a consumer's creation
/// code is chain-invariant while each chain binds its own value.
library LibStoxConfig {
    /// @notice Preimage of `VAULT_BEACON_NAME`.
    string internal constant VAULT_BEACON_LABEL = "st0x.vault-beacon.v1";
    /// @notice `abi.encode(address)`: the beacon production tokens proxy.
    bytes32 internal constant VAULT_BEACON_NAME = keccak256(bytes(VAULT_BEACON_LABEL));

    /// @notice Preimage of `RECEIPT_BEACON_NAME`.
    string internal constant RECEIPT_BEACON_LABEL = "st0x.receipt-beacon.v1";
    /// @notice `abi.encode(address)`: the beacon production receipts proxy.
    bytes32 internal constant RECEIPT_BEACON_NAME = keccak256(bytes(RECEIPT_BEACON_LABEL));

    /// @notice Preimage of `WRAPPER_BEACON_NAME`.
    string internal constant WRAPPER_BEACON_LABEL = "st0x.wrapper-beacon.v1";
    /// @notice `abi.encode(address)`: the beacon production wrappers proxy.
    bytes32 internal constant WRAPPER_BEACON_NAME = keccak256(bytes(WRAPPER_BEACON_LABEL));

    /// @notice `abi.encode(OffchainAssetReceiptVaultRbacV1)`: the RBAC US
    /// production tokens initialize with.
    bytes32 internal constant RBAC_US_NAME = keccak256("st0x.rbac.us.v1");

    /// @notice `abi.encode(OffchainAssetReceiptVaultRbacV1)`: the RBAC EU
    /// production tokens initialize with.
    bytes32 internal constant RBAC_EU_NAME = keccak256("st0x.rbac.eu.v1");

    /// @notice `abi.encode(address)`: the orchestrator's beacon.
    bytes32 internal constant ORCHESTRATOR_BEACON_NAME = keccak256("st0x.orchestrator-beacon.v2");

    /// @notice `abi.encode(address)`: the initial owner every st0x beacon is
    /// constructed with, read once in its constructor; ownership moves on-chain
    /// after.
    bytes32 internal constant BEACON_INITIAL_OWNER_NAME = keccak256("st0x.beacon-initial-owner.v1");

    /// @notice The bound beacon initial owner. Reverts `NameNotRegistered` where
    /// it is unbound.
    /// @return The beacon initial owner.
    function beaconInitialOwner() internal view returns (address) {
        // slither-disable-next-line unused-return
        (bytes memory value,) = LibConfigRegistry.resolve(
            LibRegistryAuthority.ROOT_AUTHORITY, BEACON_INITIAL_OWNER_NAME, keccak256("address")
        );
        return abi.decode(value, (address));
    }

    /// @notice `abi.encode(address)`: the timelock's initial proposer and
    /// canceller, read once at its construction.
    bytes32 internal constant TIMELOCK_INITIAL_PROPOSER_NAME = keccak256("st0x.timelock-initial-proposer.v1");

    /// @return The timelock's initial proposer; reverts while unbound.
    function timelockInitialProposer() internal view returns (address) {
        // slither-disable-next-line unused-return
        (bytes memory value,) = LibConfigRegistry.resolve(
            LibRegistryAuthority.ROOT_AUTHORITY, TIMELOCK_INITIAL_PROPOSER_NAME, keccak256("address")
        );
        return abi.decode(value, (address));
    }

    /// @notice `abi.encode(address)`: the authoriser clone's initial admin,
    /// read once at its initialize.
    bytes32 internal constant AUTHORISER_INITIAL_ADMIN_NAME = keccak256("st0x.authoriser-initial-admin.v1");

    /// @notice The authoriser clone's initial admin, decoded as the clone's
    /// `initialize` decodes it. Reverts while unbound, and
    /// `NonCanonicalInitialAdmin` unless the value is one canonical address word.
    /// @return The authoriser initial admin.
    function authoriserInitialAdmin() internal view returns (address) {
        // slither-disable-next-line unused-return
        (bytes memory value,) = LibConfigRegistry.resolve(
            LibRegistryAuthority.ROOT_AUTHORITY, AUTHORISER_INITIAL_ADMIN_NAME, INITIAL_ADMIN_VALUE_TYPE_HASH
        );
        return LibOffchainAssetReceiptVaultInitialAdmin.decodeCanonical(
            LibRegistryAuthority.ROOT_AUTHORITY, AUTHORISER_INITIAL_ADMIN_NAME, value
        );
    }

    /// @notice `abi.encode(address)`: the orchestrator's initial admin,
    /// read once in its `initialize`.
    bytes32 internal constant ORCHESTRATOR_INITIAL_ADMIN_NAME = keccak256("st0x.orchestrator-initial-admin.v1");

    /// @notice The orchestrator's initial admin bound under
    /// `ORCHESTRATOR_INITIAL_ADMIN_NAME`. Reverts when the registry is absent
    /// or the binding is unset, not an `address`, or zero.
    function orchestratorInitialAdmin() internal view returns (address) {
        // slither-disable-next-line unused-return
        (bytes memory value,) = LibConfigRegistry.resolve(
            LibRegistryAuthority.ROOT_AUTHORITY, ORCHESTRATOR_INITIAL_ADMIN_NAME, keccak256("address")
        );
        address admin = abi.decode(value, (address));
        if (admin == address(0)) revert ZeroOrchestratorInitialAdmin();
        return admin;
    }
}
