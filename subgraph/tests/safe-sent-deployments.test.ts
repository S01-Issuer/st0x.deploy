import {
  afterEach,
  assert,
  clearStore,
  createMockedFunction,
  dataSourceMock,
  describe,
  test,
} from "matchstick-as";
import { Address } from "@graphprotocol/graph-ts";
import { NewBeaconProxy } from "../generated/CloneFactoryV5/CloneFactoryV5";
import { NewRegistryBeaconProxy } from "../generated/CloneFactoryV6/CloneFactoryV6";
import { Deployment as OrchestratorDeployment } from "../generated/OrchestratorDeployer/ST0xOrchestratorBeaconSetDeployer";
import { Deployment as VaultDeployment } from "../generated/ReceiptVaultDeployer/OffchainAssetReceiptVaultBeaconSetDeployer";
import { SafeSetup } from "../generated/TokenOwnerSafe/Safe";
import { Deployment as UnifiedDeployment } from "../generated/UnifiedDeployer/StoxUnifiedDeployer";
import {
  BASE_RECEIPT_VAULT_BEACON,
  handleCloneFactoryV5NewBeaconProxy,
  handleCloneFactoryV6NewRegistryBeaconProxy,
} from "../src/clonefactory";
import { ContractKind } from "../src/lib/contract";
import { handleOrchestratorDeployment } from "../src/orchestratordeployer";
import { handleReceiptVaultDeployment } from "../src/receiptvaultdeployer";
import { handleSafeSetup } from "../src/safe";
import { handleUnifiedDeployment } from "../src/unifieddeployer";
import {
  newBeaconProxyLog,
  newRegistryBeaconProxyLog,
  orchestratorDeploymentLog,
  receiptVaultDeploymentLog,
  safeSetupLog,
  unifiedDeploymentLog,
} from "./event-mocks.test";

const SAFE = "0x000000000000000000000000000000000000005a";
const SAFE_OWNER = "0x00000000000000000000000000000000000000a1";
const EMITTER = "0x00000000000000000000000000000000000000ee";
const OTHER = "0x00000000000000000000000000000000000000ef";
const BEFORE_SETUP = "0x00000000000000000000000000000000000000b0";
const UNIFIED_VAULT = "0x00000000000000000000000000000000000000d1";
const DEPLOYER_VAULT = "0x00000000000000000000000000000000000000d2";
const ORCHESTRATOR = "0x00000000000000000000000000000000000000d3";
const V6_PROXY = "0x00000000000000000000000000000000000000d4";
const V5_PROXY = "0x00000000000000000000000000000000000000d5";

function setUpSafe(blockNumber: i32): void {
  handleSafeSetup(
    changetype<SafeSetup>(
      safeSetupLog(
        Address.fromString(SAFE),
        [Address.fromString(SAFE_OWNER)],
        1,
        blockNumber,
        0,
      ),
    ),
  );
}

function unifiedDeployment(asset: string, blockNumber: i32): void {
  handleUnifiedDeployment(
    changetype<UnifiedDeployment>(
      unifiedDeploymentLog(
        Address.fromString(EMITTER),
        Address.fromString(SAFE),
        Address.fromString(asset),
        Address.fromString(OTHER),
        blockNumber,
        1,
      ),
    ),
  );
}

function vaultDeployment(vault: string, blockNumber: i32): void {
  // No beacon getter answers, so the vault is the only row this can write.
  let getters = [
    "iOffchainAssetReceiptVaultBeacon",
    "iReceiptBeacon",
    "I_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON",
    "I_RECEIPT_BEACON",
  ];
  for (let i = 0; i < getters.length; i++) {
    createMockedFunction(
      Address.fromString(EMITTER),
      getters[i],
      getters[i].concat("():(address)"),
    ).reverts();
  }
  handleReceiptVaultDeployment(
    changetype<VaultDeployment>(
      receiptVaultDeploymentLog(
        Address.fromString(EMITTER),
        Address.fromString(SAFE),
        Address.fromString(vault),
        Address.fromString(OTHER),
        blockNumber,
        1,
      ),
    ),
  );
}

function orchestratorDeployment(orchestrator: string, blockNumber: i32): void {
  handleOrchestratorDeployment(
    changetype<OrchestratorDeployment>(
      orchestratorDeploymentLog(
        Address.fromString(EMITTER),
        Address.fromString(SAFE),
        Address.fromString(orchestrator),
        Address.fromString(OTHER),
        blockNumber,
        1,
      ),
    ),
  );
}

