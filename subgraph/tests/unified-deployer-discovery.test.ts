import {
  afterEach,
  assert,
  clearStore,
  createMockedFunction,
  describe,
  test,
} from "matchstick-as";
import { Address } from "@graphprotocol/graph-ts";
import { Deployment as VaultDeployment } from "../generated/ReceiptVaultDeployer/OffchainAssetReceiptVaultBeaconSetDeployer";
import { Deployment } from "../generated/UnifiedDeployer/StoxUnifiedDeployer";
import { RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1 } from "../src/clonefactory";
import { DEPLOY_KEY, EARLY_BASE_TOKEN_KEY } from "../src/lib/deploysender";
import { handleReceiptVaultDeployment } from "../src/receiptvaultdeployer";
import { handleUnifiedDeployment } from "../src/unifieddeployer";
import {
  receiptVaultDeploymentLog,
  unifiedDeploymentLog,
} from "./event-mocks.test";

const UNIFIED_DEPLOYER = "0x81d0ecd58346bf2d484e7774f55eabc1aa3f4bcc";
const OUTSIDE_SENDER = "0x00000000000000000000000000000000000000ca";
const ASSET = "0x00000000000000000000000000000000000000da";
const EARLY_KEY_ASSET = "0x00000000000000000000000000000000000000db";
const UNIFIED_ASSET = "0x00000000000000000000000000000000000000dc";
const OUTSIDE_ASSET = "0x00000000000000000000000000000000000000dd";
const WRAPPER = "0x00000000000000000000000000000000000000e0";
const RECEIPT = "0x00000000000000000000000000000000000000f0";

function unifiedDeployment(
  sender: string,
  asset: string,
  blockNumber: i32,
  logIndex: i32,
): void {
  handleUnifiedDeployment(
    changetype<Deployment>(
      unifiedDeploymentLog(
        Address.fromString(UNIFIED_DEPLOYER),
        Address.fromString(sender),
        Address.fromString(asset),
        Address.fromString(WRAPPER),
        blockNumber,
        logIndex,
      ),
    ),
  );
}

function vaultDeployment(
  sender: string,
  vault: string,
  blockNumber: i32,
  logIndex: i32,
): void {
  let deployer = Address.fromString(RECEIPT_VAULT_BEACON_SET_DEPLOYER_0_1_1);
  // No beacon getter answers, so the vault is the only row this can write.
  let getters = [
    "iOffchainAssetReceiptVaultBeacon",
    "iReceiptBeacon",
    "I_OFFCHAIN_ASSET_RECEIPT_VAULT_BEACON",
    "I_RECEIPT_BEACON",
  ];
  for (let i = 0; i < getters.length; i++) {
    createMockedFunction(
      deployer,
      getters[i],
      getters[i].concat("():(address)"),
    ).reverts();
  }
  handleReceiptVaultDeployment(
    changetype<VaultDeployment>(
      receiptVaultDeploymentLog(
        deployer,
        Address.fromString(sender),
        Address.fromString(vault),
        Address.fromString(RECEIPT),
        blockNumber,
        logIndex,
      ),
    ),
  );
}

describe("Unified deployer vault discovery", () => {
  afterEach(clearStore);

  test("an outside sender's deployment leaves the store empty", () => {
    unifiedDeployment(OUTSIDE_SENDER, OUTSIDE_ASSET, 1000, 5);

    assert.entityCount("Contract", 0);
    assert.dataSourceCount("ReceiptVault", 0);
  });

  test("the deploy key's deployment indexes the asset and not the wrapper", () => {
    unifiedDeployment(DEPLOY_KEY, ASSET, 1000, 5);

    assert.entityCount("Contract", 1);
    assert.fieldEquals("Contract", ASSET, "kind", "RECEIPT_VAULT");
    assert.fieldEquals("Contract", ASSET, "firstIndexedBlock", "1000");
    assert.fieldEquals("Contract", ASSET, "ownerFromLog", "false");
    assert.notInStore("Contract", WRAPPER);
    assert.dataSourceCount("ReceiptVault", 1);
    assert.dataSourceExists("ReceiptVault", ASSET);
  });

  test("the early Base token key's deployment indexes the asset", () => {
    unifiedDeployment(EARLY_BASE_TOKEN_KEY, EARLY_KEY_ASSET, 1100, 5);

    assert.entityCount("Contract", 1);
    assert.fieldEquals("Contract", EARLY_KEY_ASSET, "kind", "RECEIPT_VAULT");
    assert.fieldEquals(
      "Contract",
      EARLY_KEY_ASSET,
      "firstIndexedBlock",
      "1100",
    );
    assert.dataSourceCount("ReceiptVault", 2);
    assert.dataSourceExists("ReceiptVault", EARLY_KEY_ASSET);
  });

  test("a replayed deployment writes one row", () => {
    unifiedDeployment(DEPLOY_KEY, ASSET, 1000, 5);
    unifiedDeployment(DEPLOY_KEY, ASSET, 1000, 5);

    assert.entityCount("Contract", 1);
    assert.fieldEquals("Contract", ASSET, "firstIndexedBlock", "1000");
    assert.dataSourceCount("ReceiptVault", 2);
  });

  test("a vault the vault deployer already indexed keeps the row it has", () => {
    vaultDeployment(DEPLOY_KEY, ASSET, 1000, 4);
    unifiedDeployment(DEPLOY_KEY, ASSET, 2000, 5);

    assert.entityCount("Contract", 1);
    assert.fieldEquals("Contract", ASSET, "firstIndexedBlock", "1000");
    assert.dataSourceCount("ReceiptVault", 2);
  });

  test("a vault st0x made through the unified deployer is indexed from the unified deployer's log", () => {
    vaultDeployment(UNIFIED_DEPLOYER, UNIFIED_ASSET, 3000, 4);
    assert.entityCount("Contract", 0);

    unifiedDeployment(DEPLOY_KEY, UNIFIED_ASSET, 3000, 5);

    assert.entityCount("Contract", 1);
    assert.fieldEquals("Contract", UNIFIED_ASSET, "kind", "RECEIPT_VAULT");
    assert.fieldEquals("Contract", UNIFIED_ASSET, "firstIndexedBlock", "3000");
    assert.dataSourceCount("ReceiptVault", 3);
    assert.dataSourceExists("ReceiptVault", UNIFIED_ASSET);
  });

  test("a vault an outside sender made through the unified deployer is not indexed", () => {
    vaultDeployment(UNIFIED_DEPLOYER, OUTSIDE_ASSET, 4000, 4);
    unifiedDeployment(OUTSIDE_SENDER, OUTSIDE_ASSET, 4000, 5);

    assert.entityCount("Contract", 0);
    assert.dataSourceCount("ReceiptVault", 3);
  });
});
