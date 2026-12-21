// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.62/src/lib/LibRainDeploy.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.62/src/interface/IConfigRegistryV5.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.62/src/lib/LibRegistryAuthority.sol";
import {LibTimelockController} from "rain-deploy-0.1.62/src/lib/LibTimelockController.sol";
import {BeaconInitialOwnerMismatch} from "../../script/Deploy.sol";
import {LibProdDeployCurrent} from "../../src/generated/LibProdDeployCurrent.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "../lib/LibTestDeploy.sol";
import {DeployPreDeployCheckHarness} from "./DeployPreDeployCheckHarness.sol";

contract DeployBeaconInitialOwnerTest is Test {
    DeployPreDeployCheckHarness internal harness;

    function setUp() external {
        harness = new DeployPreDeployCheckHarness();
        LibTestDeploy.etchConfigRegistry(vm);
    }

    /// Deploys the chain's per-Safe governance timelock through the Zoltu factory, as its deploy does.
    function deployChainTimelock(uint256 chainId) internal returns (address) {
        LibRainDeploy.etchZoltuFactory(vm);
        address timelock = LibRainDeploy.deployZoltu(
            LibTimelockInvariants.timelockInitCode(LibSafeInvariants.safeForChainId(chainId))
        );
        assertEq(timelock, LibTimelockInvariants.timelockForChainId(chainId), "timelock pin");
        return timelock;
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
        string[] memory beacons = harness.beaconSuiteKeys();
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
        string[] memory beacons = harness.beaconSuiteKeys();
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

    /// The suite timelock is no chain's governance timelock, so binding it is refused everywhere.
    function testBeaconsRefuseTheSuiteTimelock() external {
        string[] memory beacons = harness.beaconSuiteKeys();
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        bindBeaconInitialOwner(LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK);
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            for (uint256 j = 0; j < beacons.length; j++) {
                vm.expectRevert(
                    abi.encodeWithSelector(
                        BeaconInitialOwnerMismatch.selector,
                        LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK,
                        LibTimelockInvariants.timelockForChainId(networks[i].chainId)
                    )
                );
                harness.exposedPreDeployCheck(beacons[j], networks[i]);
            }
        }
    }

    /// A chain refuses every other chain's timelock that differs from its own, even deployed and in its pinned state.
    function testBeaconsRefuseAnotherChainsTimelock() external {
        string[] memory beacons = harness.beaconSuiteKeys();
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        uint256 refused = 0;
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            address own = LibTimelockInvariants.timelockForChainId(networks[i].chainId);
            for (uint256 k = 0; k < networks.length; k++) {
                address other = LibTimelockInvariants.timelockForChainId(networks[k].chainId);
                if (other == own) continue;
                uint256 snapshot = vm.snapshotState();
                deployChainTimelock(networks[k].chainId);
                bindBeaconInitialOwner(other);
                for (uint256 j = 0; j < beacons.length; j++) {
                    vm.expectRevert(
                        abi.encodeWithSelector(
                            BeaconInitialOwnerMismatch.selector,
                            other,
                            LibTimelockInvariants.timelockForChainId(networks[i].chainId)
                        )
                    );
                    harness.exposedPreDeployCheck(beacons[j], networks[i]);
                }
                refused++;
                vm.revertToState(snapshot);
            }
        }
        assertGt(refused, 0, "chains with differing timelocks");
    }

    /// With the chain's own timelock bound and deployed with the chain's Safe as proposer, every beacon passes.
    function testBeaconsAcceptEachChainsOwnTimelock() external {
        string[] memory beacons = harness.beaconSuiteKeys();
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        assertGt(networks.length, 0, "networks");
        assertGt(beacons.length, 0, "beacons");
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            vm.chainId(networks[i].chainId);
            bindBeaconInitialOwner(deployChainTimelock(networks[i].chainId));
            for (uint256 j = 0; j < beacons.length; j++) {
                harness.exposedPreDeployCheck(beacons[j], networks[i]);
            }
            vm.revertToState(snapshot);
        }
    }

    /// With the binding right but no timelock at its address, the beacons are refused.
    function testBeaconsRefuseAnUndeployedGovernanceTimelock() external {
        string[] memory beacons = harness.beaconSuiteKeys();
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

    /// Other code at the chain's governance timelock address is refused, with its hash.
    function testBeaconsRefuseAGovernanceTimelockWithOtherCode(bytes memory code) external {
        vm.assume(code.length > 0 && code[0] != 0xef);
        string[] memory beacons = harness.beaconSuiteKeys();
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            address timelock = LibTimelockInvariants.timelockForChainId(networks[i].chainId);
            vm.assume(keccak256(code) != LibTimelockInvariants.timelockCodehash(timelock));
        }
        for (uint256 i = 0; i < networks.length; i++) {
            vm.chainId(networks[i].chainId);
            address timelock = LibTimelockInvariants.timelockForChainId(networks[i].chainId);
            bindBeaconInitialOwner(timelock);
            vm.etch(timelock, code);
            vm.expectRevert(
                abi.encodeWithSelector(
                    LibTimelockController.TimelockCodehashMismatch.selector,
                    timelock,
                    LibTimelockInvariants.timelockCodehash(timelock),
                    keccak256(code)
                )
            );
            harness.exposedPreDeployCheck(beacons[0], networks[i]);
        }
    }

    /// The chain's timelock code at its address but with another proposer than the chain's Safe is refused.
    function testBeaconsRefuseAGovernanceTimelockWithAnotherProposer(address proposer) external {
        SupportedNetwork[] memory networks = harness.deployNetworkConfigs();
        for (uint256 i = 0; i < networks.length; i++) {
            vm.assume(proposer != LibSafeInvariants.safeForChainId(networks[i].chainId));
        }
        vm.assume(proposer != address(0));
        string[] memory beacons = harness.beaconSuiteKeys();
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 snapshot = vm.snapshotState();
            vm.chainId(networks[i].chainId);
            address timelock = LibTimelockInvariants.timelockForChainId(networks[i].chainId);
            bindBeaconInitialOwner(timelock);
            vm.etch(timelock, LibTimelockInvariants.timelockInitCode(proposer));
            (bool success, bytes memory runtime) = timelock.call("");
            assertTrue(success, "constructor");
            vm.etch(timelock, runtime);
            vm.expectRevert(
                abi.encodeWithSelector(
                    LibTimelockController.TimelockMissingRole.selector,
                    timelock,
                    LibTimelockInvariants.TIMELOCK_PROPOSER_ROLE,
                    LibSafeInvariants.safeForChainId(networks[i].chainId)
                )
            );
            harness.exposedPreDeployCheck(beacons[0], networks[i]);
            vm.revertToState(snapshot);
        }
    }

    /// The binding check runs first: with the timelock missing too, an unbound owner is what the operator sees.
    function testBeaconsReportTheBindingBeforeTheTimelock() external {
        string[] memory beacons = harness.beaconSuiteKeys();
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
