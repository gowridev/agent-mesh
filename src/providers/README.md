# AgentFuse v0.3.0 — Full BEAM Agent Mesh & MCP Guardrail Proxy

Sub-millisecond runtime guardrails, live OTP Agent Mesh actors, cluster-wide `:pg` constraint propagation, atomic ETS token budgets, 3-strike circuit breakers, PII/Canary scrubbing, and emergency kill-switches for MCP and LLM agents.

## Quickstart (Windows PowerShell)
```powershell
cd agentfuse
gleam deps download
gleam test
$env:DEV_MODE="true"; gleam run
```

## Endpoints
- `POST /mcp` — Stateful guarded MCP JSON-RPC tool proxy (with idempotency, 3-strike auto-halt & budget reservation)
- `POST /mesh/handoff` — Governed Agent-to-Agent (A2A) task delegation across BEAM actors
- `POST /admin/policies/halt` — Live cluster-wide emergency kill-switch over Erlang `:pg`
- `POST /admin/policies/update` — Live monotonic policy revision broadcast (`Global`, `Workflow`, `Role`, or `Agent` scope)
- `GET /healthz` — Node & mesh health check
- `GET /metrics` — Prometheus metrics
