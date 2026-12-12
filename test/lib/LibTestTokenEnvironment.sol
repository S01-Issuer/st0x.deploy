// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2026 S01 Issuer GmbH
pragma solidity ^0.8.25;

import {Vm} from "forge-std-1.17.0/src/Vm.sol";
import {LibRainDeploy} from "rain-deploy-0.1.57/src/lib/LibRainDeploy.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.57/src/lib/LibRegistryAuthority.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    CREATION_CODE as CONFIG_REGISTRY_CREATION_CODE
} from "rain-deploy-0.1.57/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    CREATION_CODE as CLONE_FACTORY_V8_CREATION_CODE
} from "rain-factory-deploy-0.2.23/src/generated/0_2_5/CloneFactory.sol";
import {CloneFactory} from "rain-factory-deploy-0.2.23/src/concrete/CloneFactory.sol";
import {IAuthorizeV1} from "rain-vats-0.2.37/src/interface/IAuthorizeV1.sol";
import {
    OffchainAssetReceiptVaultRbacV1,
    OFFCHAIN_ASSET_RECEIPT_VAULT_RBAC_V1_VALUE_TYPE
} from "rain-vats-0.2.37/src/lib/LibOffchainAssetReceiptVaultRbac.sol";

import {StoxCorporateActionsFacet} from "../../src/concrete/StoxCorporateActionsFacet.sol";
import {
    StoxOffchainAssetReceiptVaultAuthorizerV1
} from "../../src/concrete/authorize/StoxOffchainAssetReceiptVaultAuthorizerV1.sol";
import {UpgradeableBeacon} from "@openzeppelin-contracts-5.7.0/proxy/beacon/UpgradeableBeacon.sol";
import {LibProdDeployV4} from "../../src/generated/LibProdDeployV4.sol";
import {LibBeaconInvariants} from "../../src/lib/LibBeaconInvariants.sol";
import {LibLocalProdState} from "./LibLocalProdState.sol";
import {LibStoxConfig} from "../../src/lib/LibStoxConfig.sol";
import {LibTestDeploy} from "./LibTestDeploy.sol";

/// @title LibTestTokenEnvironment
/// @notice What production tokens deploy into on the local EVM: the active
/// chain's live beacons as `LibLocalProdState.beacons` builds them, the V8 clone
/// factory and ConfigRegistry, and the root authority's beacon and RBAC
/// bindings.
library LibTestTokenEnvironment {
    function deployFactoryAndRegistry() internal {
        require(LibRainDeploy.deployZoltu(CLONE_FACTORY_V8_CREATION_CODE) == CLONE_FACTORY_V8_ADDRESS, "factory");
        require(LibRainDeploy.deployZoltu(CONFIG_REGISTRY_CREATION_CODE) == CONFIG_REGISTRY_ADDRESS, "registry");
    }

    /// The active chain's live beacons, with the root authority binding the vault, receipt and wrapper beacon names
    /// to them.
    function bindLiveBeacons(Vm vm) internal {
        LibLocalProdState.beacons(vm, block.chainid);
        address[4] memory live = LibBeaconInvariants.prodBeaconsForChainId(block.chainid);
        bindBeacon(vm, LibStoxConfig.VAULT_BEACON_NAME, live[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX]);
        bindBeacon(vm, LibStoxConfig.RECEIPT_BEACON_NAME, live[LibBeaconInvariants.RECEIPT_BEACON_INDEX]);
        bindBeacon(vm, LibStoxConfig.WRAPPER_BEACON_NAME, live[LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX]);
    }

    function bindBeacon(Vm vm, bytes32 name, address beacon) internal {
        LibTestDeploy.bind(vm, LibRegistryAuthority.ROOT_AUTHORITY, name, "address", abi.encode(beacon));
    }

    /// The active chain's live receipt, vault and wrapper beacons upgraded by their owners to the candidate
    /// implementations, Zoltu-deployed and refused off their pinned addresses.
    function upgradeLiveBeaconsToCandidates(Vm vm) internal {
        address[4] memory live = LibBeaconInvariants.prodBeaconsForChainId(block.chainid);
        upgradeBeacon(
            vm,
            live[LibBeaconInvariants.RECEIPT_BEACON_INDEX],
            deployCandidate(
                LibProdDeployV4.STOX_RECEIPT_CREATION_CODE_CANDIDATE, LibProdDeployV4.STOX_RECEIPT_CANDIDATE
            )
        );
        upgradeBeacon(
            vm,
            live[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX],
            deployCandidate(
                LibProdDeployV4.STOX_RECEIPT_VAULT_CREATION_CODE_CANDIDATE, LibProdDeployV4.STOX_RECEIPT_VAULT_CANDIDATE
            )
        );
        upgradeBeacon(
            vm,
            live[LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX],
            deployCandidate(
                LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_CREATION_CODE_CANDIDATE,
                LibProdDeployV4.STOX_WRAPPED_TOKEN_VAULT_CANDIDATE
            )
        );
    }

    function deployCandidate(bytes memory creationCode, address expected) internal returns (address) {
        if (expected.code.length == 0) {
            require(LibRainDeploy.deployZoltu(creationCode) == expected, "candidate address mismatch");
        }
        return expected;
    }

    function upgradeBeacon(Vm vm, address beacon, address implementation) internal {
        vm.prank(UpgradeableBeacon(beacon).owner());
        UpgradeableBeacon(beacon).upgradeTo(implementation);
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

    /// The V8 clone factory and ConfigRegistry, the facet, the underlying snapshot and the RBAC bindings; the beacons
    /// come from `bindLiveBeacons`, per chain.
    /// @return The US and EU authorizers, administered by `usOwner` and `euOwner`.
    function deploy(Vm vm, address usOwner, address euOwner) internal returns (IAuthorizeV1, IAuthorizeV1) {
        LibRainDeploy.etchZoltuFactory(vm);
        deployFactoryAndRegistry();
        LibRainDeploy.deployZoltu(type(StoxCorporateActionsFacet).creationCode);
        LibTestDeploy.deployUnderlyingSnapshot(vm);
        IAuthorizeV1 usAuthorizer = newAuthorizer(vm, usOwner);
        IAuthorizeV1 euAuthorizer = newAuthorizer(vm, euOwner);
        bindRbac(vm, LibStoxConfig.RBAC_US_NAME, usOwner, usAuthorizer);
        bindRbac(vm, LibStoxConfig.RBAC_EU_NAME, euOwner, euAuthorizer);
        return (usAuthorizer, euAuthorizer);
    }
}
