// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

import {
    DeployDeclaration,
    DeploySuite,
    RainDeploySuitesBase
} from "rain-deploy-0.1.58/src/abstract/RainDeploySuitesBase.sol";
import {ExternalDeployment} from "rain-deploy-0.1.58/src/abstract/RainDeployDeclarationChecks.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.58/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "rain-deploy-0.1.58/src/lib/LibRainDeployZoltuMechanism.sol";
import {LibRainDeployCloneMechanism} from "rain-factory-0.2.35/src/lib/LibRainDeployCloneMechanism.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    BYTECODE_HASH as CLONE_FACTORY_V8_CODEHASH
} from "rain-factory-deploy-0.2.25/src/generated/0_2_5/CloneFactory.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    BYTECODE_HASH as CONFIG_REGISTRY_CODEHASH
} from "rain-deploy-0.1.58/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_ADDRESS,
    BYTECODE_HASH as CLONE_FACTORY_CODEHASH
} from "rain-factory-deploy-0.2.25/src/generated/0_1_15/CloneFactory.sol";
import {
    DEPLOYED_ADDRESS as TOFU_DECIMALS_ADDRESS,
    BYTECODE_HASH as TOFU_DECIMALS_CODEHASH
} from "rain-tofu-erc20-decimals-deploy-0.1.10/src/generated/0_1_0/TOFUTokenDecimals.sol";
import {LibStoxDeployNetworks} from "../lib/LibStoxDeployNetworks.sol";
import {LibReleasedSuites} from "../generated/LibReleasedSuites.sol";
import {LibProdOrchestratorParams} from "../lib/LibProdOrchestratorParams.sol";

