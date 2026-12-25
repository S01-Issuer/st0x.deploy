// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";

import {
    LibBeaconUpgrade,
    BeaconRepoint,
    BeaconNotUpgraded,
    BeaconUpgradeMetadataMismatch,
    BeaconUpgradeMetadataLengthMismatch
} from "../../../src/lib/LibBeaconUpgrade.sol";
import {TokenInstance} from "../../../src/lib/LibTokenInvariants.sol";
import {MetadataImplementation} from "../../concrete/MetadataImplementation.sol";
import {LocalBeaconRepointFixture} from "./LocalBeaconRepointFixture.sol";

contract LibBeaconUpgradeExecutedTest is LocalBeaconRepointFixture {
    /// `metadata` reads vault name, vault symbol, wrapper name, wrapper
    /// symbol per token, and `metadataToken` names the account each index
    /// was read from.
    function testMetadataIsNameThenSymbolPerVaultThenWrapper() external view {
        TokenInstance[] memory instances = tokens();
        string[] memory values = LibBeaconUpgrade.metadata(instances);
        assertEq(values.length, 8, "length");
        for (uint256 i = 0; i < 4; i++) {
            assertEq(values[i * 2], names[i], "name");
            assertEq(values[i * 2 + 1], symbols[i], "symbol");
            assertEq(LibBeaconUpgrade.metadataToken(instances, i * 2), proxies[i], "name token");
            assertEq(LibBeaconUpgrade.metadataToken(instances, i * 2 + 1), proxies[i], "symbol token");
        }
    }

    /// Every beacon on its target with no name or symbol moved passes.
    function testExecutedPassesEveryBeaconOnItsTarget() external {
        BeaconRepoint memory beaconRepoint = repoint();
        string[] memory before = LibBeaconUpgrade.metadata(tokens());
        moveEveryBeacon(beaconRepoint);
        harness.callAssertExecuted(beaconRepoint, tokens(), before);
    }

    /// Every beacon is checked to serve its target.
    function testExecutedRefusesABeaconOffItsTarget() external {
        BeaconRepoint memory beaconRepoint = repoint();
        string[] memory before = LibBeaconUpgrade.metadata(tokens());
        for (uint256 i = 0; i < 4; i++) {
            uint256 snapshot = vm.snapshotState();
            moveEveryBeacon(beaconRepoint);
            vm.prank(address(timelock));
            UpgradeableBeacon(beacons[i]).upgradeTo(froms[i]);
            vm.expectRevert(abi.encodeWithSelector(BeaconNotUpgraded.selector, beacons[i], tos[i], froms[i]));
            harness.callAssertExecuted(beaconRepoint, tokens(), before);
            vm.revertToState(snapshot);
        }
    }

    /// Nothing executed: the first move is the one refused.
    function testExecutedRefusesAnUnexecutedRepoint() external {
        BeaconRepoint memory beaconRepoint = repoint();
        string[] memory before = LibBeaconUpgrade.metadata(tokens());
        vm.expectRevert(abi.encodeWithSelector(BeaconNotUpgraded.selector, beacons[0], tos[0], froms[0]));
        harness.callAssertExecuted(beaconRepoint, tokens(), before);
    }

    /// Every vault's and wrapper's name and symbol is checked, and the
    /// refusal names the account whose value moved.
    function testExecutedRefusesMovedMetadata() external {
        string[] memory before = LibBeaconUpgrade.metadata(tokens());
        for (uint256 i = 0; i < 4; i++) {
            for (uint256 field = 0; field < 2; field++) {
                uint256 snapshot = vm.snapshotState();
                string memory movedName = field == 0 ? string.concat(names[i], " moved") : names[i];
                string memory movedSymbol = field == 1 ? string.concat(symbols[i], "X") : symbols[i];
                BeaconRepoint memory beaconRepoint = repoint();
                beaconRepoint.moves[i].to = address(new MetadataImplementation(movedName, movedSymbol));
                moveEveryBeacon(beaconRepoint);
                vm.expectRevert(
                    abi.encodeWithSelector(
                        BeaconUpgradeMetadataMismatch.selector,
                        proxies[i],
                        field == 0 ? names[i] : symbols[i],
                        field == 0 ? movedName : movedSymbol
                    )
                );
                harness.callAssertExecuted(beaconRepoint, tokens(), before);
                vm.revertToState(snapshot);
            }
        }
    }

    /// An expected array one value short is refused for its length.
    function testExecutedRefusesShorterExpectedMetadata() external {
        BeaconRepoint memory beaconRepoint = repoint();
        string[] memory before = LibBeaconUpgrade.metadata(tokens());
        string[] memory expected = new string[](before.length - 1);
        for (uint256 i = 0; i < expected.length; i++) {
            expected[i] = before[i];
        }
        moveEveryBeacon(beaconRepoint);
        vm.expectRevert(
            abi.encodeWithSelector(BeaconUpgradeMetadataLengthMismatch.selector, before.length - 1, before.length)
        );
        harness.callAssertExecuted(beaconRepoint, tokens(), expected);
    }

    /// An expected array one value long is refused for its length.
    function testExecutedRefusesLongerExpectedMetadata() external {
        BeaconRepoint memory beaconRepoint = repoint();
        string[] memory before = LibBeaconUpgrade.metadata(tokens());
        string[] memory expected = new string[](before.length + 1);
        for (uint256 i = 0; i < before.length; i++) {
            expected[i] = before[i];
        }
        expected[before.length] = "Extra";
        moveEveryBeacon(beaconRepoint);
        vm.expectRevert(
            abi.encodeWithSelector(BeaconUpgradeMetadataLengthMismatch.selector, before.length + 1, before.length)
        );
        harness.callAssertExecuted(beaconRepoint, tokens(), expected);
    }

    /// The last expected value is checked, and the refusal names the wrapper it was read from.
    function testExecutedRefusesExpectedMetadataDifferingInItsLastValue() external {
        BeaconRepoint memory beaconRepoint = repoint();
        string[] memory expected = LibBeaconUpgrade.metadata(tokens());
        uint256 last = expected.length - 1;
        expected[last] = string.concat(symbols[3], "X");
        moveEveryBeacon(beaconRepoint);
        vm.expectRevert(
            abi.encodeWithSelector(BeaconUpgradeMetadataMismatch.selector, proxies[3], expected[last], symbols[3])
        );
        harness.callAssertExecuted(beaconRepoint, tokens(), expected);
    }
}
