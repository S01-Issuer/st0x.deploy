// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity ^0.8.25;

<<<<<<< HEAD
import {
    DeployCandidate,
    DeployDeclaration,
    DeployDependency,
    DeploySuite,
    RainDeploySuitesBase
} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
import {ExternalDeployment} from "rain-deploy-0.1.56/src/abstract/RainDeployDeclarationChecks.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.56/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "rain-deploy-0.1.56/src/lib/LibRainDeployZoltuMechanism.sol";
import {CloneDeploy, LibRainDeployClone} from "rain-factory-0.2.33/src/lib/LibRainDeployClone.sol";
import {LibRainDeploy, SupportedNetwork} from "rain-deploy-0.1.56/src/lib/LibRainDeploy.sol";
import {PREFIX_BYTES_LENGTH} from "rain-datacontract-0.2.1/src/lib/LibDataContract.sol";
import {Bytes} from "@openzeppelin-contracts-5.7.0/utils/Bytes.sol";
import {LibCloneCandidates} from "rain-factory-0.2.33/src/lib/LibCloneCandidates.sol";
import {LibRainDeployCloneMechanism} from "rain-factory-0.2.33/src/lib/LibRainDeployCloneMechanism.sol";
import {
    RegistryBeaconOnNetwork,
    RegistryBeaconProxyDeploy,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.33/src/lib/LibRainDeployRegistryBeaconProxy.sol";
=======
import {DeployDeclaration, RainDeploySuitesBase} from "rain-deploy-0.1.56/src/abstract/RainDeploySuitesBase.sol";
import {ExternalDeployment} from "rain-deploy-0.1.56/src/abstract/RainDeployDeclarationChecks.sol";
import {LibRainDeployDeclaration} from "rain-deploy-0.1.56/src/lib/LibRainDeployDeclaration.sol";
import {LibRainDeployZoltuMechanism} from "rain-deploy-0.1.56/src/lib/LibRainDeployZoltuMechanism.sol";
import {LibRainDeployCloneMechanism} from "rain-factory-0.2.33/src/lib/LibRainDeployCloneMechanism.sol";
>>>>>>> origin/main
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_V8_ADDRESS,
    BYTECODE_HASH as CLONE_FACTORY_V8_CODEHASH
} from "rain-factory-deploy-0.2.22/src/generated/0_2_5/CloneFactory.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    BYTECODE_HASH as CONFIG_REGISTRY_CODEHASH
} from "rain-deploy-0.1.56/src/generated/0_1_29/ConfigRegistry.sol";
import {
    DEPLOYED_ADDRESS as CLONE_FACTORY_ADDRESS,
    BYTECODE_HASH as CLONE_FACTORY_CODEHASH
} from "rain-factory-deploy-0.2.22/src/generated/0_1_15/CloneFactory.sol";
import {
    DEPLOYED_ADDRESS as TOFU_DECIMALS_ADDRESS,
    BYTECODE_HASH as TOFU_DECIMALS_CODEHASH
} from "rain-tofu-erc20-decimals-deploy-0.1.10/src/generated/0_1_0/TOFUTokenDecimals.sol";
import {LibStoxDeployNetworks} from "../lib/LibStoxDeployNetworks.sol";
import {LibReleasedSuites} from "../lib/LibReleasedSuites.sol";
import {LibProdOrchestratorParams} from "../lib/LibProdOrchestratorParams.sol";
<<<<<<< HEAD
import {LibST0xOrchestratorProxy} from "../generated/LibST0xOrchestratorProxy.sol";
import {LibUnderlyingSnapshotCode} from "../generated/LibUnderlyingSnapshotCode.sol";
import {LibBeaconInvariants} from "../lib/LibBeaconInvariants.sol";
import {
    DEPLOYED_ADDRESS as STOX_RECEIPT_VAULT_0_1_30,
    RUNTIME_CODE as STOX_RECEIPT_VAULT_0_1_30_RUNTIME_CODE
} from "../generated/0_1_30/StoxReceiptVault.sol";
import {
    DEPLOYED_ADDRESS as STOX_WRAPPED_TOKEN_VAULT_0_1_1,
    RUNTIME_CODE as STOX_WRAPPED_TOKEN_VAULT_0_1_1_RUNTIME_CODE
} from "../generated/0_1_1/StoxWrappedTokenVault.sol";
import {
    DEPLOYED_ADDRESS as ST0X_ORCHESTRATOR_0_1_30,
    RUNTIME_CODE as ST0X_ORCHESTRATOR_0_1_30_RUNTIME_CODE
} from "../generated/0_1_30/ST0xOrchestrator.sol";

