import { afterEach, assert, clearStore, describe, test } from "matchstick-as";
import { Address, BigInt } from "@graphprotocol/graph-ts";
import { ContractKind, getOrCreateContract } from "../src/lib/contract";
import {
  DEPLOY_KEY,
  EARLY_BASE_TOKEN_KEY,
  isStoxDeploySender,
} from "../src/lib/deploysender";

const CANDIDATE = "0x00000000000000000000000000000000000000ca";

function indexCandidateAs(kind: string): void {
  getOrCreateContract(Address.fromString(CANDIDATE), kind, BigInt.fromI32(1));
  assert.fieldEquals("Contract", CANDIDATE, "kind", kind);
}

function candidateIsStoxSender(): boolean {
  return isStoxDeploySender(Address.fromString(CANDIDATE));
}

describe("st0x deploy sender", () => {
  afterEach(clearStore);

  test("the deploy key is an st0x sender", () => {
    assert.assertTrue(isStoxDeploySender(Address.fromString(DEPLOY_KEY)));
  });

  test("the early Base token key is an st0x sender", () => {
    assert.assertTrue(
      isStoxDeploySender(Address.fromString(EARLY_BASE_TOKEN_KEY)),
    );
  });

  test("an unknown address is not an st0x sender", () => {
    assert.assertTrue(!candidateIsStoxSender());
  });

  test("an address is an st0x sender only once its token owner Safe row exists", () => {
    assert.assertTrue(!candidateIsStoxSender());

    indexCandidateAs(ContractKind.TOKEN_OWNER_SAFE);

    assert.assertTrue(candidateIsStoxSender());
  });

  test("a governance timelock row does not make its address an st0x sender", () => {
    indexCandidateAs(ContractKind.GOVERNANCE_TIMELOCK);

    assert.assertTrue(!candidateIsStoxSender());
  });

  test("a receipt vault row does not make its address an st0x sender", () => {
    indexCandidateAs(ContractKind.RECEIPT_VAULT);

    assert.assertTrue(!candidateIsStoxSender());
  });

  test("no other contract kind makes its address an st0x sender", () => {
    let kinds = [
      ContractKind.AUTHORIZER,
      ContractKind.ORCHESTRATOR,
      ContractKind.BEACON,
      ContractKind.CONFIG_REGISTRY,
      ContractKind.MIGRATION_REGISTRY,
      ContractKind.CONFIG_REGISTRY_V5,
      ContractKind.MIGRATION_REGISTRY_V5,
    ];
    for (let i = 0; i < kinds.length; i++) {
      clearStore();
      indexCandidateAs(kinds[i]);

      assert.assertTrue(!candidateIsStoxSender());
    }
  });
});
