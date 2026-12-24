import { Address } from "@graphprotocol/graph-ts";
import { Contract } from "../../generated/schema";
import { ContractKind } from "./contract";

/** The key st0x.deploy's workflows broadcast with. */
export const DEPLOY_KEY = "0xE8c6eDE25f0E7fAfE8fBc34770FaBa27d56c0E76";

/** Sent 45 of Base's pinned tokens. */
export const EARLY_BASE_TOKEN_KEY =
  "0x21Cc8a5fe957a167cB92F12F4E658d755b00Be53";

/**
 * Whether a deployment's `sender` is st0x. Every deployer and factory indexed
 * here is open to any caller, so its sender is the only thing that says whose
 * deployment it is.
 */
export function isStoxDeploySender(sender: Address): boolean {
  if (
    sender.equals(Address.fromString(DEPLOY_KEY)) ||
    sender.equals(Address.fromString(EARLY_BASE_TOKEN_KEY))
  ) {
    return true;
  }
  let contract = Contract.load(sender);
  return contract !== null && contract.kind == ContractKind.TOKEN_OWNER_SAFE;
}
