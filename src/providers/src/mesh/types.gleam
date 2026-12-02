import gleam/dict.{type Dict}
import gleam/erlang/process.{type Pid}
import gleam/option.{type Option}

pub type Scope {
  GlobalScope
  WorkflowScope(workflow_id: String)
  RoleScope(role: String)
  AgentScope(agent_id: String)
}

pub type ToolPredicate {
  AllowAllArgs
  AllowedDomains(domains: List(String))
  MaxAmountCents(limit_cents: Int)
  RequireHumanApprovalAboveCents(threshold_cents: Int)
}

pub type Constraint {
  AllowedTools(rules: Dict(String, ToolPredicate))
  EmergencyHalt(reason: String)
}

pub type VersionedConstraint {
  VersionedConstraint(key: String, revision: Int, constraint: Constraint)
}

pub type ProposedAction {
  InvokeTool(tool_name: String, idempotency_key: String, args: Dict(String, String))
}

pub type ValidationResult {
  Allowed(reservation_id: Option(String))
  Blocked(reason: String, synthetic_llm_feedback: String)
  RequiresApproval(approval_id: String, reason: String)
  Halted(reason: String)
}

pub type WorkerRef {
  WorkerRef(pid: Pid, task_tag: String)
}

pub type AgentStatus {
  Idle
  Running
  HaltedStatus(reason: String)
}

pub type MeshEnvelope {
  PolicyBroadcast(constraint: VersionedConstraint)
  KillSwitchBroadcast(reason: String)
  HandoffTask(from_agent: String, task_id: String, payload: String, canary: String)
}

pub type AgentState {
  AgentState(
    id: String,
    role: String,
    workflow_id: String,
    constraints: Dict(String, VersionedConstraint),
    active_worker: Option(WorkerRef),
    status: AgentStatus,
    consecutive_strikes: Int,
    max_strikes: Int,
    inbox: List(MeshEnvelope),
  )
}