/// @notice A live beacon serves an implementation with no pinned runtime code.
/// @param implementation The unpinned implementation.
error UnpinnedLiveImplementation(address implementation);
=======
>>>>>>> origin/main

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
        view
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
        LibRainDeployDeclaration.addReleased(declared, LibReleasedSuites.releasedSuites());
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

<<<<<<< HEAD
    /// Puts the US assets authoriser on 0G alone, keeps the EU assets
    /// authoriser on every network, and puts every other candidate on every
    /// deployment network but 0G. So no check requires a candidate on 0G but
    /// the two clones, and no other dispatch reaches 0G. 0G runs the audited
    /// releases `LibStoxReleasedNetworks` keeps on it, and its tokens come from
    /// the 0G token creation, not the token suites.
    /// @param declared The declaration, mutated.
    function setCandidateNetworks(DeployDeclaration memory declared) internal pure {
        bytes32 euAuthoriser = keccak256(bytes(EU_AUTHORISER));
        bytes32 usAuthoriser = keccak256(bytes(US_AUTHORISER));
        string[] memory zerogOnly = new string[](1);
        zerogOnly[0] = LibStoxDeployNetworks.ZEROG;
        string[] memory offZerog = LibStoxDeployNetworks.networksWithout(LibStoxDeployNetworks.ZEROG);
        for (uint256 i = 0; i < declared.candidates.length; i++) {
            bytes32 suite = keccak256(bytes(declared.candidates[i].snapshot.suite));
            if (suite == euAuthoriser) continue;
            declared.candidates[i].snapshot.networks = suite == usAuthoriser ? zerogOnly : offZerog;
        }
    }

    function candidateSuites() internal pure returns (DeployCandidate[] memory) {
        DeployCandidate[] memory candidates = new DeployCandidate[](9);
        candidates[0] = anchored(
            zoltu(
                FACET,
                V4.STOX_CORPORATE_ACTIONS_FACET_CREATION_CODE_CANDIDATE,
                V4.STOX_CORPORATE_ACTIONS_FACET_CANDIDATE,
                V4.STOX_CORPORATE_ACTIONS_FACET_CODEHASH_CANDIDATE,
                V4.STOX_CORPORATE_ACTIONS_FACET_RUNTIME_CODE_CANDIDATE,
                FACET_PATH,
                one(TOFU_DECIMALS_ADDRESS, TOFU_DECIMALS_RUNTIME_CODE)
            )
        );
        candidates[1] = anchored(
            zoltu(
                RECEIPT,
                V4.STOX_RECEIPT_CREATION_CODE_CANDIDATE,
                V4.STOX_RECEIPT_CANDIDATE,
                V4.STOX_RECEIPT_CODEHASH_CANDIDATE,
                V4.STOX_RECEIPT_RUNTIME_CODE_CANDIDATE,
                RECEIPT_PATH,
                new DeployDependency[](0)
            )
        );
        candidates[2] = anchored(
            zoltu(
                RECEIPT_VAULT,
                V4.STOX_RECEIPT_VAULT_CREATION_CODE_CANDIDATE,
                V4.STOX_RECEIPT_VAULT_CANDIDATE,
                V4.STOX_RECEIPT_VAULT_CODEHASH_CANDIDATE,
                V4.STOX_RECEIPT_VAULT_RUNTIME_CODE_CANDIDATE,
                RECEIPT_VAULT_PATH,
                three(
                    V4.STOX_CORPORATE_ACTIONS_FACET_CANDIDATE,
                    V4.STOX_CORPORATE_ACTIONS_FACET_RUNTIME_CODE_CANDIDATE,
                    CONFIG_REGISTRY_ADDRESS,
                    CONFIG_REGISTRY_RUNTIME_CODE,
                    CLONE_FACTORY_V8_ADDRESS,
                    CLONE_FACTORY_V8_RUNTIME_CODE
                )
            )
        );
        candidates[3] = anchored(
            zoltu(
                WRAPPED_TOKEN_VAULT,
                V4.STOX_WRAPPED_TOKEN_VAULT_CREATION_CODE_CANDIDATE,
                V4.STOX_WRAPPED_TOKEN_VAULT_CANDIDATE,
                V4.STOX_WRAPPED_TOKEN_VAULT_CODEHASH_CANDIDATE,
                V4.STOX_WRAPPED_TOKEN_VAULT_RUNTIME_CODE_CANDIDATE,
                WRAPPED_TOKEN_VAULT_PATH,
                new DeployDependency[](0)
            )
        );
        candidates[4] = anchored(
            zoltu(
                AUTHORIZER,
                V4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_AUTHORIZER_V1_CREATION_CODE_CANDIDATE,
                V4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_AUTHORIZER_V1_CANDIDATE,
                V4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_AUTHORIZER_V1_CODEHASH_CANDIDATE,
                V4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_AUTHORIZER_V1_RUNTIME_CODE_CANDIDATE,
                AUTHORIZER_PATH,
                one(CONFIG_REGISTRY_ADDRESS, CONFIG_REGISTRY_RUNTIME_CODE)
            )
        );
        candidates[5] = anchored(
            zoltu(
                PAYMENT_MINT_AUTHORIZER,
                V4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_PAYMENT_MINT_AUTHORIZER_V1_CREATION_CODE_CANDIDATE,
                V4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_PAYMENT_MINT_AUTHORIZER_V1_CANDIDATE,
                V4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_PAYMENT_MINT_AUTHORIZER_V1_CODEHASH_CANDIDATE,
                V4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_PAYMENT_MINT_AUTHORIZER_V1_RUNTIME_CODE_CANDIDATE,
                PAYMENT_MINT_AUTHORIZER_PATH,
                new DeployDependency[](0)
            )
        );
        candidates[6] = anchored(
            zoltu(
                ORCHESTRATOR,
                V4.ST0X_ORCHESTRATOR_CREATION_CODE_CANDIDATE,
                V4.ST0X_ORCHESTRATOR_CANDIDATE,
                V4.ST0X_ORCHESTRATOR_CODEHASH_CANDIDATE,
                V4.ST0X_ORCHESTRATOR_RUNTIME_CODE_CANDIDATE,
                ORCHESTRATOR_PATH,
                four(
                    V4.STOX_RECEIPT_CANDIDATE,
                    V4.STOX_RECEIPT_RUNTIME_CODE_CANDIDATE,
                    V4.STOX_RECEIPT_VAULT_CANDIDATE,
                    V4.STOX_RECEIPT_VAULT_RUNTIME_CODE_CANDIDATE,
                    CONFIG_REGISTRY_ADDRESS,
                    CONFIG_REGISTRY_RUNTIME_CODE,
                    TOFU_DECIMALS_ADDRESS,
                    TOFU_DECIMALS_RUNTIME_CODE
                )
            )
        );
        candidates[7] = anchored(
            zoltu(
                ATTEST_SUB_PARSER,
                V4.ST0X_ATTEST_SUB_PARSER_CREATION_CODE_CANDIDATE,
                V4.ST0X_ATTEST_SUB_PARSER_CANDIDATE,
                V4.ST0X_ATTEST_SUB_PARSER_CODEHASH_CANDIDATE,
                V4.ST0X_ATTEST_SUB_PARSER_RUNTIME_CODE_CANDIDATE,
                ATTEST_SUB_PARSER_PATH,
                new DeployDependency[](0)
            )
        );
        candidates[8] = anchored(
            zoltu(
                GOVERNANCE_TIMELOCK,
                V4.STOX_GOVERNANCE_TIMELOCK_CREATION_CODE_CANDIDATE,
                V4.STOX_GOVERNANCE_TIMELOCK_CANDIDATE,
                V4.STOX_GOVERNANCE_TIMELOCK_CODEHASH_CANDIDATE,
                V4.STOX_GOVERNANCE_TIMELOCK_RUNTIME_CODE_CANDIDATE,
                GOVERNANCE_TIMELOCK_PATH,
                one(CONFIG_REGISTRY_ADDRESS, CONFIG_REGISTRY_RUNTIME_CODE)
            )
        );
        return candidates;
    }

    /// The authoriser: a clone of the candidate authoriser whose init data names
    /// the registry binding for its initial admin, so its address is the same on
    /// every network.
    /// @return The clone.
    function candidateAuthoriserClones() internal pure returns (CloneDeploy[] memory) {
        CloneDeploy[] memory clones = new CloneDeploy[](1);
        clones[0] = CloneDeploy({
            suite: AUTHORISER,
            factory: CLONE_FACTORY_ADDRESS,
            implementation: LibAuthoriserClone.implementation(),
            data: LibAuthoriserClone.cloneData(),
            initDataPerNetwork: false,
            initData: LibRainDeployClone.noInitDataPerNetwork,
            salt: AUTHORISER_CLONE_SALT,
            dependencies: two(
                CLONE_FACTORY_ADDRESS,
                CLONE_FACTORY_RUNTIME_CODE,
                LibAuthoriserClone.implementation(),
                V4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_AUTHORIZER_V1_RUNTIME_CODE_CANDIDATE
            )
        });
        return clones;
    }

    /// The underlying snapshot root and shards: pure data, Zoltu-deployed, no source artifact.
    function underlyingSnapshotSuites() internal pure returns (DeployCandidate[] memory) {
        DeploySuite[] memory shards = underlyingSnapshotShardSuites();
        DeployCandidate[] memory candidates = new DeployCandidate[](shards.length + 1);
        candidates[0] = unanchored(underlyingSnapshotRootSuite(), UNDERLYING_SNAPSHOT_UNANCHORABLE_REASON);
        for (uint256 i = 0; i < shards.length; i++) {
            candidates[i + 1] = unanchored(shards[i], UNDERLYING_SNAPSHOT_UNANCHORABLE_REASON);
        }
        return candidates;
    }

    function underlyingSnapshotShardSuites() internal pure returns (DeploySuite[] memory) {
        bytes[] memory codes = LibUnderlyingSnapshotCode.shardCreationCodes();
        DeploySuite[] memory shards = new DeploySuite[](codes.length);
        for (uint256 i = 0; i < codes.length; i++) {
            shards[i] = dataZoltu(
                underlyingSnapshotShardSuite(i), codes[i], UNDERLYING_SNAPSHOT_SHARD_PATH, new DeployDependency[](0)
            );
        }
        return shards;
    }

    /// The shard addresses in the root's data sit after its RETURN, so its code reaches none of them.
    function underlyingSnapshotRootSuite() internal pure returns (DeploySuite memory) {
        return dataZoltu(
            UNDERLYING_SNAPSHOT_ROOT,
            LibUnderlyingSnapshotCode.ROOT_CREATION_CODE,
            UNDERLYING_SNAPSHOT_ROOT_PATH,
            new DeployDependency[](0)
        );
    }

    /// Suite keys allow only lowercase letters and hyphens, so the shard index is base-26 in a-z.
    function underlyingSnapshotShardSuite(uint256 index) internal pure returns (string memory) {
        // 0x61 + index % 26 is at most 0x7a.
        // forge-lint: disable-next-line(unsafe-typecast)
        bytes memory key = abi.encodePacked(bytes1(uint8(0x61 + index % 26)));
        for (index /= 26; index > 0; index /= 26) {
            // forge-lint: disable-next-line(unsafe-typecast)
            key = abi.encodePacked(bytes1(uint8(0x61 + index % 26)), key);
        }
        return string.concat(UNDERLYING_SNAPSHOT_SHARD_PREFIX, string(key));
    }

    /// Zoltu suite for a LibDataContract creation code; its runtime is the prefix's trailing 0x00 then the data.
    function dataZoltu(
        string memory suite,
        bytes memory creationCode,
        string memory artifactPath,
        DeployDependency[] memory dependencies
    ) internal pure returns (DeploySuite memory) {
        bytes memory runtimeCode = Bytes.slice(creationCode, PREFIX_BYTES_LENGTH - 1);
        return zoltu(
            suite,
            creationCode,
            LibRainDeploy.zoltuAddress(creationCode),
            keccak256(runtimeCode),
            runtimeCode,
            artifactPath,
            dependencies
        );
    }

    /// The EU and US assets authorisers: clones of the 0.1.1 authoriser whose
    /// init data names each chain's token-owner Safe, so each address is per
    /// network. The US clone is only 0G's (`setCandidateNetworks`): every
    /// other chain's US clone is the first `clone` of the 0.1.1 factory.
    /// @return The clones.
    function authoriserClones() internal pure returns (CloneDeploy[] memory) {
        CloneDeploy[] memory clones = new CloneDeploy[](2);
        clones[0] = authoriserClone(EU_AUTHORISER, EU_AUTHORISER_SALT);
        clones[1] = authoriserClone(US_AUTHORISER, US_AUTHORISER_SALT);
        return clones;
    }

    /// An open-salt clone of the 0.1.1 authoriser with each chain's Safe as
    /// its initial admin.
    /// @param suite The suite key.
    /// @param salt The open salt.
    /// @return The clone.
    function authoriserClone(string memory suite, bytes32 salt) internal pure returns (CloneDeploy memory) {
        return CloneDeploy({
            suite: suite,
            factory: CLONE_FACTORY_ADDRESS,
            implementation: LibEuAuthoriserClone.implementation(),
            data: "",
            initDataPerNetwork: true,
            initData: LibEuAuthoriserClone.cloneData,
            salt: salt,
            dependencies: two(
                CLONE_FACTORY_ADDRESS,
                CLONE_FACTORY_RUNTIME_CODE,
                LibEuAuthoriserClone.implementation(),
                V4.STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_AUTHORIZER_V1_RUNTIME_CODE_0_1_1
            )
        });
    }

