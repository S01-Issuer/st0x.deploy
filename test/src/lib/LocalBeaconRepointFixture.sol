// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {BeaconProxy} from "@openzeppelin-contracts-5.7.0/proxy/beacon/BeaconProxy.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {TimelockController} from "@openzeppelin-contracts-5.7.0/governance/TimelockController.sol";
import {IERC20Metadata} from "@openzeppelin-contracts-5.7.0/token/ERC20/extensions/IERC20Metadata.sol";
import {MIGRATION_HEAD_GENESIS} from "rain-deploy-0.1.38/src/interface/IMigrationRegistryV5.sol";

import {BeaconRepoint, BeaconMove, TimelockCall, CodePin} from "../../../src/lib/LibBeaconUpgrade.sol";
import {ScriptDeclaration} from "../../../src/interface/IStoxScript.sol";
import {LibTimelockInvariants} from "../../../src/lib/LibTimelockInvariants.sol";
import {TokenInstance} from "../../../src/lib/LibTokenInvariants.sol";
import {LibTestRootLine} from "../../lib/LibTestRootLine.sol";
import {MetadataImplementation} from "../../concrete/MetadataImplementation.sol";
import {LibBeaconUpgradeHarness} from "./LibBeaconUpgradeHarness.sol";

/// @title LocalBeaconRepointFixture
/// @notice A `BeaconRepoint` unrelated to any production upgrade: four local
/// beacons owned by a local timelock, one per vault and wrapper of two
/// tokens, each moving to a new implementation answering the same metadata;
/// two probes; two required accounts; its own salt and a root-line record
/// onto genesis.
abstract contract LocalBeaconRepointFixture is Test {
    bytes32 internal constant SALT = keccak256("test.local-beacon-repoint");
    bytes32 internal constant RECORD = keccak256("test.local-beacon-repoint.record");

    LibBeaconUpgradeHarness internal harness;
    TimelockController internal timelock;
    address internal proposer;
    address[4] internal beacons;
    address[4] internal froms;
    address[4] internal tos;
    address[4] internal proxies;
    string[4] internal names;
    string[4] internal symbols;
    address[2] internal required;

    function setUp() public virtual {
        LibTestRootLine.etchRegistry(vm);
        harness = new LibBeaconUpgradeHarness();
        proposer = makeAddr("proposer");
        address[] memory proposers = new address[](1);
        proposers[0] = proposer;
        address[] memory executors = new address[](1);
        executors[0] = address(0);
        timelock = new TimelockController(LibTimelockInvariants.TIMELOCK_MIN_DELAY, proposers, executors, address(0));
        LibTestRootLine.approve(vm, address(timelock));

        names = ["Vault A", "Wrapper A", "Vault B", "Wrapper B"];
        symbols = ["VA", "WA", "VB", "WB"];
        for (uint256 i = 0; i < 4; i++) {
            froms[i] = address(new MetadataImplementation(names[i], symbols[i]));
            tos[i] = address(new MetadataImplementation(names[i], symbols[i]));
            beacons[i] = address(new UpgradeableBeacon(froms[i], address(timelock)));
            proxies[i] = address(new BeaconProxy(beacons[i], ""));
        }
        required[0] = address(new MetadataImplementation("Required 0", "R0"));
        required[1] = address(new MetadataImplementation("Required 1", "R1"));
    }

    function tokens() internal view returns (TokenInstance[] memory) {
        TokenInstance[] memory instances = new TokenInstance[](2);
        instances[0] = TokenInstance({
            underlying: "A", receipt: address(0), receiptVault: proxies[0], wrappedTokenVault: proxies[1]
        });
        instances[1] = TokenInstance({
            underlying: "B", receipt: address(0), receiptVault: proxies[2], wrappedTokenVault: proxies[3]
        });
        return instances;
    }

    function repoint() internal view returns (BeaconRepoint memory) {
        BeaconMove[] memory moves = new BeaconMove[](4);
        for (uint256 i = 0; i < 4; i++) {
            moves[i] = BeaconMove({
                beacon: beacons[i],
                beaconCodehash: beacons[i].codehash,
                from: froms[i],
                to: tos[i],
                toCodehash: tos[i].codehash
            });
        }
        TimelockCall[] memory probes = new TimelockCall[](2);
        probes[0] = TimelockCall({target: proxies[0], payload: abi.encodeCall(IERC20Metadata.name, ())});
        probes[1] = TimelockCall({target: proxies[3], payload: abi.encodeCall(IERC20Metadata.symbol, ())});
        CodePin[] memory requiredCode = new CodePin[](2);
        requiredCode[0] = CodePin({account: required[0], codehash: required[0].codehash});
        requiredCode[1] = CodePin({account: required[1], codehash: required[1].codehash});
        return BeaconRepoint({
            salt: SALT,
            moves: moves,
            probes: probes,
            requiredCode: requiredCode,
            record: ScriptDeclaration({id: RECORD, onto: MIGRATION_HEAD_GENESIS, history: false})
        });
    }

    /// @notice Points every beacon at `repoint`'s target as the timelock would.
    function moveEveryBeacon(BeaconRepoint memory beaconRepoint) internal {
        for (uint256 i = 0; i < beaconRepoint.moves.length; i++) {
            vm.prank(address(timelock));
            UpgradeableBeacon(beaconRepoint.moves[i].beacon).upgradeTo(beaconRepoint.moves[i].to);
        }
    }
}
