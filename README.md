# 🛡️ AgentMesh

**Sub-millisecond runtime guardrails, atomic token budgets, PII scrubbing, and live kill-switches for MCP & LLM agents—zero code rewrites required.**

Built in **Gleam on the Erlang/OTP (BEAM) VM**, AgentMesh sits transparently in front of your LLM APIs (/v1/chat/completions) and MCP tool servers (/mcp), turning prompt-level safety wishes into deterministic runtime guarantees.

## ⚡ 10-Second Quickstart (DEV_MODE)

```Bash
docker run -p 8080:8080 -e DEV_MODE=true ghcr.io/your-org/agentmesh:latest
export OPENAI_BASE_URL="http://localhost:8080/v1"
export MCP_GATEWAY_URL="http://localhost:8080/mcp"
```

## ✨ Core Capabilities
- **Sub-Millisecond Live Kill-Switch (:pg + process.kill):** Broadcasts EmergencyHalt across clustered BEAM nodes in <1ms, severing active SSE streams mid-sentence.
- **Lock-Free Atomic Token & Spend Ledgers (ETS CAS):** 2-phase reserve/commit accounting + Diameter 500-token SSE quota slices with [DONE] auto-refunds.
- **Zero-Trust Security & Anti-SSRF:** RS256 JWT verification (\baud + 30s clock-skew leeway), canonical sorted-key JSON, Confused Deputy permission intersection, MCP schema pinning, and anti-SSRF pooled HTTP proxy (follow_redirect: false).
- **2-Tier PII & Canary Protection:** Luhn credit-card & Verhoeff Aadhaar checksum scrubbing *before* logging, Canary prompt-exfiltration traps, and reversible [[PII:TYPE:N]] pseudonymization.
- **Day-2 Ready:** 60s ETS TTL sweeper (JanitorActor), graceful SIGTERM pod draining, ShadowAudit mode, Prometheus /metrics, and tamper-evident HMAC-SHA256 audit logs.

## 📄 License
Licensed under the **Apache License 2.0** (LICENSE).
