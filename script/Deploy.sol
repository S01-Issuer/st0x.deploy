// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {RainDeployBroadcast} from "rain-deploy-0.1.43/src/abstract/RainDeployBroadcast.sol";
import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "rain-deploy-0.1.43/src/abstract/RainDeploySuitesBase.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.43/src/lib/LibRainDeployDeclaration.sol";
import {SupportedNetwork} from "rain-deploy-0.1.43/src/lib/LibRainDeploy.sol";
import {LibConfigRegistry} from "rain-deploy-0.1.43/src/lib/LibConfigRegistry.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.43/src/lib/LibRegistryAuthority.sol";
import {
    LibOffchainAssetReceiptVaultRbac,
    OffchainAssetReceiptVaultRbacV1,
    OFFCHAIN_ASSET_RECEIPT_VAULT_RBAC_V1_VALUE_TYPE_HASH
} from "rain-vats-0.2.25/src/lib/LibOffchainAssetReceiptVaultRbac.sol";
import {StoxDeploySuites} from "../src/abstract/StoxDeploySuites.sol";
import {LibProdDeployCurrent} from "../src/generated/LibProdDeployCurrent.sol";
import {LibAuthoriserInvariants, AuthoriserNotReady} from "../src/lib/LibAuthoriserInvariants.sol";
import {LibAuthoriserClone} from "../src/lib/LibAuthoriserClone.sol";
import {LibProdTokenConfig, Region, TokenConfig} from "../src/lib/LibProdTokenConfig.sol";
import {
    REGISTRY_BEACON_PROXY_MECHANISM
} from "rain-factory-0.2.18/src/lib/LibRainDeployCloneMechanism.sol";
import {RegistryBeaconProxyParams} from "rain-factory-0.2.18/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {LibStoxConfig} from "../src/lib/LibStoxConfig.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibTimelockInvariants} from "../src/lib/LibTimelockInvariants.sol";
import {LibBeaconInvariants} from "../src/lib/LibBeaconInvariants.sol";

error TimelockInitialProposerMismatch(address bound, address expected);
error VaultBeaconMismatch(address bound, address expected);
error ReceiptBeaconMismatch(address bound, address expected);
error WrapperBeaconMismatch(address bound, address expected);
error OrchestratorBeaconMismatch(address bound, address expected);
error UnknownBeaconName(bytes32 beaconName);
error RbacOwnerMismatch(bytes32 name, address bound, address expected);
error RbacAuthorizerMismatch(bytes32 name, address bound, address expected);
error AuthoriserInitialAdminMismatch(address bound, address expected);

