// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {DeployDependency, NetworkDependency} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";

import {LibStoxBeaconPerNetwork} from "../../src/lib/LibStoxBeaconPerNetwork.sol";
import {LibStoxDeployNetworks} from "../../src/lib/LibStoxDeployNetworks.sol";

library LibTestBeaconPlacement {
    /// Asserts `deps[offset + i]` is `beaconPlacement` at `slot` on deployment network `i` only, for every network.
    function assertBeaconPlacements(Vm vm, NetworkDependency[] memory deps, uint256 offset, uint256 slot)
        internal
        pure
    {
        string[] memory networks = LibStoxDeployNetworks.deploymentNetworks();
        uint256[] memory ids = LibStoxBeaconPerNetwork.chainIds();
        for (uint256 i = 0; i < networks.length; i++) {
            NetworkDependency memory placement = deps[offset + i];
            DeployDependency memory expected = LibStoxBeaconPerNetwork.beaconPlacement(ids[i], slot);
            vm.assertEq(placement.networks.length, 1, networks[i]);
            vm.assertEq(placement.networks[0], networks[i], networks[i]);
            vm.assertEq(placement.dependency.deployedAddress, expected.deployedAddress, networks[i]);
            vm.assertEq(placement.dependency.codeHash, expected.codeHash, networks[i]);
        }
    }
}
