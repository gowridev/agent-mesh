import gleam/dict
import gleam/dynamic/decode
import gleam/erlang/process.{type Subject}
import gleam/option.{None, Some}
import gleam/otp/actor
import mesh/bus
import mesh/ledger
import mesh/types.{
  type AgentState, type MeshEnvelope, type ProposedAction, type ValidationResult,
  type VersionedConstraint, type WorkerRef, AgentState, Allowed, Blocked,
  EmergencyHalt, Halted, HaltedStatus, HandoffTask, Idle, KillSwitchBroadcast,
  PolicyBroadcast, RequiresApproval, Running, VersionedConstraint,
}
import mesh/validator

@external(erlang, "ledger_ffi", "register_agent")
fn ffi_register_agent(agent_id: String, subj: Subject(AgentMsg)) -> Nil

@external(erlang, "ledger_ffi", "lookup_agent")
fn ffi_lookup_agent(agent_id: String) -> Result(Subject(AgentMsg), Nil)

pub type AgentMsg {
  EvaluateAction(action: ProposedAction, token_cost: Int, reply: Subject(ValidationResult))
  AttachWorker(worker: WorkerRef)
  ClearWorker
  GetState(reply: Subject(AgentState))
  MeshEvent(envelope: MeshEnvelope)
}

pub fn start_agent(
  id: String,
  role: String,
  workflow_id: String,
  initial_policy: VersionedConstraint,
  max_strikes: Int,
) -> Result(Subject(AgentMsg), actor.StartError) {
  let res =
    actor.start_spec(actor.Spec(
      init: fn() {
        let self_pid = process.self()
        bus.subscribe_agent_hierarchy(id, role, workflow_id, self_pid)
        let subj = process.new_subject()
        ffi_register_agent(id, subj)
        let selector =
          process.new_selector()
          |> process.selecting(subj, fn(m) { m })
          |> process.selecting_anything(fn(raw) {
            case decode.run(raw, envelope_decoder()) {
              Ok(env) -> MeshEvent(env)
              Error(_) -> ClearWorker
            }
          })
        let init_state =
          AgentState(
            id: id,
            role: role,
            workflow_id: workflow_id,
            constraints: dict.from_list([#(initial_policy.key, initial_policy)]),
            active_worker: None,
            status: Idle,
            consecutive_strikes: 0,
            max_strikes: max_strikes,
            inbox: [],
          )
        actor.Ready(init_state, selector)
      },
      init_timeout: 2000,
      loop: handle_message,
    ))
  res
}

pub fn get_or_spawn(
  id: String,
  role: String,
  workflow_id: String,
  default_policy: VersionedConstraint,
) -> Subject(AgentMsg) {
  case ffi_lookup_agent(id) {
    Ok(subj) -> subj
    Error(_) -> {
      let assert Ok(subj) = start_agent(id, role, workflow_id, default_policy, 3)
      subj
    }
  }
}

pub fn evaluate(subj: Subject(AgentMsg), action: ProposedAction, token_cost: Int) -> ValidationResult {
  process.call(subj, fn(reply) { EvaluateAction(action, token_cost, reply) }, 5000)
}

pub fn inspect_state(subj: Subject(AgentMsg)) -> AgentState {
  process.call(subj, GetState, 2000)
}

fn handle_message(msg: AgentMsg, state: AgentState) -> actor.Next(AgentMsg, AgentState) {
  case msg {
    GetState(reply) -> {
      process.send(reply, state)
      actor.continue(state)
    }

    AttachWorker(worker) ->
      actor.continue(AgentState(..state, active_worker: Some(worker), status: Running))

    ClearWorker ->
      actor.continue(AgentState(..state, active_worker: None, status: Idle))

    EvaluateAction(action, token_cost, reply) -> {
      case validator.validate_action(state, action) {
        Halted(r) -> {
          process.send(reply, Halted(r))
          actor.continue(state)
        }
        RequiresApproval(aid, r) -> {
          process.send(reply, RequiresApproval(aid, r))
          actor.continue(state)
        }
        Blocked(reason, fb) -> {
          let strikes = state.consecutive_strikes + 1
          let next_state = case strikes >= state.max_strikes {
            True -> {
              kill_active_worker(state.active_worker)
              AgentState(
                ..state,
                consecutive_strikes: strikes,
                active_worker: None,
                status: HaltedStatus("Circuit breaker tripped after consecutive policy violations: " <> reason),
              )
            }
            False -> AgentState(..state, consecutive_strikes: strikes)
          }
          process.send(reply, Blocked(reason, fb))
          actor.continue(next_state)
        }
        Allowed(_) -> {
          case ledger.reserve_tokens(state.workflow_id, token_cost) {
            ledger.InsufficientBudget(rem) -> {
              process.send(
                reply,
                Blocked(
                  "Workflow token budget exhausted",
                  "SYSTEM POLICY: Workflow budget exhausted (remaining=" <> inspect_int(rem) <> ").",
                ),
              )
              actor.continue(state)
            }
            ledger.Reserved(res_id, _) -> {
              process.send(reply, Allowed(Some(res_id)))
              actor.continue(AgentState(..state, consecutive_strikes: 0))
            }
          }
        }
      }
    }

    MeshEvent(envelope) ->
      case envelope {
        KillSwitchBroadcast(reason) -> {
          kill_active_worker(state.active_worker)
          let halt_vc = VersionedConstraint("emergency_halt", 999_999, EmergencyHalt(reason))
          let next_constraints = dict.insert(state.constraints, "emergency_halt", halt_vc)
          actor.continue(AgentState(
            ..state,
            constraints: next_constraints,
            active_worker: None,
            status: HaltedStatus(reason),
          ))
        }

        PolicyBroadcast(incoming) -> {
          let should_apply = case dict.get(state.constraints, incoming.key) {
            Error(_) -> True
            Ok(existing) -> incoming.revision > existing.revision
          }
          case should_apply {
            False -> actor.continue(state)
            True -> {
              let next_constraints = dict.insert(state.constraints, incoming.key, incoming)
              case incoming.constraint {
                EmergencyHalt(reason) -> {
                  kill_active_worker(state.active_worker)
                  actor.continue(AgentState(
                    ..state,
                    constraints: next_constraints,
                    active_worker: None,
                    status: HaltedStatus(reason),
                  ))
                }
                _ -> actor.continue(AgentState(..state, constraints: next_constraints))
              }
            }
          }
        }

        HandoffTask(_, _, _, _) ->
          actor.continue(AgentState(..state, inbox: [envelope, ..state.inbox]))
      }
  }
}

fn kill_active_worker(worker: option.Option(WorkerRef)) -> Nil {
  case worker {
    Some(WorkerRef(pid, _)) -> process.kill(pid)
    None -> Nil
  }
}

fn inspect_int(n: Int) -> String {
  case n {
    0 -> "0"
    _ -> "non_zero"
  }
}

fn envelope_decoder() -> decode.Decoder(MeshEnvelope) {
  decode.dynamic
  |> decode.then(fn(dyn) {
    case unsafe_coerce_envelope(dyn) {
      Ok(env) -> decode.success(env)
      Error(_) -> decode.failure(KillSwitchBroadcast(""), "MeshEnvelope")
    }
  })
}

@external(erlang, "gleam_stdlib", "identity")
fn identity(a: a) -> b

fn unsafe_coerce_envelope(dyn: decode.Dynamic) -> Result(MeshEnvelope, Nil) {
  Ok(identity(dyn))
}
