// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.43/src/interface/IConfigRegistryV5.sol";
import {LibConfigRegistryDeploy} from "rain-deploy-0.1.43/src/lib/LibConfigRegistryDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.43/src/lib/LibRegistryAuthority.sol";

import {LibStoxConfig} from "../../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "../../lib/LibTestDeploy.sol";
import {LibStoxConfigHarness} from "./LibStoxConfigHarness.sol";

contract LibStoxConfigTest is Test {
    LibStoxConfigHarness internal harness;

    function setUp() external {
        harness = new LibStoxConfigHarness();
        LibTestDeploy.etchConfigRegistry(vm);
    }

    function testBindingNamesAreDistinct() external pure {
        bytes32[10] memory names = [
            LibStoxConfig.VAULT_BEACON_NAME,
            LibStoxConfig.RECEIPT_BEACON_NAME,
            LibStoxConfig.WRAPPER_BEACON_NAME,
            LibStoxConfig.RBAC_US_NAME,
            LibStoxConfig.RBAC_EU_NAME,
            LibStoxConfig.ORCHESTRATOR_BEACON_NAME,
            LibStoxConfig.BEACON_INITIAL_OWNER_NAME,
            LibStoxConfig.TIMELOCK_INITIAL_PROPOSER_NAME,
            LibStoxConfig.AUTHORISER_INITIAL_ADMIN_NAME,
            LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME
        ];
        for (uint256 i = 0; i < names.length; i++) {
            for (uint256 j = i + 1; j < names.length; j++) {
                assertNotEq(names[i], names[j]);
            }
        }
    }

    function testFuzzBeaconInitialOwnerFollowsBinding(address first, address second) external {
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.BEACON_INITIAL_OWNER_NAME,
            "address",
            abi.encode(first)
        );
        assertEq(harness.beaconInitialOwner(), first);
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.BEACON_INITIAL_OWNER_NAME,
            "address",
            abi.encode(second)
        );
        assertEq(harness.beaconInitialOwner(), second);
    }

    function testBeaconInitialOwnerUnboundReverts() external {
        vm.expectRevert(
            abi.encodeWithSelector(
                IConfigRegistryV5.NameNotRegistered.selector,
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.BEACON_INITIAL_OWNER_NAME
            )
        );
        harness.beaconInitialOwner();
    }

    function testFuzzBeaconInitialOwnerIgnoresOtherAuthority(address authority, address owner) external {
        vm.assume(authority != LibRegistryAuthority.ROOT_AUTHORITY);
        vm.prank(authority);
        IConfigRegistryV5(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS)
            .registerV5(authority, LibStoxConfig.BEACON_INITIAL_OWNER_NAME, "address", abi.encode(owner), "");
        vm.expectRevert(
            abi.encodeWithSelector(
                IConfigRegistryV5.NameNotRegistered.selector,
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.BEACON_INITIAL_OWNER_NAME
            )
        );
        harness.beaconInitialOwner();
    }

    function testFuzzBeaconInitialOwnerIgnoresOtherName(bytes32 name, address owner) external {
        vm.assume(name != LibStoxConfig.BEACON_INITIAL_OWNER_NAME);
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        IConfigRegistryV5(LibConfigRegistryDeploy.CONFIG_REGISTRY_DEPLOYED_ADDRESS)
            .registerV5(LibRegistryAuthority.ROOT_AUTHORITY, name, "address", abi.encode(owner), "");
        vm.expectRevert(
            abi.encodeWithSelector(
                IConfigRegistryV5.NameNotRegistered.selector,
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.BEACON_INITIAL_OWNER_NAME
            )
        );
        harness.beaconInitialOwner();
    }
}
