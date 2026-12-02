import gleam/erlang/process.{type Pid}
import mesh/types.{type MeshEnvelope, type Scope, AgentScope, GlobalScope, RoleScope, WorkflowScope}

@external(erlang, "pg_ffi", "join")
fn ffi_join(group: String, pid: Pid) -> Nil

@external(erlang, "pg_ffi", "get_members")
fn ffi_get_members(group: String) -> List(Pid)

@external(erlang, "pg_ffi", "broadcast")
fn ffi_broadcast(group: String, msg: MeshEnvelope) -> Int

pub fn scope_to_topic(scope: Scope) -> String {
  case scope {
    GlobalScope -> "scope:global"
    WorkflowScope(id) -> "scope:wf:" <> id
    RoleScope(role) -> "scope:role:" <> role
    AgentScope(id) -> "scope:agent:" <> id
  }
}

pub fn subscribe(scope: Scope, pid: Pid) -> Nil {
  ffi_join(scope_to_topic(scope), pid)
}

pub fn subscribe_agent_hierarchy(agent_id: String, role: String, workflow_id: String, pid: Pid) -> Nil {
  subscribe(GlobalScope, pid)
  subscribe(WorkflowScope(workflow_id), pid)
  subscribe(RoleScope(role), pid)
  subscribe(AgentScope(agent_id), pid)
}

pub fn get_subscribers(scope: Scope) -> List(Pid) {
  ffi_get_members(scope_to_topic(scope))
}

pub fn publish(scope: Scope, envelope: MeshEnvelope) -> Int {
  ffi_broadcast(scope_to_topic(scope), envelope)
}