/// @title StoxDeploySuites
/// @notice Every deterministic deployment this repo makes, declared once for
/// the deploy script and the verification tests: the frozen
/// `src/generated/<tag>/` releases only.
///
/// Suite keys are the `manual-sol-artifacts.yaml` dispatch choices.
abstract contract StoxDeploySuites is RainDeploySuitesBase {
    string constant FACET = "stox-corporate-actions-facet";
    string constant RECEIPT = "stox-receipt";
    string constant RECEIPT_VAULT = "stox-receipt-vault";
    string constant WRAPPED_TOKEN_VAULT = "stox-wrapped-token-vault";
    string constant WRAPPED_TOKEN_VAULT_BEACON = "stox-wrapped-token-vault-beacon";
    string constant RECEIPT_BEACON = "stox-receipt-beacon";
    string constant RECEIPT_VAULT_BEACON = "stox-receipt-vault-beacon";
    string constant AUTHORIZER = "stox-offchain-asset-receipt-vault-authorizer";
    string constant PAYMENT_MINT_AUTHORIZER = "stox-offchain-asset-receipt-vault-payment-mint-authorizer";
    string constant ORCHESTRATOR = LibProdOrchestratorParams.ORCHESTRATOR;
    string constant AUTHORISER = "stox-authoriser";
    string constant EU_AUTHORISER = "stox-eu-assets-authoriser";
    string constant US_AUTHORISER = "stox-us-assets-authoriser";
    string constant UNIFIED_DEPLOYER = "stox-unified-deployer";
    string constant WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER = "stox-wrapped-token-vault-beacon-set-deployer";
    string constant RECEIPT_VAULT_BEACON_SET_DEPLOYER = "stox-offchain-asset-receipt-vault-beacon-set-deployer";
    string constant ORCHESTRATOR_BEACON_SET_DEPLOYER = "stox-orchestrator-beacon-set-deployer";
    string constant ORCHESTRATOR_BEACON = "stox-orchestrator-beacon";
    string constant ORCHESTRATOR_PROXY = "stox-orchestrator-proxy";
    string constant ATTEST_SUB_PARSER = "stox-attest-sub-parser";
    string constant TOKEN_PREFIX = "stox-token-";
    string constant WRAPPER_SUFFIX = "-wrapper";
    string constant GOVERNANCE_TIMELOCK = "stox-governance-timelock";
    string constant UNDERLYING_SNAPSHOT_ROOT = "stox-underlying-snapshot-root";
    string constant UNDERLYING_SNAPSHOT_SHARD_PREFIX = "stox-underlying-snapshot-shard-";
    string constant UNDERLYING_SNAPSHOT_ROOT_PATH =
        "src/generated/LibUnderlyingSnapshotCode.sol:UnderlyingSnapshotRoot";
    string constant UNDERLYING_SNAPSHOT_SHARD_PATH =
        "src/generated/LibUnderlyingSnapshotCode.sol:UnderlyingSnapshotShard";
    string constant UNDERLYING_SNAPSHOT_UNANCHORABLE_REASON =
        "A data contract assembled from generated tables; no compiler produces its bytes.";

    string constant FACET_PATH = "src/concrete/StoxCorporateActionsFacet.sol:StoxCorporateActionsFacet";
    string constant RECEIPT_PATH = "src/concrete/StoxReceipt.sol:StoxReceipt";
    string constant RECEIPT_VAULT_PATH = "src/concrete/StoxReceiptVault.sol:StoxReceiptVault";
    string constant WRAPPED_TOKEN_VAULT_PATH = "src/concrete/StoxWrappedTokenVault.sol:StoxWrappedTokenVault";
    string constant WRAPPED_TOKEN_VAULT_BEACON_PATH =
        "src/concrete/StoxWrappedTokenVaultBeacon.sol:StoxWrappedTokenVaultBeacon";
    string constant RECEIPT_BEACON_PATH = "src/concrete/StoxReceiptBeacon.sol:StoxReceiptBeacon";
    string constant RECEIPT_VAULT_BEACON_PATH = "src/concrete/StoxReceiptVaultBeacon.sol:StoxReceiptVaultBeacon";
    string constant AUTHORIZER_PATH =
        "src/concrete/authorize/StoxOffchainAssetReceiptVaultAuthorizerV1.sol:StoxOffchainAssetReceiptVaultAuthorizerV1";
    string constant PAYMENT_MINT_AUTHORIZER_PATH =
        "src/concrete/authorize/StoxOffchainAssetReceiptVaultPaymentMintAuthorizerV1.sol:StoxOffchainAssetReceiptVaultPaymentMintAuthorizerV1";
    string constant ORCHESTRATOR_PATH = "src/concrete/ST0xOrchestrator.sol:ST0xOrchestrator";
    string constant UNIFIED_DEPLOYER_PATH = "src/concrete/deploy/StoxUnifiedDeployer.sol:StoxUnifiedDeployer";
    string constant WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_PATH =
        "src/concrete/deploy/StoxWrappedTokenVaultBeaconSetDeployer.sol:StoxWrappedTokenVaultBeaconSetDeployer";
    string constant RECEIPT_VAULT_BEACON_SET_DEPLOYER_PATH =
        "src/concrete/deploy/StoxOffchainAssetReceiptVaultBeaconSetDeployer.sol:StoxOffchainAssetReceiptVaultBeaconSetDeployer";
    string constant ORCHESTRATOR_BEACON_SET_DEPLOYER_PATH =
        "src/concrete/deploy/ST0xOrchestratorBeaconSetDeployer.sol:ST0xOrchestratorBeaconSetDeployer";
    string constant ORCHESTRATOR_BEACON_PATH = "src/concrete/ST0xOrchestratorBeacon.sol:ST0xOrchestratorBeacon";
    string constant ATTEST_SUB_PARSER_PATH = "src/concrete/St0xAttestSubParser.sol:St0xAttestSubParser";
    string constant GOVERNANCE_TIMELOCK_PATH = "src/concrete/StoxGovernanceTimelock.sol:StoxGovernanceTimelock";

    /// @inheritdoc RainDeploySuitesBase
    function expectedBytecodeHash(DeployDeclaration memory, DeploySuite memory suite, uint256 chainId)
        internal
        pure
        virtual
        override
        returns (bytes32)
    {
        return LibRainDeployCloneMechanism.expectedBytecodeHash(suite, chainId);
    }

    /// @inheritdoc RainDeploySuitesBase
    function declaration() internal view virtual override returns (DeployDeclaration memory) {
        DeployDeclaration memory declared;
        LibRainDeployDeclaration.extend(declared);
        LibRainDeployDeclaration.setNetworks(declared, LibStoxDeployNetworks.deploymentNetworks());
        LibRainDeployZoltuMechanism.extend(declared);
        LibRainDeployCloneMechanism.extend(declared);
        LibRainDeployDeclaration.addReleased(
            declared, LibReleasedSuites.releasedSuites(LibRainDeployDeclaration.everyNetwork(declared))
        );
        declared.externalDeployments = externalDeployments();
        return declared;
    }

    /// Dependencies no suite deploys.
    function externalDeployments() internal pure returns (ExternalDeployment[] memory) {
        ExternalDeployment[] memory externals = new ExternalDeployment[](4);
        externals[0] = ExternalDeployment({deployedAddress: CLONE_FACTORY_ADDRESS, codeHash: CLONE_FACTORY_CODEHASH});
        externals[1] = ExternalDeployment({deployedAddress: TOFU_DECIMALS_ADDRESS, codeHash: TOFU_DECIMALS_CODEHASH});
        externals[2] =
            ExternalDeployment({deployedAddress: CLONE_FACTORY_V8_ADDRESS, codeHash: CLONE_FACTORY_V8_CODEHASH});
        externals[3] =
            ExternalDeployment({deployedAddress: CONFIG_REGISTRY_ADDRESS, codeHash: CONFIG_REGISTRY_CODEHASH});
        return externals;
    }

    /// Suite keys allow only lowercase letters and hyphens; token symbols carry uppercase.
    function lowercase(string memory s) internal pure returns (string memory) {
        bytes memory b = bytes(s);
        bytes memory out = new bytes(b.length);
        for (uint256 i = 0; i < b.length; i++) {
            bytes1 c = b[i];
            out[i] = c >= "A" && c <= "Z" ? bytes1(uint8(c) + 32) : c;
        }
        return string(out);
    }

    /// The beacon suites whose constructors take `LibStoxConfig.beaconInitialOwner()` as the owner.
    /// @return The suite keys.
    function beaconOwnerSuites() internal pure returns (string[] memory) {
        string[] memory suites = new string[](4);
        suites[0] = RECEIPT_BEACON;
        suites[1] = RECEIPT_VAULT_BEACON;
        suites[2] = WRAPPED_TOKEN_VAULT_BEACON;
        suites[3] = ORCHESTRATOR_BEACON;
        return suites;
    }

    /// Whether `suiteHash` is the key hash of one of `beaconOwnerSuites()`.
    /// @param suiteHash The keccak256 of a suite key.
    /// @return Whether it is a beacon owner suite.
    function isBeaconOwnerSuite(bytes32 suiteHash) internal pure returns (bool) {
        string[] memory suites = beaconOwnerSuites();
        bool found = false;
        for (uint256 i = 0; i < suites.length; i++) {
            found = found || keccak256(bytes(suites[i])) == suiteHash;
        }
        return found;
    }
}
