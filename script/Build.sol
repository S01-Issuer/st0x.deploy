// SPDX-License-Identifier: LicenseRef-DCL-1.0
// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd
pragma solidity =0.8.25;

import {Script} from "forge-std-1.17.0/src/Script.sol";
import {Vm, VmSafe} from "forge-std-1.17.0/src/Vm.sol";
import {DeployDependency, LibRainDeploy} from "rain-deploy-0.1.47/src/lib/LibRainDeploy.sol";
import {LibRainDeploySnapshot} from "rain-deploy-0.1.47/src/lib/LibRainDeploySnapshot.sol";
import {
    DeployCandidate,
    DeployDeclaration,
    DeploySuite
} from "rain-deploy-0.1.47/src/abstract/RainDeploySuitesBase.sol";
import {
    LibRainDeployRegistryBeaconProxy,
    RegistryBeaconProxyParams
} from "rain-factory-0.2.25/src/lib/LibRainDeployRegistryBeaconProxy.sol";
import {StoxDeploySuites} from "../src/abstract/StoxDeploySuites.sol";
import {LibProdTokenConfig} from "../src/lib/LibProdTokenConfig.sol";
import {LibSafeInvariants} from "../src/lib/LibSafeInvariants.sol";
import {LibProdTokenParams} from "../src/lib/LibProdTokenParams.sol";
import {LibStoxBeaconPerNetwork} from "../src/lib/LibStoxBeaconPerNetwork.sol";
import {LibProdDeployV4 as V4} from "../src/generated/LibProdDeployV4.sol";
import {StoxReceipt} from "../src/concrete/StoxReceipt.sol";
import {StoxReceiptVault} from "../src/concrete/StoxReceiptVault.sol";
import {StoxCorporateActionsFacet} from "../src/concrete/StoxCorporateActionsFacet.sol";
import {StoxWrappedTokenVault} from "../src/concrete/StoxWrappedTokenVault.sol";
import {StoxWrappedTokenVaultBeacon} from "../src/concrete/StoxWrappedTokenVaultBeacon.sol";
import {
    StoxOffchainAssetReceiptVaultAuthorizerV1
} from "../src/concrete/authorize/StoxOffchainAssetReceiptVaultAuthorizerV1.sol";
import {
    StoxOffchainAssetReceiptVaultPaymentMintAuthorizerV1
} from "../src/concrete/authorize/StoxOffchainAssetReceiptVaultPaymentMintAuthorizerV1.sol";
import {ST0xOrchestrator} from "../src/concrete/ST0xOrchestrator.sol";
import {ST0xOrchestratorBeacon} from "../src/concrete/ST0xOrchestratorBeacon.sol";
import {St0xAttestSubParser} from "../src/concrete/St0xAttestSubParser.sol";
import {StoxGovernanceTimelock} from "../src/concrete/StoxGovernanceTimelock.sol";
import {LibSt0xAttestSubParser, PARSE_META_BUILD_DEPTH} from "../src/lib/LibSt0xAttestSubParser.sol";
import {StoxReceiptBeacon} from "../src/concrete/StoxReceiptBeacon.sol";
import {StoxReceiptVaultBeacon} from "../src/concrete/StoxReceiptVaultBeacon.sol";
import {LibStoxConfig} from "../src/lib/LibStoxConfig.sol";
import {LibProdOrchestratorParams} from "../src/lib/LibProdOrchestratorParams.sol";
import {
    DEPLOYED_ADDRESS as CONFIG_REGISTRY_ADDRESS,
    RUNTIME_CODE as CONFIG_REGISTRY_RUNTIME_CODE
} from "rain-deploy-0.1.47/src/generated/0_1_29/ConfigRegistry.sol";
import {IConfigRegistryV5} from "rain-deploy-0.1.47/src/interface/IConfigRegistryV5.sol";
import {LibRegistryAuthority} from "rain-deploy-0.1.47/src/lib/LibRegistryAuthority.sol";
import {LibFs} from "rain-sol-codegen-0.1.39/src/lib/LibFs.sol";
import {LibCodeGen} from "rain-sol-codegen-0.1.39/src/lib/LibCodeGen.sol";
import {LibUnderlyingSnapshotBuilder, UnderlyingSnapshotRow} from "./LibUnderlyingSnapshotBuilder.sol";
import {TokenConfig, UNDERLYING_SNAPSHOT_AS_OF} from "../src/lib/LibProdTokenConfig.sol";
import {LibGenParseMeta} from "rainlang-0.2.42/src/lib/codegen/LibGenParseMeta.sol";

