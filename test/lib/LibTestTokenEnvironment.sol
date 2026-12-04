// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibRainDeploy} from "rain-deploy-0.1.47/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.47/src/lib/LibRegistryAuthority.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    CREATION_CODE as CONFIG_REGISTRY_CREATION_CODE
} from "rain-deploy-0.1.47/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    CREATION_CODE as CLONE_FACTORY_V8_CREATION_CODE
} from "rain-factory-deploy-0.2.16/src/generated/0_2_5/CloneFactory.sol";
import {CloneFactory} from "rain-factory-deploy-0.2.16/src/concrete/CloneFactory.sol";
import {IAuthorizeV1} from "rain-vats-0.2.28/src/interface/IAuthorizeV1.sol";
import {
    OffchainAssetReceiptVaultRbacV1,
    OFFCHAIN_ASSET_RECEIPT_VAULT_RBAC_V1_VALUE_TYPE
} from "rain-vats-0.2.28/src/lib/LibOffchainAssetReceiptVaultRbac.sol";

import {StoxCorporateActionsFacet} from "../../src/concrete/StoxCorporateActionsFacet.sol";
import {
    StoxOffchainAssetReceiptVaultAuthorizerV1
} from "../../src/concrete/authorize/StoxOffchainAssetReceiptVaultAuthorizerV1.sol";
import {LibProdDeployV4 as V4} from "../../src/generated/LibProdDeployV4.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "./LibTestDeploy.sol";
import {LibLocalProdState} from "./LibLocalProdState.sol";
import {LibSafeInvariants} from "../../src/lib/LibSafeInvariants.sol";
import {LibTimelockInvariants} from "../../src/lib/LibTimelockInvariants.sol";
import {LibBeaconInvariants} from "../../src/lib/LibBeaconInvariants.sol";
import {LibStoxBeaconPerNetwork} from "../../src/lib/LibStoxBeaconPerNetwork.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";

/// @title LibTestTokenEnvironment
/// @notice What production tokens deploy into on the local EVM: the receipt
/// and vault beacon suites serving the candidate implementations and owned by
/// the bound beacon initial owner, the V8 clone factory and ConfigRegistry, and
/// the root authority's beacon and RBAC bindings.
library LibTestTokenEnvironment {
    function deployFactoryAndRegistry() internal {
        require(LibRainDeploy.deployZoltu(CLONE_FACTORY_V8_CREATION_CODE) == CLONE_FACTORY_V8_ADDRESS, "factory");
        require(LibRainDeploy.deployZoltu(CONFIG_REGISTRY_CREATION_CODE) == CONFIG_REGISTRY_ADDRESS, "registry");
    }

    /// As Base: the candidate implementations, the V8 clone factory and ConfigRegistry, then `placeLiveBeacons`.
    /// @return The receipt beacon and the vault beacon.
    function deployBeacons(Vm vm) internal returns (address, address) {
        vm.chainId(LibSafeInvariants.BASE_CHAIN_ID);
        LibTestDeploy.deployImplementations(vm);
        deployFactoryAndRegistry();
        return placeLiveBeacons(vm, LibSafeInvariants.BASE_CHAIN_ID);
    }

    /// `chainId`'s timelock and live beacons, the receipt and vault beacons upgraded by the timelock to the candidate
    /// implementations so the tokens run this repo's source, and the root authority's vault, receipt and wrapper
    /// beacon names bound to them.
    /// @return The receipt beacon and the vault beacon.
    function placeLiveBeacons(Vm vm, uint256 chainId) internal returns (address, address) {
        LibLocalProdState.timelock(vm, chainId);
        LibLocalProdState.beacons(vm, chainId);
        address receiptBeacon = LibStoxBeaconPerNetwork.liveBeacon(chainId, LibBeaconInvariants.RECEIPT_BEACON_INDEX);
        address vaultBeacon =
            LibStoxBeaconPerNetwork.liveBeacon(chainId, LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX);
        address timelock = LibTimelockInvariants.timelockForChainId(chainId);
        vm.startPrank(timelock);
        UpgradeableBeacon(receiptBeacon).upgradeTo(V4.STOX_RECEIPT_CANDIDATE);
        UpgradeableBeacon(vaultBeacon).upgradeTo(V4.STOX_RECEIPT_VAULT_CANDIDATE);
        vm.stopPrank();
        LibTestDeploy.bind(
            vm, LibRegistryAuthority.ROOT_AUTHORITY, LibStoxConfig.VAULT_BEACON_NAME, "address", abi.encode(vaultBeacon)
        );
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.RECEIPT_BEACON_NAME,
            "address",
            abi.encode(receiptBeacon)
        );
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            LibStoxConfig.WRAPPER_BEACON_NAME,
            "address",
            abi.encode(
                LibStoxBeaconPerNetwork.liveBeacon(chainId, LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX)
            )
        );
        return (receiptBeacon, vaultBeacon);
    }

    function newAuthorizer(Vm vm, address admin) internal returns (IAuthorizeV1) {
        StoxOffchainAssetReceiptVaultAuthorizerV1 impl = new StoxOffchainAssetReceiptVaultAuthorizerV1();
        return IAuthorizeV1(
            new CloneFactory()
                .cloneDeterministic(
                    address(impl), LibTestDeploy.authorizerData(vm, admin), bytes32(uint256(uint160(admin)))
                )
        );
    }

    function bindRbac(Vm vm, bytes32 name, address owner, IAuthorizeV1 authorizer) internal {
        LibTestDeploy.bind(
            vm,
            LibRegistryAuthority.ROOT_AUTHORITY,
            name,
            OFFCHAIN_ASSET_RECEIPT_VAULT_RBAC_V1_VALUE_TYPE,
            abi.encode(OffchainAssetReceiptVaultRbacV1({owner: owner, authorizer: authorizer}))
        );
    }

    /// @return The US and EU authorizers, administered by `usOwner` and `euOwner`.
    function deploy(Vm vm, address usOwner, address euOwner) internal returns (IAuthorizeV1, IAuthorizeV1) {
        deployBeacons(vm);
        LibRainDeploy.deployZoltu(type(StoxCorporateActionsFacet).creationCode);
        LibTestDeploy.deployUnderlyingSnapshot(vm);
        IAuthorizeV1 usAuthorizer = newAuthorizer(vm, usOwner);
        IAuthorizeV1 euAuthorizer = newAuthorizer(vm, euOwner);
        bindRbac(vm, LibStoxConfig.RBAC_US_NAME, usOwner, usAuthorizer);
        bindRbac(vm, LibStoxConfig.RBAC_EU_NAME, euOwner, euAuthorizer);
        return (usAuthorizer, euAuthorizer);
    }
}
