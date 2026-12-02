import gateway/pii_hardened
import gleam/dict
import gleam/erlang/process
import gleam/option.{None}
import gleeunit
import gleeunit/should
import mesh/agent_actor
import mesh/bus
import mesh/dsl
import mesh/ledger
import mesh/types.{
  AgentScope, Allowed, Blocked, GlobalScope, Halted, HaltedStatus,
  HandoffTask, InvokeTool, KillSwitchBroadcast, PolicyBroadcast,
  RequiresApproval,
}
import mesh/validator

pub fn main() { gleeunit.main() }

pub fn atomic_budget_test() {
  ledger.init_workflow_budget("wf-test", 100)
  let assert ledger.Reserved(_, 60) = ledger.reserve_tokens("wf-test", 60)
  let assert ledger.InsufficientBudget(40) = ledger.reserve_tokens("wf-test", 60)
}

pub fn policy_guardrail_test() {
  let pol =
    dsl.policy()
    |> dsl.allow_tool_for_domains("send_email", ["@acme.com"])
    |> dsl.allow_tool_with_hitl_above_cents("issue_refund", 50_000)
    |> dsl.build_tool_policy(1)
  let st = types.AgentState("a1", "fin", "wf-test", dict.from_list([#("tools", pol)]), None, types.Idle, 0, 3, [])
  let assert Blocked(_, _) = validator.validate_action(st, InvokeTool("send_email", "1", dict.from_list([#("to", "evil@gmail.com")])))
  let assert Allowed(_) = validator.validate_action(st, InvokeTool("send_email", "2", dict.from_list([#("to", "ops@acme.com")])))
  let assert RequiresApproval(_, _) = validator.validate_action(st, InvokeTool("issue_refund", "3", dict.from_list([#("amount_cents", "75000")])))
}

pub fn mesh_live_killswitch_and_worker_preemption_test() {
  ledger.init_workflow_budget("wf-mesh-1", 10_000)
  let pol = dsl.policy() |> dsl.allow_tool("query_docs") |> dsl.build_tool_policy(1)
  let assert Ok(agent) = agent_actor.start_agent("mesh-agent-1", "researcher", "wf-mesh-1", pol, 3)

  // Spawn a dummy worker and attach it
  let worker_pid = process.start(fn() { process.sleep(60_000) }, False)
  process.send(agent, agent_actor.AttachWorker(types.WorkerRef(worker_pid, "job-1")))
  process.sleep(20)
  process.is_alive(worker_pid) |> should.be_true

  // Broadcast live kill-switch over GlobalScope :pg group
  let count = bus.publish(GlobalScope, KillSwitchBroadcast("Emergency containment"))
  { count >= 1 } |> should.be_true
  process.sleep(30)

  // Worker must be killed and agent must reject new actions with Halted
  process.is_alive(worker_pid) |> should.be_false
  let assert Halted("Emergency containment") = agent_actor.evaluate(agent, InvokeTool("query_docs", "k1", dict.new()), 10)
}

pub fn mesh_monotonic_revision_and_circuit_breaker_test() {
  ledger.init_workflow_budget("wf-mesh-2", 10_000)
  let pol_v2 = dsl.policy() |> dsl.allow_tool("query_docs") |> dsl.build_tool_policy(2)
  let assert Ok(agent) = agent_actor.start_agent("mesh-agent-2", "analyst", "wf-mesh-2", pol_v2, 2)

  // Older revision (rev 1) allowing delete_db must be ignored
  let stale_v1 = dsl.policy() |> dsl.allow_tool("delete_db") |> dsl.build_tool_policy(1)
  let _ = bus.publish(AgentScope("mesh-agent-2"), PolicyBroadcast(stale_v1))
  process.sleep(20)

  // Strike 1 & Strike 2 on unauthorized tool trips 2-strike circuit breaker
  let assert Blocked(_, _) = agent_actor.evaluate(agent, InvokeTool("delete_db", "k1", dict.new()), 10)
  let assert Blocked(_, _) = agent_actor.evaluate(agent, InvokeTool("delete_db", "k2", dict.new()), 10)

  let state = agent_actor.inspect_state(agent)
  case state.status {
    HaltedStatus(_) -> should.be_true(True)
    _ -> should.fail()
  }
}

pub fn mesh_handoff_delivery_test() {
  let pol = dsl.policy() |> dsl.allow_tool("query_docs") |> dsl.build_tool_policy(1)
  let assert Ok(target) = agent_actor.start_agent("executor-99", "executor", "wf-mesh-3", pol, 3)
  let reached = bus.publish(AgentScope("executor-99"), HandoffTask("planner-1", "task-7", "Run audit", "CANARY_1"))
  reached |> should.equal(1)
  process.sleep(20)
  let st = agent_actor.inspect_state(target)
  { st.inbox != [] } |> should.be_true
}

pub fn pii_luhn_verhoeff_test() {
  pii_hardened.verify_luhn("4532015112830366") |> should.be_true
  pii_hardened.verify_luhn("1234567890123456") |> should.be_false
  pii_hardened.verify_verhoeff("999999990019") |> should.be_true
}