/// @title Deploy
/// @notice `RainDeployBroadcast` over `StoxDeploySuites`: broadcasts the suite
/// `DEPLOYMENT_SUITE` names to every network it is declared on. Before each
/// network it refuses unless every registry binding the suite's construction or
/// initialisation resolves is bound to this repo's pin for that chain (an
/// unbound name reverts in the registry), for authoriser suites, unless the
/// authoriser's initial admin is the chain's governance timelock in its pinned
/// state, and, for token and wrapper suites, unless the governance timelock is
/// in its pinned state and the bound vault, receipt or wrapper beacon is the
/// chain's live `LibBeaconInvariants` beacon, owned by the chain's timelock and
/// serving its pinned implementation and code.
contract Deploy is StoxDeploySuites, RainDeployBroadcast {
    /// @notice `StoxDeploySuites.declaration`, with the run's networks narrowed
    /// to those the suite `requestedSuite` names is declared on. A run
    /// broadcasts to every network it deploys to, so without this a suite kept
    /// off 0G would still fork 0G, and a registry check there would refuse the
    /// whole run. With no suite named, or an unknown one, the run's networks
    /// stay every deployment network, and `run` refuses an unknown suite.
    /// @return d The declaration.
    function declaration()
        internal
        view
        override(RainDeploySuitesBase, StoxDeploySuites)
        returns (DeployDeclaration memory d)
    {
        d = super.declaration();
        narrowToSuite(d, requestedSuite());
        bindLiveBeacons(d);
    }

    /// @notice The suite this run deploys: `DEPLOYMENT_SUITE`, the variable
    /// `run` selects the suite by.
    /// @return The suite key, empty when the variable is unset.
    function requestedSuite() internal view virtual returns (string memory) {
        return vm.envOr("DEPLOYMENT_SUITE", string(""));
    }

    /// @notice Sets `d`'s run networks to the networks the suite `requested`
    /// names is declared on. No change for a key no suite has.
    /// @param d The declaration, mutated.
    /// @param requested The suite key.
    function narrowToSuite(DeployDeclaration memory d, string memory requested) internal pure {
        DeploySuite[] memory suites = allSuites(d);
        uint256 index = suiteIndex(suites, requested);
        if (index < suites.length) {
            LibRainDeployDeclaration.setDeployNetworks(d, suites[index].networks);
        }
    }

    function preDeployCheck(DeployDeclaration memory, DeploySuite memory suite, SupportedNetwork memory)
        internal
        view
        override
    {
        bytes32 name = keccak256(bytes(suite.suite));
        if (name == keccak256(bytes(GOVERNANCE_TIMELOCK))) {
            address bound = LibStoxConfig.timelockInitialProposer();
            address expected = LibSafeInvariants.safeForChainId(block.chainid);
            if (bound != expected) {
                revert TimelockInitialProposerMismatch(bound, expected);
            }
        } else if (name == keccak256(bytes(ORCHESTRATOR_PROXY))) {
            address bound = boundAddress(LibStoxConfig.ORCHESTRATOR_BEACON_NAME);
            if (bound != liveBeacon(LibStoxConfig.ORCHESTRATOR_BEACON_NAME)) {
                revert OrchestratorBeaconMismatch(bound, liveBeacon(LibStoxConfig.ORCHESTRATOR_BEACON_NAME));
            }
        } else if (name == keccak256(bytes(AUTHORISER))) {
            address bound = LibStoxConfig.authoriserInitialAdmin();
            address expected = LibTimelockInvariants.timelockForChainId(block.chainid);
            if (bound != expected) {
                revert AuthoriserInitialAdminMismatch(bound, expected);
            }
            LibTimelockInvariants.assertTimelockState(expected, LibSafeInvariants.safeForChainId(block.chainid));
            checkExistingAuthoriserClone(expected);
        } else {
            checkTokenSuites(name, LibProdTokenConfig.productionTokenConfigs());
            checkTokenSuites(name, LibProdTokenConfig.testTokenConfigs());
        }
    }

    /// @notice The open-salt clone can be deployed by anyone and is then skipped, so where it already has code it
    /// must hold every `_ADMIN` role on `admin`.
    function checkExistingAuthoriserClone(address admin) internal view {
        address clone = LibAuthoriserClone.cloneDeployedAddress();
        if (clone.code.length == 0) return;
        LibAuthoriserInvariants.assertHeld(clone, LibAuthoriserInvariants.adminGrants(admin));
    }

    function checkTokenSuites(bytes32 name, TokenConfig[] memory configs) internal view {
        for (uint256 i = 0; i < configs.length; i++) {
            string memory token = string.concat(TOKEN_PREFIX, lowercase(configs[i].symbol));
            if (name == keccak256(bytes(token))) {
                checkToken(configs[i].region);
                return;
            }
            if (name == keccak256(bytes(string.concat(token, WRAPPER_SUFFIX)))) {
                checkWrapper();
                return;
            }
        }
    }

    function checkWrapper() internal view {
        address wrapperBeacon = boundAddress(LibStoxConfig.WRAPPER_BEACON_NAME);
        if (wrapperBeacon != liveBeacon(LibStoxConfig.WRAPPER_BEACON_NAME)) {
            revert WrapperBeaconMismatch(wrapperBeacon, liveBeacon(LibStoxConfig.WRAPPER_BEACON_NAME));
        }
        // Whoever owns the wrapper beacon upgrades every wrapper behind it.
        checkLiveBeacon(wrapperBeacon, LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX);
        checkGovernanceTimelock();
    }

    function checkToken(Region region) internal view {
        address vaultBeacon = boundAddress(LibStoxConfig.VAULT_BEACON_NAME);
        if (vaultBeacon != liveBeacon(LibStoxConfig.VAULT_BEACON_NAME)) {
            revert VaultBeaconMismatch(vaultBeacon, liveBeacon(LibStoxConfig.VAULT_BEACON_NAME));
        }
        // Whoever owns the vault beacon upgrades every vault behind it.
        checkLiveBeacon(vaultBeacon, LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX);
        address receiptBeacon = boundAddress(LibStoxConfig.RECEIPT_BEACON_NAME);
        if (receiptBeacon != liveBeacon(LibStoxConfig.RECEIPT_BEACON_NAME)) {
            revert ReceiptBeaconMismatch(receiptBeacon, liveBeacon(LibStoxConfig.RECEIPT_BEACON_NAME));
        }
        // Whoever owns the receipt beacon upgrades every receipt behind it.
        checkLiveBeacon(receiptBeacon, LibBeaconInvariants.RECEIPT_BEACON_INDEX);
        bytes32 rbacName = region == Region.US ? LibStoxConfig.RBAC_US_NAME : LibStoxConfig.RBAC_EU_NAME;
        address expectedAuthorizer = region == Region.US
            ? LibAuthoriserInvariants.authoriserForChainId(block.chainid)
            : LibAuthoriserInvariants.euAuthoriserForChainId(block.chainid);
        // A placeholder slot reads as zero, which an RBAC binding with no
        // authoriser would otherwise match.
        if (expectedAuthorizer == address(0)) revert AuthoriserNotReady(expectedAuthorizer);
        // slither-disable-next-line unused-return
        (bytes memory value,) = LibConfigRegistry.resolve(
            LibRegistryAuthority.ROOT_AUTHORITY, rbacName, OFFCHAIN_ASSET_RECEIPT_VAULT_RBAC_V1_VALUE_TYPE_HASH
        );
        OffchainAssetReceiptVaultRbacV1 memory rbac =
            LibOffchainAssetReceiptVaultRbac.decodeCanonical(LibRegistryAuthority.ROOT_AUTHORITY, rbacName, value);
        if (rbac.owner != LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK) {
            revert RbacOwnerMismatch(rbacName, rbac.owner, LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK);
        }
        if (address(rbac.authorizer) != expectedAuthorizer) {
            revert RbacAuthorizerMismatch(rbacName, address(rbac.authorizer), expectedAuthorizer);
        }
        checkGovernanceTimelock();
    }

    /// @notice Reverts unless the governance timelock that owns the beacons and token RBACs has its pinned code,
    /// delay and roles, with the chain's pinned Safe address as proposer; the Safe's own policy is not checked here.
    /// @dev `AccessControl` cannot list a role's members, so this proves the Safe holds its roles, not that no other
    /// account holds them.
    function checkGovernanceTimelock() internal view {
        LibTimelockInvariants.assertTimelockState(
            LibProdDeployCurrent.STOX_GOVERNANCE_TIMELOCK, LibSafeInvariants.safeForChainId(block.chainid)
        );
    }

    /// @notice Writes this chain's live beacon into every registry beacon proxy suite's factory call, so the
    /// upstream binding check refuses unless the registry resolves the beacon name to it.
    /// @param d The declaration, mutated.
    function bindLiveBeacons(DeployDeclaration memory d) internal view {
        for (uint256 i = 0; i < d.candidates.length; i++) {
            DeploySuite memory snapshot = d.candidates[i].snapshot;
            if (abi.decode(snapshot.mechanismData, (bytes32)) != REGISTRY_BEACON_PROXY_MECHANISM) {
                continue;
            }
            (bytes32 mechanism, bytes memory paramsData) = abi.decode(snapshot.mechanismData, (bytes32, bytes));
            RegistryBeaconProxyParams memory params = abi.decode(paramsData, (RegistryBeaconProxyParams));
            params.beacon = liveBeacon(params.beaconName);
            snapshot.mechanismData = abi.encode(mechanism, abi.encode(params));
        }
    }

    function checkLiveBeacon(address beacon, uint256 index) internal view {
        LibBeaconInvariants.assertBeaconInvariants(
            beacon,
            LibTimelockInvariants.timelockForChainId(block.chainid),
            LibBeaconInvariants.prodExpectedImplementationsForChainId(block.chainid)[index],
            LibBeaconInvariants.prodBeaconCodehashesForChainId(block.chainid)[index]
        );
    }

    /// @param beaconName The registry name of a beacon.
    /// @return The chain's live beacon bound to `beaconName`.
    function liveBeacon(bytes32 beaconName) internal view returns (address) {
        address[4] memory beacons = LibBeaconInvariants.prodBeaconsForChainId(block.chainid);
        if (beaconName == LibStoxConfig.RECEIPT_BEACON_NAME) {
            return beacons[LibBeaconInvariants.RECEIPT_BEACON_INDEX];
        }
        if (beaconName == LibStoxConfig.VAULT_BEACON_NAME) {
            return beacons[LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX];
        }
        if (beaconName == LibStoxConfig.WRAPPER_BEACON_NAME) {
            return beacons[LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX];
        }
        if (beaconName == LibStoxConfig.ORCHESTRATOR_BEACON_NAME) {
            return beacons[LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX];
        }
        revert UnknownBeaconName(beaconName);
    }

    function boundAddress(bytes32 name) internal view returns (address) {
        // slither-disable-next-line unused-return
        (bytes memory value,) =
            LibConfigRegistry.resolve(LibRegistryAuthority.ROOT_AUTHORITY, name, keccak256("address"));
        return abi.decode(value, (address));
    }
}
