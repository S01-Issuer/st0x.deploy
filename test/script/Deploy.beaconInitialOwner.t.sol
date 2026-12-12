// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {IAccessControl} from "@openzeppelin-contracts-5.7.0/access/IAccessControl.sol";
import {DeploySuite} from "rain-deploy-0.1.57/src/abstract/RainDeploySuitesBase.sol";
import {BYTECODE_HASH as TIMELOCK_BYTECODE_HASH} from "rain-deploy-0.1.57/src/generated/0_1_18/TimelockController.sol";
import {SupportedNetwork} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.57/src/interface/IConfigRegistryV5.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.57/src/lib/LibRegistryAuthority.sol";
import {LibTimelockController} from "rain-deploy-0.1.57/src/lib/LibTimelockController.sol";
import {BeaconInitialOwnerMismatch} from "../../script/Deploy.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibLocalProdState} from "../lib/LibLocalProdState.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "../lib/LibTestDeploy.sol";
import {DeployPreDeployCheckHarness} from "./DeployPreDeployCheckHarness.sol";

contract DeployBeaconInitialOwnerTest is Test {
    DeployPreDeployCheckHarness internal harness;

    function setUp() external {
        harness = new DeployPreDeployCheckHarness();
        LibTestDeploy.etchConfigRegistry(vm);
    }

    function bindBeaconInitialOwner(address owner) internal {
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.BEACON_INITIAL_OWNER_NAME,
            "address",
            abi.encode(owner)
        );
    }

    function testBeaconsRefuseUnboundBeaconInitialOwner() external {
        DeploySuite[] memory beacons = harness.beaconSuites();
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            for (uint256 j = 0; j < beacons.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        IConfigRegistryV5.NameNotRegistered.selector,
                        LibRegistryAuthority.ROOT_AUTHORITY,
                        LibStoxConfig.BEACON_INITIAL_OWNER_NAME
                    )
                );
                harness.exposedPreDeployCheck(beacons[j], networks[i]);
            }
        }
    }

    /// The timelock is not deployed, so the binding refusal comes first.
    function testBeaconsRefuseOtherBoundBeaconInitialOwner(address bound) external {
        DeploySuite[] memory beacons = harness.beaconSuites();
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.assume(bound != LibTimelockInvariants.timelockForChainId(networks[i].chainId));
        }
        bindBeaconInitialOwner(bound);
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            for (uint256 j = 0; j < beacons.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        BeaconInitialOwnerMismatch.selector,
                        bound,
                        LibTimelockInvariants.timelockForChainId(networks[i].chainId)
                    )
                );
                harness.exposedPreDeployCheck(beacons[j], networks[i]);
            }
        }
    }

    /// Chains' timelocks differ, so a constant expectation would pass one of them here.
    function testBeaconsRefuseAnotherChainsTimelock() external {
        DeploySuite[] memory beacons = harness.beaconSuites();
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        uint256 refused = 0;
        for (uint256 i = 0; i < networks.length; i++) {
            address timelock = LibTimelockInvariants.timelockForChainId(networks[i].chainId);
            for (uint256 j = 0; j < networks.length; j++) {
                address other = LibTimelockInvariants.timelockForChainId(networks[j].chainId);
                if (other == timelock) {
                    continue;
                }
                vm.chainId(networks[i].chainId);
                bindBeaconInitialOwner(other);
                vm.expectRevert(abi.encodeWithSelector(BeaconInitialOwnerMismatch.selector, other, timelock));
                harness.exposedPreDeployCheck(beacons[0], networks[i]);
                refused++;
            }
        }
        assertTrue(refused > 0, "some chain's timelock differs from another's");
    }

    /// With each chain's timelock bound and deployed with the chain's Safe as proposer, every beacon passes.
    function testBeaconsAcceptEachChainsTimelock() external {
        DeploySuite[] memory beacons = harness.beaconSuites();
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            vm.chainId(networks[i].chainId);
            address timelock = LibLocalProdState.timelock(vm, networks[i].chainId);
            assertEq(timelock, LibTimelockInvariants.timelockForChainId(networks[i].chainId), "timelock pin");
            bindBeaconInitialOwner(timelock);
            for (uint256 j = 0; j < beacons.length; j++) {
                harness.exposedPreDeployCheck(beacons[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    /// With the binding right but no timelock at its address, the beacons are refused.
    function testBeaconsRefuseAnUndeployedGovernanceTimelock() external {
        DeploySuite[] memory beacons = harness.beaconSuites();
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            address timelock = LibTimelockInvariants.timelockForChainId(networks[i].chainId);
            bindBeaconInitialOwner(timelock);
            for (uint256 j = 0; j < beacons.length; j++) {
                vm.expectRevert(abi.encodeWithSelector(LibTimelockController.TimelockNotDeployed.selector, timelock));
                harness.exposedPreDeployCheck(beacons[j], networks[i]);
            }
        }
    }

    /// Other code at the governance timelock's address is refused, with its hash.
    function testBeaconsRefuseAGovernanceTimelockWithOtherCode(bytes memory code) external {
        vm.assume(code.length > 0 && code[0] != 0xef);
        vm.assume(keccak256(code) != TIMELOCK_BYTECODE_HASH);
        DeploySuite[] memory beacons = harness.beaconSuites();
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            address timelock = LibTimelockInvariants.timelockForChainId(networks[i].chainId);
            bindBeaconInitialOwner(timelock);
            vm.etch(timelock, code);
            vm.expectRevert(
                abi.encodeWithSelector(
                    LibTimelockController.TimelockCodehashMismatch.selector,
                    timelock,
                    TIMELOCK_BYTECODE_HASH,
                    keccak256(code)
                )
            );
            harness.exposedPreDeployCheck(beacons[0], networks[i]);
        }
    }

    /// A timelock with the pinned code whose proposer role the chain's Safe no longer holds is refused.
    function testBeaconsRefuseAGovernanceTimelockWithoutTheSafeAsProposer() external {
        DeploySuite[] memory beacons = harness.beaconSuites();
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            vm.chainId(networks[i].chainId);
            address timelock = LibLocalProdState.timelock(vm, networks[i].chainId);
            address safe = LibSafeInvariants.safeForChainId(networks[i].chainId);
            bindBeaconInitialOwner(timelock);
            vm.prank(timelock);
            IAccessControl(timelock).revokeRole(LibTimelockInvariants.TIMELOCK_PROPOSER_ROLE, safe);
            vm.expectRevert(
                abi.encodeWithSelector(
                    LibTimelockController.TimelockMissingRole.selector,
                    timelock,
                    LibTimelockInvariants.TIMELOCK_PROPOSER_ROLE,
                    safe
                )
            );
            harness.exposedPreDeployCheck(beacons[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    /// The binding check runs first: with the timelock missing too, an unbound owner is what the operator sees.
    function testBeaconsReportTheBindingBeforeTheTimelock() external {
        DeploySuite[] memory beacons = harness.beaconSuites();
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        vm.chainId(networks[0].chainId);
        vm.expectRevert(
            abi.encodeWithSelector(
                IConfigRegistryV5.NameNotRegistered.selector,
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.BEACON_INITIAL_OWNER_NAME
            )
        );
        harness.exposedPreDeployCheck(beacons[0], networks[0]);
    }
}
