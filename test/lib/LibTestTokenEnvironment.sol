// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibRainDeploy} from "rain-deploy-0.1.60/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.60/src/lib/LibRegistryAuthority.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    CREATION_CODE as CONFIG_REGISTRY_CREATION_CODE
} from "rain-deploy-0.1.60/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    CREATION_CODE as CLONE_FACTORY_V8_CREATION_CODE
} from "rain-factory-deploy-0.2.26/src/generated/0_2_5/CloneFactory.sol";
import {CloneFactory} from "rain-factory-deploy-0.2.26/src/concrete/CloneFactory.sol";
import {IAuthorizeV1} from "rain-vats-0.2.39/src/interface/IAuthorizeV1.sol";
import {
    OffchainAssetReceiptVaultRbacV1,
    OFFCHAIN_ASSET_RECEIPT_VAULT_RBAC_V1_VALUE_TYPE
} from "rain-vats-0.2.39/src/lib/LibOffchainAssetReceiptVaultRbac.sol";

import {StoxCorporateActionsFacet} from "../../src/concrete/StoxCorporateActionsFacet.sol";
import {
    StoxOffchainAssetReceiptVaultAuthorizerV1
} from "../../src/concrete/authorize/StoxOffchainAssetReceiptVaultAuthorizerV1.sol";
import {LibBeaconInvariants} from "../../src/lib/LibBeaconInvariants.sol";
import {LibLocalProdState} from "./LibLocalProdState.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "./LibTestDeploy.sol";

/// @title LibTestTokenEnvironment
/// @notice What production tokens deploy into on the local EVM: the active
/// chain's live beacons serving the `LibLiveBeaconUpgrade` implementations and
/// owned by the chain's timelock, the V8 clone factory and ConfigRegistry, and
/// the root authority's beacon and RBAC bindings.
library LibTestTokenEnvironment {
    function deployFactoryAndRegistry(Vm vm) internal {
        LibRainDeploy.etchZoltuFactory(vm);
        require(LibRainDeploy.deployZoltu(CLONE_FACTORY_V8_CREATION_CODE) == CLONE_FACTORY_V8_ADDRESS, "factory");
        require(LibRainDeploy.deployZoltu(CONFIG_REGISTRY_CREATION_CODE) == CONFIG_REGISTRY_ADDRESS, "registry");
    }

    /// The V8 clone factory and ConfigRegistry, then `liveBeacons`.
    /// @return The receipt beacon and the vault beacon.
    function deployBeacons(Vm vm) internal returns (address, address) {
        deployFactoryAndRegistry(vm);
        return liveBeacons(vm);
    }

    /// The active chain's live beacons upgraded to the `LibLiveBeaconUpgrade` implementations, with the root authority
    /// binding the receipt, vault and wrapper beacon names to them.
    /// @return The receipt beacon and the vault beacon.
    function liveBeacons(Vm vm) internal returns (address, address) {
        LibLocalProdState.upgradedBeacons(vm, block.chainid);
        address[4] memory live = LibBeaconInvariants.prodDerivedBeaconsForChainId(block.chainid);
        address receiptBeacon = live[LibBeaconInvariants.RECEIPT_BEACON_INDEX];
        address vaultBeacon = live[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX];
        bindAddress(vm, LibStoxConfig.RECEIPT_BEACON_NAME, receiptBeacon);
        bindAddress(vm, LibStoxConfig.VAULT_BEACON_NAME, vaultBeacon);
        bindAddress(vm, LibStoxConfig.WRAPPER_BEACON_NAME, live[LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX]);
        return (receiptBeacon, vaultBeacon);
    }

    function bindAddress(Vm vm, bytes32 name, address value) internal {
        LibTestDeploy.bind(vm, LibRegistryAuthority.ROOT_AUTHORITY, name, "address", abi.encode(value));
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
