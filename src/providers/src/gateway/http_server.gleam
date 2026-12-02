import gateway/pii_hardened.{type CompiledPiiRule}
import gateway/proxy_plumbing
import gleam/bit_array
import gleam/bytes_tree
import gleam/dict
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/float
import gleam/http.{Get, Post}
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/int
import gleam/json
import gleam/list
import gleam/result
import mesh/agent_actor
import mesh/bus
import mesh/dsl
import mesh/janitor
import mesh/ledger
import mesh/types.{
  type VersionedConstraint, AgentScope, Allowed, Blocked, GlobalScope, Halted,
  HandoffTask, InvokeTool, KillSwitchBroadcast, RequiresApproval, RoleScope,
  WorkflowScope,
}
import mist.{type Connection, type ResponseData}

@external(erlang, "ledger_ffi", "is_draining")
fn ffi_is_draining() -> Bool

@external(erlang, "cluster_ffi", "connect_peers")
fn ffi_connect_peers(peers_csv: String) -> Int

@external(erlang, "cluster_ffi", "connected_nodes")
fn ffi_connected_nodes() -> List(String)

@external(erlang, "os", "getenv")
fn erl_getenv(name: String) -> Result(String, a)

pub fn start(port: Int) {
  proxy_plumbing.init_pool()
  let peers = erl_getenv("PEER_NODES") |> result.unwrap("")
  let _ = ffi_connect_peers(peers)
  let assert Ok(_) = janitor.start(60_000)
  ledger.init_workflow_budget("wf-prod-101", 50_000)
  let policy =
    dsl.policy()
    |> dsl.allow_tool("query_docs")
    |> dsl.allow_tool_for_domains("send_email", ["@acme.com"])
    |> dsl.allow_tool_with_hitl_above_cents("issue_refund", 50_000)
    |> dsl.build_tool_policy(revision: 1)
  let _ = agent_actor.get_or_spawn("agent-default", "finance", "wf-prod-101", policy)
  let rules = pii_hardened.compile_static_rules()
  let assert Ok(_) =
    mist.new(fn(req) { route(req, rules, policy) })
    |> mist.port(port)
    |> mist.start_http
  process.sleep_forever()
}

fn route(req: Request(Connection), rules: List(CompiledPiiRule), policy: VersionedConstraint) -> Response(ResponseData) {
  case ffi_is_draining() {
    True -> json_resp(503, "{\"error\":\"draining\"}")
    False ->
      case proxy_plumbing.handle_cors(req, "req-1") {
        Ok(cors) -> cors
        Error(_) ->
          case req.method, request.path_segments(req) {
            Get, ["healthz"] -> {
              let nodes = ffi_connected_nodes()
              let body =
                json.object([
                  #("status", json.string("healthy")),
                  #("runtime", json.string("beam")),
                  #("cluster_nodes", json.array(nodes, json.string)),
                ])
                |> json.to_string
              json_resp(200, body)
            }
            Get, ["metrics"] ->
              response.new(200)
              |> response.set_header("content-type", "text/plain; version=0.0.4")
              |> response.set_body(mist.Bytes(bytes_tree.from_string("agent_fuse_up 1\n")))
            Post, ["mcp"] -> handle_mcp(req, rules, policy)
            Post, ["mesh", "handoff"] -> handle_handoff(req, rules)
            Post, ["admin", "policies", "halt"] -> handle_halt(req)
            _, _ -> json_resp(404, "{\"error\":\"not_found\"}")
          }
      }
  }
}

fn handle_halt(req: Request(Connection)) -> Response(ResponseData) {
  let reason = case mist.read_body(req, 65_536) {
    Ok(b) -> {
      let raw = bit_array.to_string(b.body) |> result.unwrap("{}")
      let dec = {
        use r <- decode.optional_field("reason", "Operator triggered emergency kill-switch", decode.string)
        decode.success(r)
      }
      json.parse(raw, dec) |> result.unwrap("Operator triggered emergency kill-switch")
    }
    Error(_) -> "Operator triggered emergency kill-switch"
  }
  let notified = bus.publish(GlobalScope, KillSwitchBroadcast(reason))
  let body =
    json.object([
      #("status", json.string("broadcast_dispatched")),
      #("scope", json.string("global")),
      #("agents_notified", json.int(notified)),
      #("reason", json.string(reason)),
    ])
    |> json.to_string
  json_resp(200, body)
}

