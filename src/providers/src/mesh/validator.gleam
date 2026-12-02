import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/result
import gleam/string
import mesh/types.{
  type AgentState, type ProposedAction, type ToolPredicate, type ValidationResult,
  AllowAllArgs, Allowed, AllowedDomains, AllowedTools, Blocked, EmergencyHalt,
  Halted, HaltedStatus, InvokeTool, MaxAmountCents,
  RequireHumanApprovalAboveCents, RequiresApproval,
}

pub fn validate_action(state: AgentState, action: ProposedAction) -> ValidationResult {
  case state.status {
    HaltedStatus(reason) -> Halted(reason)
    _ ->
      case dict.is_empty(state.constraints) {
        True -> Blocked("No active policy loaded", "SYSTEM POLICY: No active policy loaded.")
        False ->
          case dict.get(state.constraints, "emergency_halt") {
            Ok(vc) ->
              case vc.constraint {
                EmergencyHalt(r) -> Halted(r)
                _ -> check_tools(state, action)
              }
            Error(_) -> check_tools(state, action)
          }
      }
  }
}

fn check_tools(state: AgentState, action: ProposedAction) -> ValidationResult {
  let InvokeTool(tool, _idem, args) = action
  case dict.get(state.constraints, "tools") {
    Error(_) -> Blocked("Tool policy missing", "SYSTEM POLICY: Tool policy missing.")
    Ok(vc) ->
      case vc.constraint {
        EmergencyHalt(r) -> Halted(r)
        AllowedTools(rules) ->
          case dict.get(rules, tool) {
            Error(_) -> Blocked("Tool not allowed: " <> tool, "SYSTEM POLICY: Tool '" <> tool <> "' is blocked.")
            Ok(pred) -> check_predicate(tool, pred, args)
          }
      }
  }
}

fn check_predicate(tool: String, pred: ToolPredicate, args: dict.Dict(String, String)) -> ValidationResult {
  case pred {
    AllowAllArgs -> Allowed(None)
    AllowedDomains(domains) -> {
      let to = dict.get(args, "to") |> result.unwrap("")
      case list.any(domains, fn(d) { string.ends_with(to, d) }) {
        True -> Allowed(None)
        False -> Blocked("Unauthorized domain", "SYSTEM POLICY: Recipient domain blocked for " <> tool)
      }
    }
    MaxAmountCents(limit) -> {
      let amt = dict.get(args, "amount_cents") |> result.try(int.parse) |> result.unwrap(0)
      case amt <= limit {
        True -> Allowed(None)
        False -> Blocked("Exceeds max amount", "SYSTEM POLICY: Amount exceeds limit.")
      }
    }
    RequireHumanApprovalAboveCents(thresh) -> {
      let amt = dict.get(args, "amount_cents") |> result.try(int.parse) |> result.unwrap(0)
      case amt > thresh {
        True -> RequiresApproval("apr_" <> tool, "Amount requires manager approval")
        False -> Allowed(None)
      }
    }
  }
}
