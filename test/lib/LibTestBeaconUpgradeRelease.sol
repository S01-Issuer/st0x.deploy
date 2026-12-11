// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";

import {
    BEACON_UPGRADE_FACET,
    BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION,
    BEACON_UPGRADE_WRAPPED_TOKEN_VAULT_IMPLEMENTATION
} from "../../script/20261021-schedule-beacon-upgrade.s.sol";
import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";

/// @title LibTestBeaconUpgradeRelease
/// @notice The beacon upgrade's release on a fork that does not hold it yet.
library LibTestBeaconUpgradeRelease {
    /// @notice Etches the frozen runtime code of the facet, the vault and the wrapper at their pinned addresses, and
    /// the underlying snapshot root and shard the vault reads, frozen in 0.1.33.
    function plant(Vm vm) internal {
        vm.etch(BEACON_UPGRADE_FACET, LibProdDeployV4.STOX_CORPORATE_ACTIONS_FACET_RUNTIME_CODE_0_1_32);
        vm.etch(BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION, LibProdDeployV4.STOX_RECEIPT_VAULT_RUNTIME_CODE_0_1_32);
        vm.etch(
            BEACON_UPGRADE_WRAPPED_TOKEN_VAULT_IMPLEMENTATION,
            LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_RUNTIME_CODE_0_1_32
        );
        vm.etch(
            LibProdDeployV4.STOX_UNDERLYING_SNAPSHOT_SHARD_0_0_1_33,
            LibProdDeployV4.STOX_UNDERLYING_SNAPSHOT_SHARD_0_RUNTIME_CODE_0_1_33
        );
        vm.etch(
            LibProdDeployV4.STOX_UNDERLYING_SNAPSHOT_ROOT_0_1_33,
            LibProdDeployV4.STOX_UNDERLYING_SNAPSHOT_ROOT_RUNTIME_CODE_0_1_33
        );
    }
}