function v6Proxy(proxy: string, blockNumber: i32): void {
  dataSourceMock.setNetwork("base");
  handleCloneFactoryV6NewRegistryBeaconProxy(
    changetype<NewRegistryBeaconProxy>(
      newRegistryBeaconProxyLog(
        Address.fromString(EMITTER),
        Address.fromString(SAFE),
        Address.fromString(BASE_RECEIPT_VAULT_BEACON),
        Address.fromString(proxy),
        blockNumber,
        1,
      ),
    ),
  );
}

function v5Proxy(proxy: string, blockNumber: i32): void {
  dataSourceMock.setNetwork("base");
  handleCloneFactoryV5NewBeaconProxy(
    changetype<NewBeaconProxy>(
      newBeaconProxyLog(
        Address.fromString(EMITTER),
        Address.fromString(SAFE),
        Address.fromString(BASE_RECEIPT_VAULT_BEACON),
        Address.fromString(proxy),
        blockNumber,
        1,
      ),
    ),
  );
}

function assertSafeAndOneMore(
  address: string,
  kind: string,
  blockNumber: string,
): void {
  assert.entityCount("Contract", 2);
  assert.fieldEquals("Contract", SAFE, "kind", ContractKind.TOKEN_OWNER_SAFE);
  assert.fieldEquals("Contract", address, "kind", kind);
  assert.fieldEquals("Contract", address, "firstIndexedBlock", blockNumber);
  assert.notInStore("Contract", BEFORE_SETUP);
}

describe("Deployments the token owner Safe sent", () => {
  afterEach(() => {
    clearStore();
    dataSourceMock.resetValues();
  });

  test("the unified deployer indexes the Safe's deployment only after its setup", () => {
    unifiedDeployment(BEFORE_SETUP, 100);
    assert.entityCount("Contract", 0);
    assert.dataSourceCount("ReceiptVault", 0);

    setUpSafe(200);
    unifiedDeployment(UNIFIED_VAULT, 300);

    assertSafeAndOneMore(UNIFIED_VAULT, ContractKind.RECEIPT_VAULT, "300");
    assert.dataSourceCount("ReceiptVault", 1);
    assert.dataSourceExists("ReceiptVault", UNIFIED_VAULT);
  });

  test("the vault deployer indexes the Safe's deployment only after its setup", () => {
    vaultDeployment(BEFORE_SETUP, 100);
    assert.entityCount("Contract", 0);
    assert.dataSourceCount("ReceiptVault", 1);

    setUpSafe(200);
    vaultDeployment(DEPLOYER_VAULT, 300);

    assertSafeAndOneMore(DEPLOYER_VAULT, ContractKind.RECEIPT_VAULT, "300");
    assert.dataSourceCount("ReceiptVault", 2);
    assert.dataSourceExists("ReceiptVault", DEPLOYER_VAULT);
  });

  test("the orchestrator deployer indexes the Safe's deployment only after its setup", () => {
    orchestratorDeployment(BEFORE_SETUP, 100);
    assert.entityCount("Contract", 0);
    assert.dataSourceCount("Orchestrator", 0);

    setUpSafe(200);
    orchestratorDeployment(ORCHESTRATOR, 300);

    assertSafeAndOneMore(ORCHESTRATOR, ContractKind.ORCHESTRATOR, "300");
    assert.dataSourceCount("Orchestrator", 1);
    assert.dataSourceExists("Orchestrator", ORCHESTRATOR);
  });

  test("the V6 clone factory indexes the Safe's proxy only after its setup", () => {
    v6Proxy(BEFORE_SETUP, 100);
    assert.entityCount("Contract", 0);
    assert.dataSourceCount("ReceiptVault", 2);

    setUpSafe(200);
    v6Proxy(V6_PROXY, 300);

    assertSafeAndOneMore(V6_PROXY, ContractKind.RECEIPT_VAULT, "300");
    assert.dataSourceCount("ReceiptVault", 3);
    assert.dataSourceExists("ReceiptVault", V6_PROXY);
  });

  test("the V5 clone factory indexes the Safe's proxy only after its setup", () => {
    v5Proxy(BEFORE_SETUP, 100);
    assert.entityCount("Contract", 0);
    assert.dataSourceCount("ReceiptVault", 3);

    setUpSafe(200);
    v5Proxy(V5_PROXY, 300);

    assertSafeAndOneMore(V5_PROXY, ContractKind.RECEIPT_VAULT, "300");
    assert.dataSourceCount("ReceiptVault", 4);
    assert.dataSourceExists("ReceiptVault", V5_PROXY);
  });
});
