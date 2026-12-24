import { Deployment } from "../generated/UnifiedDeployer/StoxUnifiedDeployer";
import { ReceiptVault } from "../generated/templates";
import { ContractKind, createDiscoveredContract } from "./lib/contract";
import { isStoxDeploySender } from "./lib/deploysender";

/**
 * The unified deployer is the vault deployer's `sender` for every vault it
 * makes, so the caller is only in this event.
 */
export function handleUnifiedDeployment(event: Deployment): void {
  if (!isStoxDeploySender(event.params.sender)) {
    return;
  }
  if (
    createDiscoveredContract(
      event.params.asset,
      ContractKind.RECEIPT_VAULT,
      event.block.number,
      null,
      null,
    )
  ) {
    ReceiptVault.create(event.params.asset);
  }
}