fn handle_handoff(req: Request(Connection), rules: List(CompiledPiiRule)) -> Response(ResponseData) {
  case mist.read_body(req, 1_048_576) {
    Error(_) -> json_resp(413, "{\"error\":\"too_large\"}")
    Ok(b) -> {
      let raw = bit_array.to_string(b.body) |> result.unwrap("{}")
      let dec = {
        use from_id <- decode.field("from_agent", decode.string)
        use to_id <- decode.field("to_agent", decode.string)
        use task_id <- decode.field("task_id", decode.string)
        use payload <- decode.field("payload", decode.string)
        decode.success(#(from_id, to_id, task_id, payload))
      }
      case json.parse(raw, dec) {
        Error(_) -> json_resp(400, "{\"error\":\"invalid_handoff_payload\"}")
        Ok(#(from_id, to_id, task_id, payload)) -> {
          case pii_hardened.scrub(payload, "CANARY_wf-prod-101", rules) {
            pii_hardened.BlockedByPii(reason) ->
              json_resp(403, "{\"error\":\"pii_canary_blocked\",\"reason\":\"" <> reason <> "\"}")
            pii_hardened.CleanOrMasked(clean_payload) -> {
              let delivered =
                bus.publish(
                  AgentScope(to_id),
                  HandoffTask(from_id, task_id, clean_payload, "CANARY_wf-prod-101"),
                )
              let resp =
                json.object([
                  #("status", json.string("handoff_dispatched")),
                  #("to_agent", json.string(to_id)),
                  #("subscribers_reached", json.int(delivered)),
                ])
                |> json.to_string
              json_resp(200, resp)
            }
          }
        }
      }
    }
  }
}

fn handle_mcp(req: Request(Connection), rules: List(CompiledPiiRule), policy: VersionedConstraint) -> Response(ResponseData) {
  let agent_id = header_or(req, "x-agent-id", "agent-default")
  let role = header_or(req, "x-agent-role", "finance")
  let wf_id = header_or(req, "x-workflow-id", "wf-prod-101")
  let _ = ledger.remaining_budget(wf_id) |> result.lazy_unwrap(fn() {
    ledger.init_workflow_budget(wf_id, 50_000)
    50_000
  })

  case mist.read_body(req, 1_048_576) {
    Error(_) -> json_resp(413, "{\"error\":\"too_large\"}")
    Ok(b) -> {
      let raw = bit_array.to_string(b.body) |> result.unwrap("{}")
      case pii_hardened.scrub(raw, "CANARY_" <> wf_id, rules) {
        pii_hardened.BlockedByPii(reason) ->
          json_resp(200, mcp_err("1", "SECURITY BLOCK: " <> reason))
        pii_hardened.CleanOrMasked(clean) -> {
          let scalar = decode.one_of(decode.string, [
            decode.int |> decode.map(int.to_string),
            decode.float |> decode.map(float.to_string),
          ])
          let rpc_dec = {
            use id <- decode.optional_field("id", "1", decode.string)
            use params <- decode.field("params", {
              use name <- decode.field("name", decode.string)
              use args <- decode.optional_field("arguments", dict.new(), decode.dict(decode.string, scalar))
              decode.success(#(name, args))
            })
            decode.success(#(id, params.0, params.1))
          }
          case json.parse(clean, rpc_dec) {
            Error(_) -> json_resp(400, "{\"error\":\"invalid_mcp_json\"}")
            Ok(#(id, tool, args)) -> {
              let idem_key = wf_id <> ":" <> agent_id <> ":" <> id
              case ledger.check_idempotency(idem_key) {
                ledger.AlreadyCompleted(cached) -> json_resp(200, cached)
                ledger.InProgress -> json_resp(409, "{\"error\":\"duplicate_in_flight\"}")
                ledger.NewExecution -> {
                  let actor_subj = agent_actor.get_or_spawn(agent_id, role, wf_id, policy)
                  case agent_actor.evaluate(actor_subj, InvokeTool(tool, idem_key, args), 250) {
                    Halted(r) -> json_resp(200, mcp_err(id, "AGENT HALTED: " <> r))
                    Blocked(_, fb) -> json_resp(200, mcp_err(id, fb))
                    RequiresApproval(aid, _) ->
                      json_resp(200, mcp_err(id, "ACTION PAUSED FOR HUMAN APPROVAL (approval_id=" <> aid <> ")"))
                    Allowed(_) -> {
                      let ok_body =
                        "{\"jsonrpc\":\"2.0\",\"id\":\"" <> id <> "\",\"result\":{\"status\":\"executed\",\"tool\":\"" <> tool <> "\"}}"
                      ledger.mark_idempotency_done(idem_key, ok_body)
                      json_resp(200, ok_body)
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}

fn header_or(req: Request(Connection), key: String, default: String) -> String {
  list.find(req.headers, fn(h) { h.0 == key })
  |> result.map(fn(h) { h.1 })
  |> result.unwrap(default)
}

fn mcp_err(id: String, msg: String) -> String {
  json.object([
    #("jsonrpc", json.string("2.0")),
    #("id", json.string(id)),
    #("result", json.object([
      #("isError", json.bool(True)),
      #("content", json.array([json.object([#("type", json.string("text")), #("text", json.string(msg))])], fn(x) { x })),
    ])),
  ]) |> json.to_string
}

fn json_resp(status: Int, body: String) -> Response(ResponseData) {
  response.new(status)
  |> response.set_header("content-type", "application/json")
  |> proxy_plumbing.attach_headers("req-1")
  |> response.set_body(mist.Bytes(bytes_tree.from_string(body)))
}
