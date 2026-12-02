import gleam/dict.{type Dict}
import mesh/types.{type ToolPredicate, type VersionedConstraint, AllowedTools, VersionedConstraint}

pub fn policy() -> Dict(String, ToolPredicate) { dict.new() }
pub fn allow_tool(r: Dict(String, ToolPredicate), t: String) -> Dict(String, ToolPredicate) { dict.insert(r, t, types.AllowAllArgs) }
pub fn allow_tool_for_domains(r: Dict(String, ToolPredicate), t: String, d: List(String)) -> Dict(String, ToolPredicate) { dict.insert(r, t, types.AllowedDomains(d)) }
pub fn allow_tool_with_hitl_above_cents(r: Dict(String, ToolPredicate), t: String, c: Int) -> Dict(String, ToolPredicate) { dict.insert(r, t, types.RequireHumanApprovalAboveCents(c)) }
pub fn build_tool_policy(r: Dict(String, ToolPredicate), revision: Int) -> VersionedConstraint {
  VersionedConstraint(key: "tools", revision: revision, constraint: AllowedTools(r))
}
