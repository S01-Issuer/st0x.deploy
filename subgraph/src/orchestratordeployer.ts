import { Deployment } from "../generated/OrchestratorDeployer/ST0xOrchestratorBeaconSetDeployer";
import { Orchestrator } from "../generated/templates";
import { ContractKind, createDiscoveredContract } from "./lib/contract";
import { isStoxDeploySender } from "./lib/deploysender";

/**
 * Index an orchestrator st0x deployed, the moment its deployer announces it.
 * `deploy` is permissionless, so any other sender's orchestrator is a
 * lookalike and is left out.
 *
 * Nothing is seeded from the event's `owner` param. The orchestrator's
 * `RoleGranted(DEFAULT_ADMIN_ROLE, owner)` is emitted from `initialize` in this
 * same transaction, and graph-node re-matches the creating block against the
 * new template, so the grant arrives through `handleOrchestratorRoleGranted`
 * with its real log behind it. Writing it here too would invent a `RoleGrant`
 * row for a log that was already indexed.
 */
export function handleOrchestratorDeployment(event: Deployment): void {
  if (!isStoxDeploySender(event.params.sender)) {
    return;
  }
  if (
    createDiscoveredContract(
      event.params.orchestrator,
      ContractKind.ORCHESTRATOR,
      event.block.number,
      null,
      null,
    )
  ) {
    Orchestrator.create(event.params.orchestrator);
  }
}
