// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity =0.8.25;

import {Test} from "forge-std-1.17.0/src/Test.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {LibMigrationRegistryDeploy} from "rain-deploy-0.1.62/src/generated/LibMigrationRegistryDeploy.sol";
import {LibBeaconUpgrade} from "../../../src/lib/LibBeaconUpgrade.sol";
import {
    BEACON_UPGRADE_FACET,
    BEACON_UPGRADE_RECEIPT_VAULT_CODEHASH,
    BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION,
    beaconUpgradeRepoint,
    BEACON_UPGRADE_WRAPPED_TOKEN_VAULT_IMPLEMENTATION
} from "../../../script/20261021-schedule-beacon-upgrade.s.sol";
import {ICorporateActionsV1} from "../../../src/interface/ICorporateActionsV1.sol";
import {LibBeaconInvariants} from "../../../src/lib/LibBeaconInvariants.sol";
import {LibSafeInvariants} from "../../../src/lib/LibSafeInvariants.sol";
import {LibStoxMigrations} from "../../../src/lib/LibStoxMigrations.sol";
import {LibLocalProdState} from "../../lib/LibLocalProdState.sol";
import {LibTestRootLine} from "../../lib/LibTestRootLine.sol";
import {LibTokenInvariants, NoTokenTableForChain, TokenInstance} from "../../../src/lib/LibTokenInvariants.sol";
import {RUNTIME_CODE as RECEIPT_VAULT_RUNTIME_CODE} from "../../../src/generated/0_1_34/StoxReceiptVault.sol";