contract Build is Script, StoxDeploySuites {
    /// @notice The rolling "current source" snapshot tag — always `candidate`,
    /// never a version number. `src/generated/candidate/` is regenerated from
    /// the current source on every run; a numbered snapshot is frozen only when
    /// a release tag promotes `candidate` (see `script/cut-release.sh`).
    string constant CANDIDATE_TAG = "candidate";
    string constant RECORD_ROOT = "src/generated";
    string constant LIB_DIR = "src/lib";

    function deployTag() internal pure returns (string memory) {
        return CANDIDATE_TAG;
    }

    /// @notice The constant-name suffix for a tag dir. Numbered tags use the tag
    /// verbatim (`0_1_1`); the rolling `candidate` dir uses `CANDIDATE`.
    function tagSuffix(string memory tag) internal pure returns (string memory) {
        if (keccak256(bytes(tag)) == keccak256(bytes(CANDIDATE_TAG))) return "CANDIDATE";
        return tag;
    }

    /// @notice Snapshot file names, index-aligned with the Zoltu entries of
    /// `candidateSuites()`.
    function candidateContractNames() internal pure returns (string[13] memory) {
        string[13] memory names;
        names[0] = "StoxCorporateActionsFacet";
        names[1] = "StoxReceipt";
        names[2] = "StoxReceiptVault";
        names[3] = "StoxWrappedTokenVault";
        names[4] = "StoxWrappedTokenVaultBeacon";
        names[5] = "StoxOffchainAssetReceiptVaultAuthorizerV1";
        names[6] = "StoxOffchainAssetReceiptVaultPaymentMintAuthorizerV1";
        names[7] = "ST0xOrchestrator";
        names[8] = "St0xAttestSubParser";
        names[9] = "StoxGovernanceTimelock";
        names[10] = "StoxReceiptBeacon";
        names[11] = "StoxReceiptVaultBeacon";
        names[12] = "ST0xOrchestratorBeacon";
        return names;
    }

    function candidateCreationCodes() internal pure returns (bytes[13] memory) {
        bytes[13] memory codes;
        codes[0] = type(StoxCorporateActionsFacet).creationCode;
        codes[1] = type(StoxReceipt).creationCode;
        codes[2] = type(StoxReceiptVault).creationCode;
        codes[3] = type(StoxWrappedTokenVault).creationCode;
        codes[4] = type(StoxWrappedTokenVaultBeacon).creationCode;
        codes[5] = type(StoxOffchainAssetReceiptVaultAuthorizerV1).creationCode;
        codes[6] = type(StoxOffchainAssetReceiptVaultPaymentMintAuthorizerV1).creationCode;
        codes[7] = type(ST0xOrchestrator).creationCode;
        codes[8] = type(St0xAttestSubParser).creationCode;
        codes[9] = type(StoxGovernanceTimelock).creationCode;
        codes[10] = type(StoxReceiptBeacon).creationCode;
        codes[11] = type(StoxReceiptVaultBeacon).creationCode;
        codes[12] = type(ST0xOrchestratorBeacon).creationCode;
        return codes;
    }

    function run() external {
        // Generated code depends on no bound value.
        vm.etch(CONFIG_REGISTRY_ADDRESS, CONFIG_REGISTRY_RUNTIME_CODE);
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        IConfigRegistryV5(CONFIG_REGISTRY_ADDRESS)
            .registerV5(
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.ORCHESTRATOR_INITIAL_ADMIN_NAME,
                "address",
                abi.encode(address(1)),
                ""
            );
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        IConfigRegistryV5(CONFIG_REGISTRY_ADDRESS)
            .registerV5(
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.TIMELOCK_INITIAL_PROPOSER_NAME,
                "address",
                abi.encode(address(1)),
                ""
            );
        vm.prank(LibRegistryAuthority.ROOT_AUTHORITY);
        IConfigRegistryV5(CONFIG_REGISTRY_ADDRESS)
            .registerV5(
                LibRegistryAuthority.ROOT_AUTHORITY,
                LibStoxConfig.BEACON_INITIAL_OWNER_NAME,
                "address",
                abi.encode(address(1)),
                ""
            );
        buildSubParserPointers(address(new St0xAttestSubParser()));
        DeployCandidate[] memory candidates = candidateSuites();
        string[13] memory names = candidateContractNames();
        bytes[13] memory codes = candidateCreationCodes();
        for (uint256 i = 0; i < names.length; i++) {
            LibRainDeploySnapshot.writeSnapshot(
                vm, RECORD_ROOT, CANDIDATE_TAG, names[i], codes[i], candidates[i].snapshot.dependencies
            );
        }

        genProdLibs();
        genReleasedLibs(candidates);
        genTokenProxy();
        genWrapperProxy();
        genOrchestratorProxy();
        genUnderlyingSnapshot();
    }

    function genTokenProxy() internal {
        RegistryBeaconProxyParams memory params =
            LibProdTokenParams.tokenParams(LibProdTokenConfig.productionTokenConfigs())[0];
        genProxyLib(
            GEN_TOKEN_PROXY_PATH,
            "LibStoxTokenProxy",
            params,
            LibProdTokenParams.tokenDependencies(params.beaconPerNetwork)
        );
    }

    /// @notice Writes a proxy's runtime code on Base and on a 0.1.1-set chain. The proxy holds the beacon its
    /// binding resolves to as an immutable, so its code differs between the two beacon sets.
    function genProxyLib(
        string memory path,
        string memory libName,
        RegistryBeaconProxyParams memory params,
        DeployDependency[] memory dependencies
    ) internal {
        bytes memory codeBase = LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCodeOnNetwork(
            Vm(address(vm)), params, dependencies, LibSafeInvariants.BASE_CHAIN_ID
        );
        bytes memory code0_1_1 = LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCodeOnNetwork(
            Vm(address(vm)), params, dependencies, LibSafeInvariants.ETHEREUM_CHAIN_ID
        );
        writeGeneratedHeader(path);
        vm.writeLine(path, "");
        vm.writeLine(path, string.concat("library ", libName, " {"));
        vm.writeLine(path, "    /// @dev On Base, behind Base's V1 beacon set.");
        vm.writeLine(
            path,
            string.concat(
                '    bytes constant RUNTIME_CODE_BASE = hex"', vm.replace(vm.toString(codeBase), "0x", ""), '";'
            )
        );
        vm.writeLine(path, "");
        vm.writeLine(path, "    /// @dev On every other chain, behind the 0.1.1 beacon set.");
        vm.writeLine(
            path,
            string.concat(
                '    bytes constant RUNTIME_CODE_0_1_1 = hex"', vm.replace(vm.toString(code0_1_1), "0x", ""), '";'
            )
        );
        vm.writeLine(path, "}");
    }

    function genUnderlyingSnapshot() internal {
        TokenConfig[] memory configs = LibProdTokenConfig.productionTokenConfigs();
        UnderlyingSnapshotRow[] memory rows = new UnderlyingSnapshotRow[](configs.length);
        for (uint256 i = 0; i < configs.length; i++) {
            rows[i] = UnderlyingSnapshotRow(
                LibProdTokenParams.tokenAddress(configs[i]),
                configs[i].ticker,
                configs[i].underlyingName,
                configs[i].isin
            );
        }
        (bytes memory root, bytes[] memory shards) = LibUnderlyingSnapshotBuilder.build(UNDERLYING_SNAPSHOT_AS_OF, rows);
        string memory path = GEN_UNDERLYING_SNAPSHOT_PATH;
        writeGeneratedHeader(path);
        vm.writeLine(path, "");
        vm.writeLine(
            path,
            string.concat(
                "address constant UNDERLYING_SNAPSHOT_ROOT = ", vm.toString(LibRainDeploy.zoltuAddress(root)), ";"
            )
        );
        vm.writeLine(path, "");
        vm.writeLine(path, "library LibUnderlyingSnapshotCode {");
        vm.writeLine(
            path,
            string.concat('    bytes constant ROOT_CREATION_CODE = hex"', vm.replace(vm.toString(root), "0x", ""), '";')
        );
        vm.writeLine(path, "");
        vm.writeLine(path, "    function shardCreationCodes() internal pure returns (bytes[] memory) {");
        vm.writeLine(
            path, string.concat("        bytes[] memory codes = new bytes[](", vm.toString(shards.length), ");")
        );
        for (uint256 i = 0; i < shards.length; i++) {
            vm.writeLine(
                path,
                string.concat(
                    "        codes[", vm.toString(i), '] = hex"', vm.replace(vm.toString(shards[i]), "0x", ""), '";'
                )
            );
        }
        vm.writeLine(path, "        return codes;");
        vm.writeLine(path, "    }");
        vm.writeLine(path, "}");
    }

    function genWrapperProxy() internal {
        RegistryBeaconProxyParams memory params =
            LibProdTokenParams.wrapperParams(LibProdTokenConfig.productionTokenConfigs())[0];
        genProxyLib(
            GEN_WRAPPER_PROXY_PATH,
            "LibStoxWrapperProxy",
            params,
            LibProdTokenParams.wrapperDependencies(abi.decode(params.data, (address)), params.beaconPerNetwork)
        );
    }

    function genOrchestratorProxy() internal {
        bytes memory code = LibRainDeployRegistryBeaconProxy.registryBeaconProxyRuntimeCode(
            Vm(address(vm)),
            LibProdOrchestratorParams.orchestratorParams(),
            LibRainDeploy.zoltuAddress(type(ST0xOrchestratorBeacon).creationCode),
            LibRainDeploy.zoltuAddress(type(ST0xOrchestrator).creationCode),
            address(new ST0xOrchestrator()).code
        );
        writeGeneratedHeader(GEN_ORCHESTRATOR_PROXY_PATH);
        vm.writeLine(GEN_ORCHESTRATOR_PROXY_PATH, "");
        vm.writeLine(GEN_ORCHESTRATOR_PROXY_PATH, "library LibST0xOrchestratorProxy {");
        vm.writeLine(
            GEN_ORCHESTRATOR_PROXY_PATH,
            string.concat('    bytes constant RUNTIME_CODE = hex"', vm.replace(vm.toString(code), "0x", ""), '";')
        );
        vm.writeLine(GEN_ORCHESTRATOR_PROXY_PATH, "}");
    }

    /// @notice Writes `src/generated/St0xAttestSubParserPointers.sol`. The
    /// subparser embeds that file, so its candidate snapshot converges on the
    /// second run after a table changes. Run `script/build-meta.sh` first so
    /// the meta hash is of the current words.
    function buildSubParserPointers(address subParser) internal {
        LibFs.buildFileForContract(
            vm,
            subParser,
            "St0xAttestSubParserPointers",
            string.concat(
                LibCodeGen.describedByMetaHashConstantString(vm, "St0xAttestSubParser"),
                LibGenParseMeta.parseMetaConstantString(
                    vm, LibSt0xAttestSubParser.authoringMetaV2(), PARSE_META_BUILD_DEPTH
                ),
                LibCodeGen.subParserWordParsersConstantString(vm, St0xAttestSubParser(subParser)),
                LibCodeGen.operandHandlerFunctionPointersConstantString(vm, St0xAttestSubParser(subParser)),
                LibCodeGen.literalParserFunctionPointersConstantString(vm, St0xAttestSubParser(subParser))
            )
        );
    }

    /// @notice The key and artifact path each released lib is emitted with,
    /// index-aligned with `contractNames()`. Contracts with no candidate carry
    /// only those two fields.
    function releasedTemplates(DeployCandidate[] memory candidates) internal pure returns (DeploySuite[17] memory) {
        DeploySuite[17] memory templates;
        templates[0] = candidates[1].snapshot;
        templates[1] = candidates[2].snapshot;
        templates[2] = candidates[3].snapshot;
        templates[3].suite = UNIFIED_DEPLOYER;
        templates[3].artifactPath = UNIFIED_DEPLOYER_PATH;
        templates[4] = candidates[4].snapshot;
        templates[5].suite = WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER;
        templates[5].artifactPath = WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER_PATH;
        templates[6].suite = RECEIPT_VAULT_BEACON_SET_DEPLOYER;
        templates[6].artifactPath = RECEIPT_VAULT_BEACON_SET_DEPLOYER_PATH;
        templates[7] = candidates[5].snapshot;
        templates[8] = candidates[6].snapshot;
        templates[9] = candidates[0].snapshot;
        templates[10] = candidates[7].snapshot;
        templates[11].suite = ORCHESTRATOR_BEACON_SET_DEPLOYER;
        templates[11].artifactPath = ORCHESTRATOR_BEACON_SET_DEPLOYER_PATH;
        templates[12] = candidates[8].snapshot;
        templates[13] = candidates[9].snapshot;
        templates[14] = candidates[10].snapshot;
        templates[15] = candidates[11].snapshot;
        templates[16] = candidates[12].snapshot;
        return templates;
    }

    function genReleasedLibs(DeployCandidate[] memory candidates) internal {
        string[17] memory names = contractNames();
        DeploySuite[17] memory templates = releasedTemplates(candidates);
        string[] memory released = new string[](names.length);
        DeployDeclaration memory d = declaration();
        for (uint256 i = 0; i < names.length; i++) {
            LibRainDeploySnapshot.writeReleasedSuitesLib(vm, LIB_DIR, RECORD_ROOT, names[i], templates[i], d);
            released[i] = names[i];
        }
        LibRainDeploySnapshot.writeReleasedSuitesAggregate(vm, LIB_DIR, released);
    }

    // =========================================================================
    // Deploy-lib generation.
    //
    // Regenerates `src/generated/LibProdDeployV4.sol` (one versioned constant
    // set per release tag, each aliasing that tag's frozen `<tag>/*.sol`
    // exports) and `src/generated/LibProdDeployCurrent.sol` (unversioned
    // aliases of the current `deployTag()`), from the per-tag snapshots on
    // disk. Emitted line-by-line via `vm.writeLine` so no single string grows
    // large enough to trip stack-too-deep (via_ir is off).
    // =========================================================================

    string constant GEN_V4_PATH = "src/generated/LibProdDeployV4.sol";
    string constant GEN_CURRENT_PATH = "src/generated/LibProdDeployCurrent.sol";
    string constant GEN_TOKEN_PROXY_PATH = "src/generated/LibStoxTokenProxy.sol";
    string constant GEN_UNDERLYING_SNAPSHOT_PATH = "src/generated/LibUnderlyingSnapshotCode.sol";
    string constant GEN_WRAPPER_PROXY_PATH = "src/generated/LibStoxWrapperProxy.sol";
    string constant GEN_ORCHESTRATOR_PROXY_PATH = "src/generated/LibST0xOrchestratorProxy.sol";
    string constant GEN_OWNER = "0x8E4bdeec7CEB9570D440676345dA1dCe10329f5b";

    // REUSE-IgnoreStart  (the two SPDX lines below are the header EMITTED into
    // the generated files, not this script's own license — hide from reuse lint)
    string constant GEN_SPDX_LICENSE = "// SPDX-License-Identifier: LicenseRef-DCL-1.0";
    string constant GEN_SPDX_COPYRIGHT = "// SPDX-FileCopyrightText: Copyright (c) 2020 Rain Open Source Software Ltd";

    // REUSE-IgnoreEnd

    /// @notice Pointer filenames (record file names without `.sol`) in a fixed order.
    function contractNames() internal pure returns (string[17] memory names) {
        names[0] = "StoxReceipt";
        names[1] = "StoxReceiptVault";
        names[2] = "StoxWrappedTokenVault";
        names[3] = "StoxUnifiedDeployer";
        names[4] = "StoxWrappedTokenVaultBeacon";
        names[5] = "StoxWrappedTokenVaultBeaconSetDeployer";
        names[6] = "StoxOffchainAssetReceiptVaultBeaconSetDeployer";
        names[7] = "StoxOffchainAssetReceiptVaultAuthorizerV1";
        names[8] = "StoxOffchainAssetReceiptVaultPaymentMintAuthorizerV1";
        names[9] = "StoxCorporateActionsFacet";
        names[10] = "ST0xOrchestrator";
        names[11] = "ST0xOrchestratorBeaconSetDeployer";
        names[12] = "St0xAttestSubParser";
        names[13] = "StoxGovernanceTimelock";
        names[14] = "StoxReceiptBeacon";
        names[15] = "StoxReceiptVaultBeacon";
        names[16] = "ST0xOrchestratorBeacon";
    }

    /// @notice The constant BASE for each contract, in the same order.
    function contractBases() internal pure returns (string[17] memory bases) {
        bases[0] = "STOX_RECEIPT";
        bases[1] = "STOX_RECEIPT_VAULT";
        bases[2] = "STOX_WRAPPED_TOKEN_VAULT";
        bases[3] = "STOX_UNIFIED_DEPLOYER";
        bases[4] = "STOX_WRAPPED_TOKEN_VAULT_BEACON";
        bases[5] = "STOX_WRAPPED_TOKEN_VAULT_BEACON_SET_DEPLOYER";
        bases[6] = "STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON_SET_DEPLOYER";
        bases[7] = "STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_AUTHORIZER_V1";
        bases[8] = "STOX_OFFCHAIN_ASSET_RECEIPT_VAULT_PAYMENT_MINT_AUTHORIZER_V1";
        bases[9] = "STOX_CORPORATE_ACTIONS_FACET";
        bases[10] = "ST0X_ORCHESTRATOR";
        bases[11] = "ST0X_ORCHESTRATOR_BEACON_SET_DEPLOYER";
        bases[12] = "ST0X_ATTEST_SUB_PARSER";
        bases[13] = "STOX_GOVERNANCE_TIMELOCK";
        bases[14] = "STOX_RECEIPT_BEACON";
        bases[15] = "STOX_RECEIPT_VAULT_BEACON";
        bases[16] = "ST0X_ORCHESTRATOR_BEACON";
    }

    /// @notice The last path segment of `path` (the basename).
    function baseName(string memory path) internal pure returns (string memory) {
        bytes memory b = bytes(path);
        uint256 start = 0;
        for (uint256 i = 0; i < b.length; i++) {
            if (b[i] == "/") start = i + 1;
        }
        bytes memory out = new bytes(b.length - start);
        for (uint256 i = start; i < b.length; i++) {
            out[i - start] = b[i];
        }
        return string(out);
    }

    /// @notice True if `name` matches `\d+_\d+_\d+` (a release-tag dir name).
    function isTagName(string memory name) internal pure returns (bool) {
        bytes memory b = bytes(name);
        if (b.length == 0) return false;
        uint256 underscores = 0;
        bool prevDigit = false;
        for (uint256 i = 0; i < b.length; i++) {
            if (b[i] == "_") {
                if (!prevDigit) return false;
                underscores++;
                prevDigit = false;
            } else if (b[i] >= "0" && b[i] <= "9") {
                prevDigit = true;
            } else {
                return false;
            }
        }
        return underscores == 2 && prevDigit;
    }

    /// @notice A monotonic sort key for an `a_b_c` tag (each component < 1e6).
    /// The non-numeric `candidate` tag sorts last (the rolling head after every
    /// frozen numbered release).
    function tagKey(string memory name) internal pure returns (uint256 key) {
        if (keccak256(bytes(name)) == keccak256(bytes(CANDIDATE_TAG))) return type(uint256).max;
        bytes memory b = bytes(name);
        uint256 num = 0;
        for (uint256 i = 0; i < b.length; i++) {
            if (b[i] == "_") {
                key = key * 1_000_000 + num;
                num = 0;
            } else {
                num = num * 10 + (uint8(b[i]) - 48);
            }
        }
        key = key * 1_000_000 + num;
    }

    /// @notice All release-tag dirs under `src/generated`, numeric-sorted
    /// (`readDir` order is unspecified, so an explicit sort keeps the
    /// generated output deterministic).
    function deployTags() internal view returns (string[] memory tags) {
        VmSafe.DirEntry[] memory entries = vm.readDir("src/generated");
        string[] memory tmp = new string[](entries.length);
        uint256 n = 0;
        for (uint256 i = 0; i < entries.length; i++) {
            if (!entries[i].isDir) continue;
            string memory name = baseName(entries[i].path);
            if (isTagName(name) || keccak256(bytes(name)) == keccak256(bytes(CANDIDATE_TAG))) {
                tmp[n] = name;
                n++;
            }
        }
        tags = new string[](n);
        for (uint256 i = 0; i < n; i++) {
            tags[i] = tmp[i];
        }
        for (uint256 i = 1; i < n; i++) {
            string memory cur = tags[i];
            uint256 curKey = tagKey(cur);
            uint256 j = i;
            while (j > 0 && tagKey(tags[j - 1]) > curKey) {
                tags[j] = tags[j - 1];
                j--;
            }
            tags[j] = cur;
        }
    }

    function pointerExists(string memory tag, string memory name) internal view returns (bool) {
        return vm.exists(string.concat("src/generated/", tag, "/", name, ".sol"));
    }

    function writeGeneratedHeader(string memory path) internal {
        vm.writeFile(path, "");
        vm.writeLine(path, GEN_SPDX_LICENSE);
        vm.writeLine(path, GEN_SPDX_COPYRIGHT);
        vm.writeLine(path, "pragma solidity ^0.8.25;");
        vm.writeLine(path, "");
        vm.writeLine(path, "// GENERATED by script/Build.sol. Do not edit.");
    }

    function v4ImportLine(string memory name, string memory base, string memory tag)
        internal
        pure
        returns (string memory)
    {
        string memory suffix = tagSuffix(tag);
        string memory head =
            string.concat("import {DEPLOYED_ADDRESS as ", base, "_ADDRESS_", suffix, "_GEN, BYTECODE_HASH as ", base);
        string memory mid = string.concat(
            "_CODEHASH_", suffix, "_GEN, CREATION_CODE as ", base, "_CREATION_", suffix, "_GEN, RUNTIME_CODE as ", base
        );
        string memory tail = string.concat("_RUNTIME_", suffix, '_GEN} from "./', tag, "/", name, '.sol";');
        return string.concat(head, mid, tail);
    }

    /// @notice Emit the four aliased constants for one (tag, contract).
    function emitV4Constants(string memory tag, string memory base) internal {
        string memory suffix = tagSuffix(tag);
        vm.writeLine(
            GEN_V4_PATH,
            string.concat("address constant ", base, "_", suffix, " = ", base, "_ADDRESS_", suffix, "_GEN;")
        );
        vm.writeLine(
            GEN_V4_PATH,
            string.concat("bytes32 constant ", base, "_CODEHASH_", suffix, " = ", base, "_CODEHASH_", suffix, "_GEN;")
        );
        vm.writeLine(
            GEN_V4_PATH,
            string.concat(
                "bytes constant ", base, "_CREATION_CODE_", suffix, " = ", base, "_CREATION_", suffix, "_GEN;"
            )
        );
        vm.writeLine(
            GEN_V4_PATH,
            string.concat("bytes constant ", base, "_RUNTIME_CODE_", suffix, " = ", base, "_RUNTIME_", suffix, "_GEN;")
        );
    }

    /// @notice Generate `LibProdDeployV4.sol`: one versioned alias set per tag.
    function genV4(string[] memory tags) internal {
        string[17] memory names = contractNames();
        string[17] memory bases = contractBases();

        writeGeneratedHeader(GEN_V4_PATH);
        for (uint256 t = 0; t < tags.length; t++) {
            for (uint256 c = 0; c < names.length; c++) {
                if (pointerExists(tags[t], names[c])) {
                    vm.writeLine(GEN_V4_PATH, v4ImportLine(names[c], bases[c], tags[t]));
                }
            }
        }
        vm.writeLine(GEN_V4_PATH, "");
        vm.writeLine(GEN_V4_PATH, "library LibProdDeployV4 {");
        vm.writeLine(GEN_V4_PATH, string.concat("address constant BEACON_INITIAL_OWNER = address(", GEN_OWNER, ");"));
        vm.writeLine(
            GEN_V4_PATH,
            "address constant STOX_PROD_AUTHORISER_V4_CLONE =" " address(0x315b16faa6eE413faBCa877d3851B3818369f0cD);"
        );
        vm.writeLine(
            GEN_V4_PATH,
            "bytes32 constant STOX_PROD_AUTHORISER_V4_CLONE_CODEHASH ="
            " 0x2089950d3cc1112dd66a58adcfadeadc490b50053ac67be8bc676b4a2dcd1717;"
        );
        // Ethereum V4 authoriser clone — a nonce-based `CloneFactory.clone`
        // deploy like Base's, so its address is not derivable and is carried
        // here as a literal. Shares the EIP-1167 codehash above: both chains'
        // clones embed the same authoriser impl, so both hash identically.
        //
        // The address is NOT chain-unique — a different clone occupies it on
        // Base — so a consumer must match the codehash, not merely find code.
        vm.writeLine(
            GEN_V4_PATH,
            "address constant STOX_PROD_AUTHORISER_V4_CLONE_ETHEREUM = address(0x66566cc91dEAf818859bD4b09B7903ac48998157);"
        );
        vm.writeLine(
            GEN_V4_PATH,
            "address constant STOX_PROD_AUTHORISER_V4_CLONE_HYPEREVM = address(0x66566cc91dEAf818859bD4b09B7903ac48998157);"
        );
        // Robinhood Chain and BNB Smart Chain V4 authoriser clones: the logged
        // addresses of the `20260619-deploy-v4-authoriser-clone` broadcasts.
        // `CloneFactory.clone` is a plain CREATE, so the address is a function
        // of the factory and its nonce alone; each chain's first clone from its
        // fresh factory (nonce 1) lands at the Ethereum / HyperEVM address. The
        // impl plays no part, which is why Base, same impl and factory, differs.
        vm.writeLine(
            GEN_V4_PATH,
            "address constant STOX_PROD_AUTHORISER_V4_CLONE_ROBINHOOD = address(0x66566cc91dEAf818859bD4b09B7903ac48998157);"
        );
        vm.writeLine(
            GEN_V4_PATH,
            "address constant STOX_PROD_AUTHORISER_V4_CLONE_BSC = address(0x66566cc91dEAf818859bD4b09B7903ac48998157);"
        );
        // 0G V4 authoriser clone: the CloneFactory 0.1.15 open-salt clone
        // `LibUsAuthoriserClone` derives, so the address commits to the 0G
        // Safe as initial admin and no other caller can land a clone there
        // with other init data.
        vm.writeLine(
            GEN_V4_PATH,
            "address constant STOX_PROD_AUTHORISER_V4_CLONE_ZEROG = address(0x6173C9ac3cCb2f6a2F175b0d1fb5DA86fDD5F221);"
        );
        vm.writeLine(GEN_V4_PATH, "uint256 constant V4_SWAP_DEADLINE = 1_793_491_200;");
        // ST0x orchestrator beacon + production instance — CREATE-derived
        // from the 0.1.30 orchestrator beacon-set deployer (itself a Zoltu
        // deploy), so chain-invariant like every Zoltu pin: the beacon is the
        // deployer constructor's CREATE at account nonce 1, and the instance
        // is the first `deploy()` call's BeaconProxy at nonce 2
        // (`20260818-deploy-orchestrator` refuses any other deployer state).
        // Carried as literals like the authoriser clone above;
        // `testOrchestratorBeaconPin` / `testOrchestratorInstancePin`
        // re-derive both from the deployer pin so a drifted literal fails a
        // test.
        vm.writeLine(
            GEN_V4_PATH,
            "address constant ST0X_ORCHESTRATOR_BEACON = address(0xb9DCd744b0413Dff0EDC70A5B229c7aa03734613);"
        );
        vm.writeLine(
            GEN_V4_PATH,
            "address constant ST0X_ORCHESTRATOR_INSTANCE = address(0x3A7387a484d87Aa8bBA45E98AAB401Ce4FBF03E2);"
        );
        for (uint256 t = 0; t < tags.length; t++) {
            for (uint256 c = 0; c < names.length; c++) {
                if (pointerExists(tags[t], names[c])) {
                    emitV4Constants(tags[t], bases[c]);
                }
            }
        }
        vm.writeLine(GEN_V4_PATH, "}");
    }

    /// @notice Generate `LibProdDeployCurrent.sol`: unversioned aliases of the
    /// current release tag.
    function genCurrent() internal {
        string memory tag = deployTag();
        string memory suffix = tagSuffix(tag);
        require(vm.exists(string.concat("src/generated/", tag)), "Build: current tag dir missing");
        string[17] memory names = contractNames();
        string[17] memory bases = contractBases();

        writeGeneratedHeader(GEN_CURRENT_PATH);
        vm.writeLine(GEN_CURRENT_PATH, 'import {LibProdDeployV4} from "./LibProdDeployV4.sol";');
        vm.writeLine(GEN_CURRENT_PATH, "");
        vm.writeLine(GEN_CURRENT_PATH, "library LibProdDeployCurrent {");
        vm.writeLine(GEN_CURRENT_PATH, string.concat('string constant DEPLOY_TAG = "', tag, '";'));
        vm.writeLine(
            GEN_CURRENT_PATH,
            "address constant STOX_PROD_AUTHORISER_V4_CLONE = LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE;"
        );
        vm.writeLine(
            GEN_CURRENT_PATH,
            "bytes32 constant STOX_PROD_AUTHORISER_V4_CLONE_CODEHASH = LibProdDeployV4.STOX_PROD_AUTHORISER_V4_CLONE_CODEHASH;"
        );
        for (uint256 c = 0; c < names.length; c++) {
            if (!pointerExists(tag, names[c])) continue;
            string memory base = bases[c];
            vm.writeLine(
                GEN_CURRENT_PATH,
                string.concat("address constant ", base, " = LibProdDeployV4.", base, "_", suffix, ";")
            );
            vm.writeLine(
                GEN_CURRENT_PATH,
                string.concat(
                    "bytes32 constant ", base, "_CODEHASH = LibProdDeployV4.", base, "_CODEHASH_", suffix, ";"
                )
            );
        }
        vm.writeLine(GEN_CURRENT_PATH, "}");
    }

    function genProdLibs() internal {
        string[] memory tags = deployTags();
        genV4(tags);
        genCurrent();
    }
}