=======
>>>>>>> origin/main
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

<<<<<<< HEAD
    function addTokenSuites(DeployDeclaration memory declared, TokenConfig[] memory configs) internal view {
        LibCloneCandidates.addRegistryBeaconProxies(declared, tokenSuites(configs));
        LibCloneCandidates.addRegistryBeaconProxies(declared, wrapperSuites(configs));
    }

    function tokenSuites(TokenConfig[] memory configs) internal view returns (RegistryBeaconProxyDeploy[] memory) {
        RegistryBeaconProxyParams[] memory params = LibProdTokenParams.tokenParams(configs);
        RegistryBeaconProxyDeploy[] memory suites = new RegistryBeaconProxyDeploy[](params.length);
        for (uint256 i = 0; i < params.length; i++) {
            suites[i] = RegistryBeaconProxyDeploy({
                suite: string.concat(TOKEN_PREFIX, lowercase(configs[i].symbol)),
                factory: params[i].factory,
                registry: params[i].registry,
                authority: params[i].authority,
                beaconName: params[i].beaconName,
                beaconPerNetwork: beaconsOnNetworks(LibBeaconInvariants.RECEIPT_VAULT_BEACON_INDEX),
                data: params[i].data,
                salt: params[i].salt,
                dependencies: LibProdTokenParams.tokenDependencies(),
                runtimeCode: LibStoxTokenProxy.RUNTIME_CODE
            });
        }
        return suites;
    }

    function wrapperSuites(TokenConfig[] memory configs) internal view returns (RegistryBeaconProxyDeploy[] memory) {
        RegistryBeaconProxyParams[] memory params = LibProdTokenParams.wrapperParams(configs);
        RegistryBeaconProxyDeploy[] memory suites = new RegistryBeaconProxyDeploy[](params.length);
        for (uint256 i = 0; i < params.length; i++) {
            suites[i] = RegistryBeaconProxyDeploy({
                suite: string.concat(TOKEN_PREFIX, lowercase(configs[i].symbol), WRAPPER_SUFFIX),
                factory: params[i].factory,
                registry: params[i].registry,
                authority: params[i].authority,
                beaconName: params[i].beaconName,
                beaconPerNetwork: beaconsOnNetworks(LibBeaconInvariants.WRAPPED_TOKEN_VAULT_BEACON_INDEX),
                data: params[i].data,
                salt: params[i].salt,
                dependencies: LibProdTokenParams.wrapperDependencies(abi.decode(params[i].data, (address))),
                runtimeCode: LibStoxWrapperProxy.RUNTIME_CODE
            });
        }
        return suites;
    }

    function orchestratorProxySuites() internal view returns (RegistryBeaconProxyDeploy[] memory) {
        RegistryBeaconProxyParams memory params = LibProdOrchestratorParams.orchestratorParams();
        DeployDependency[] memory dependencies = new DeployDependency[](2);
        dependencies[0] =
            DeployDependency({deployedAddress: CLONE_FACTORY_V8_ADDRESS, runtimeCode: CLONE_FACTORY_V8_RUNTIME_CODE});
        dependencies[1] =
            DeployDependency({deployedAddress: CONFIG_REGISTRY_ADDRESS, runtimeCode: CONFIG_REGISTRY_RUNTIME_CODE});
        RegistryBeaconProxyDeploy[] memory suites = new RegistryBeaconProxyDeploy[](1);
        suites[0] = RegistryBeaconProxyDeploy({
            suite: ORCHESTRATOR_PROXY,
            factory: params.factory,
            registry: params.registry,
            authority: params.authority,
            beaconName: params.beaconName,
            beaconPerNetwork: beaconsOnNetworks(LibBeaconInvariants.ORCHESTRATOR_BEACON_INDEX),
            data: params.data,
            salt: params.salt,
            dependencies: dependencies,
            runtimeCode: LibST0xOrchestratorProxy.RUNTIME_CODE
        });
        return suites;
    }

    /// @notice Each candidate network's beacon at `index`, its codehash, and the registry beacon proxy over it, from
    /// pinned and derived per-chain data only, never the active chain's state.
    /// @param index A `LibBeaconInvariants` `*_BEACON_INDEX`.
    /// @return The per-network entries, in `LibStoxDeployNetworks.networksWithout(ZEROG)` order.
    function beaconsOnNetworks(uint256 index) internal view returns (RegistryBeaconOnNetwork[] memory) {
        string[] memory networks = LibStoxDeployNetworks.networksWithout(LibStoxDeployNetworks.ZEROG);
        SupportedNetwork[] memory configs = LibRainDeploy.supportedNetworkConfigs();
        RegistryBeaconOnNetwork[] memory entries = new RegistryBeaconOnNetwork[](networks.length);
        for (uint256 i = 0; i < networks.length; i++) {
            uint256 chainId = 0;
            for (uint256 j = 0; j < configs.length; j++) {
                if (keccak256(bytes(configs[j].name)) == keccak256(bytes(networks[i]))) {
                    chainId = configs[j].chainId;
                    break;
                }
            }
            address beacon = LibBeaconInvariants.prodDerivedBeaconsForChainId(chainId)[index];
            bytes memory proxyRuntimeCode = LibBeaconInvariants.registryBeaconProxyRuntimeCode(beacon);
            address implementation = LibBeaconInvariants.prodExpectedImplementationsForChainId(chainId)[index];
            entries[i] = RegistryBeaconOnNetwork({
                chainId: chainId,
                beacon: beacon,
                codeHash: LibBeaconInvariants.prodBeaconCodehashesForChainId(chainId)[index],
                proxyCodeHash: keccak256(proxyRuntimeCode),
                proxyRuntimeCode: proxyRuntimeCode,
                implementation: implementation,
                implementationRuntimeCode: liveImplementationRuntimeCode(implementation)
            });
        }
        return entries;
    }

    /// @notice The pinned runtime code of an implementation a live beacon serves.
    /// @param implementation An entry of `LibBeaconInvariants.prodExpectedImplementationsForChainId`.
    /// @return The implementation's pinned runtime code.
    function liveImplementationRuntimeCode(address implementation) internal pure returns (bytes memory) {
        if (implementation == STOX_RECEIPT_VAULT_0_1_30) return STOX_RECEIPT_VAULT_0_1_30_RUNTIME_CODE;
        if (implementation == STOX_WRAPPED_TOKEN_VAULT_0_1_1) return STOX_WRAPPED_TOKEN_VAULT_0_1_1_RUNTIME_CODE;
        if (implementation == ST0X_ORCHESTRATOR_0_1_30) return ST0X_ORCHESTRATOR_0_1_30_RUNTIME_CODE;
        revert UnpinnedLiveImplementation(implementation);
    }

    function zoltu(
        string memory suite,
        bytes memory creationCode,
        address deployedAddress,
        bytes32 bytecodeHash,
        bytes memory runtimeCode,
        string memory artifactPath,
        DeployDependency[] memory dependencies
    ) internal pure returns (DeploySuite memory) {
        return DeploySuite({
            suite: suite,
            creationCode: creationCode,
            storedDeployedAddress: deployedAddress,
            storedBytecodeHash: bytecodeHash,
            storedRuntimeCode: runtimeCode,
            artifactPath: artifactPath,
            dependencies: dependencies,
            mechanismData: LibRainDeployZoltuMechanism.mechanismData(),
            networks: new string[](0),
            describedByMeta: ""
        });
    }

    function anchored(DeploySuite memory snapshot) internal pure returns (DeployCandidate memory) {
        return DeployCandidate({snapshot: snapshot, unanchorableReason: ""});
    }

    function unanchored(DeploySuite memory snapshot, string memory reason)
        internal
        pure
        returns (DeployCandidate memory)
    {
        return DeployCandidate({snapshot: snapshot, unanchorableReason: reason});
    }

    function one(address deployedAddress, bytes memory runtimeCode) internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory deps = new DeployDependency[](1);
        deps[0] = DeployDependency({deployedAddress: deployedAddress, runtimeCode: runtimeCode});
        return deps;
    }

    function two(address a, bytes memory aRuntimeCode, address b, bytes memory bRuntimeCode)
        internal
        pure
        returns (DeployDependency[] memory)
    {
        DeployDependency[] memory deps = new DeployDependency[](2);
        deps[0] = DeployDependency({deployedAddress: a, runtimeCode: aRuntimeCode});
        deps[1] = DeployDependency({deployedAddress: b, runtimeCode: bRuntimeCode});
        return deps;
    }

    function three(
        address a,
        bytes memory aRuntimeCode,
        address b,
        bytes memory bRuntimeCode,
        address c,
        bytes memory cRuntimeCode
    ) internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory deps = new DeployDependency[](3);
        deps[0] = DeployDependency({deployedAddress: a, runtimeCode: aRuntimeCode});
        deps[1] = DeployDependency({deployedAddress: b, runtimeCode: bRuntimeCode});
        deps[2] = DeployDependency({deployedAddress: c, runtimeCode: cRuntimeCode});
        return deps;
    }

    function four(
        address a,
        bytes memory aRuntimeCode,
        address b,
        bytes memory bRuntimeCode,
        address c,
        bytes memory cRuntimeCode,
        address d,
        bytes memory dRuntimeCode
    ) internal pure returns (DeployDependency[] memory) {
        DeployDependency[] memory deps = new DeployDependency[](4);
        deps[0] = DeployDependency({deployedAddress: a, runtimeCode: aRuntimeCode});
        deps[1] = DeployDependency({deployedAddress: b, runtimeCode: bRuntimeCode});
        deps[2] = DeployDependency({deployedAddress: c, runtimeCode: cRuntimeCode});
        deps[3] = DeployDependency({deployedAddress: d, runtimeCode: dRuntimeCode});
        return deps;
=======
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
>>>>>>> origin/main
    }
}