contract LibBeaconUpgradeTest is Test {
    /// The receipt-vault implementation the rollout upgrades to delegatecalls
    /// the facet the beacon pre-flight checks: its pinned runtime code has the
    /// rollout's facet address compiled in. Re-pointing one constant without
    /// the other fails here, not after signing and the delay.
    function testReceiptVaultCallsTheRolloutFacet() external pure {
        assertEq(keccak256(RECEIPT_VAULT_RUNTIME_CODE), BEACON_UPGRADE_RECEIPT_VAULT_CODEHASH, "codehash");
        bytes memory code = RECEIPT_VAULT_RUNTIME_CODE;
        bytes20 facet = bytes20(BEACON_UPGRADE_FACET);
        bool found = false;
        for (uint256 byteIndex = 0; byteIndex + 20 <= code.length && !found; byteIndex++) {
            bytes20 window;
            assembly ("memory-safe") {
                window := mload(add(add(code, 0x20), byteIndex))
            }
            found = window == facet;
        }
        assertTrue(found, "facet address in vault code");
    }

    /// On every deployment network, 0G included, the beacon batch is exactly:
    /// the wrapper beacon onto the new wrapper, the vault beacon onto the new
    /// vault, the facet probe on the chain's first production vault, then the
    /// batch's root-line record onto the 0G tANT and tZSTK creation; no
    /// call carries value.
    function testBeaconBatchIsExactOnEveryDeploymentNetwork() external {
        LibTestRootLine.etchRegistry(vm);
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        assertEq(chainIds[chainIds.length - 1], LibSafeInvariants.ZEROG_CHAIN_ID, "0G is a deployment network");
        for (uint256 chainIndex = 0; chainIndex < chainIds.length; chainIndex++) {
            uint256 chainId = chainIds[chainIndex];
            string memory label = vm.toString(chainId);
            uint256 snapshot = vm.snapshotState();
            LibLocalProdState.beacons(vm, chainId);
            address[4] memory beacons = LibBeaconInvariants.prodBeaconsForChainId(chainId);
            (address[] memory targets, uint256[] memory values, bytes[] memory payloads) =
                LibBeaconUpgrade.batch(beaconUpgradeRepoint(chainId));
            vm.revertToState(snapshot);

            assertEq(targets.length, 4, label);
            assertEq(values.length, 4, label);
            assertEq(payloads.length, 4, label);
            for (uint256 callIndex = 0; callIndex < 4; callIndex++) {
                assertEq(values[callIndex], 0, label);
            }

            assertEq(targets[0], beacons[LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX], label);
            assertEq(
                payloads[0],
                abi.encodeCall(UpgradeableBeacon.upgradeTo, (BEACON_UPGRADE_WRAPPED_TOKEN_VAULT_IMPLEMENTATION)),
                label
            );
            assertEq(targets[1], beacons[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX], label);
            assertEq(
                payloads[1],
                abi.encodeCall(UpgradeableBeacon.upgradeTo, (BEACON_UPGRADE_RECEIPT_VAULT_IMPLEMENTATION)),
                label
            );
            assertTrue(targets[0] != targets[1], label);
            assertEq(targets[2], LibTokenInvariants.productionTokensForChainId(chainId)[0].receiptVault, label);
            assertEq(payloads[2], abi.encodeCall(ICorporateActionsV1.completedActionCount, ()), label);
            assertEq(targets[3], LibMigrationRegistryDeploy.MIGRATION_REGISTRY_DEPLOYED_ADDRESS, label);
            assertEq(
                payloads[3],
                LibTestRootLine.recordCalldata(
                    LibStoxMigrations.SCHEDULE_BEACON_UPGRADE, LibStoxMigrations.CREATE_ZEROG_ANT_ZEROSTACK
                ),
                label
            );
        }
    }

    function externalBeaconTokens(uint256 chainId) external pure returns (TokenInstance[] memory) {
        return LibBeaconUpgrade.beaconTokens(chainId);
    }

    function assertSameToken(TokenInstance memory actual, TokenInstance memory expected) internal pure {
        assertEq(actual.underlying, expected.underlying, "underlying");
        assertEq(actual.receipt, expected.receipt, string.concat(expected.underlying, " receipt"));
        assertEq(actual.receiptVault, expected.receiptVault, string.concat(expected.underlying, " receipt vault"));
        assertEq(actual.wrappedTokenVault, expected.wrappedTokenVault, string.concat(expected.underlying, " wrapper"));
    }

    /// On every deployment network, 0G included, `beaconTokens` is the
    /// chain's whole table, then tQSEP on Base, then tANT and tZSTK on 0G, and
    /// nothing more elsewhere.
    function testBeaconTokensAreTheTableThenTheChainsExtras() external pure {
        uint256[] memory chainIds = LibLocalProdState.chainIds();
        assertEq(chainIds[chainIds.length - 1], LibSafeInvariants.ZEROG_CHAIN_ID, "0G is a deployment network");
        bool sawBase = false;
        for (uint256 chainIndex = 0; chainIndex < chainIds.length; chainIndex++) {
            uint256 chainId = chainIds[chainIndex];
            TokenInstance[] memory table = LibTokenInvariants.productionTokensForChainId(chainId);
            TokenInstance[] memory extra = new TokenInstance[](0);
            if (chainId == LibSafeInvariants.BASE_CHAIN_ID) {
                sawBase = true;
                extra = new TokenInstance[](1);
                extra[0] = LibTokenInvariants.qsepToken();
            } else if (chainId == LibSafeInvariants.ZEROG_CHAIN_ID) {
                extra = LibTokenInvariants.productionTokensZerogPending();
                assertEq(extra.length, 2, "0G pending");
                assertEq(extra[0].underlying, "ANT", "0G pending first");
                assertEq(extra[1].underlying, "ZSTK", "0G pending second");
            }
            TokenInstance[] memory beaconTokens = LibBeaconUpgrade.beaconTokens(chainId);
            assertGt(table.length, 0, "table");
            assertEq(beaconTokens.length, table.length + extra.length, "length");
            for (uint256 rowIndex = 0; rowIndex < table.length; rowIndex++) {
                assertSameToken(beaconTokens[rowIndex], table[rowIndex]);
            }
            for (uint256 extraIndex = 0; extraIndex < extra.length; extraIndex++) {
                assertSameToken(beaconTokens[table.length + extraIndex], extra[extraIndex]);
            }
        }
        assertTrue(sawBase, "Base is a deployment network");
    }

    /// `beaconTokens` refuses a chain with no table rather than returning
    /// nothing.
    function testBeaconTokensRefuseAChainWithNoTable() external {
        vm.expectRevert(abi.encodeWithSelector(NoTokenTableForChain.selector, uint256(137)));
        this.externalBeaconTokens(137);
    }
}
