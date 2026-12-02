#!/usr/bin/env bash
set -euo pipefail
URL="${GATEWAY_URL:-http://localhost:8080}"
curl -sf "$URL/healthz" | grep -q '"healthy"'
curl -sf "$URL/metrics" | grep -q 'agent_fuse_up'
curl -sf -X POST "$URL/mcp" -H "Content-Type: application/json" -d '{"id":"1","params":{"name":"send_email","arguments":{"to":"bad@gmail.com"}}}' | grep -q '"isError":true'
curl -sf -X POST "$URL/mcp" -H "Content-Type: application/json" -d '{"id":"2","params":{"name":"issue_refund","arguments":{"amount_cents":75000}}}' | grep -q 'HUMAN APPROVAL'
curl -sf -X POST "$URL/mesh/handoff" -H "Content-Type: application/json" -d '{"from_agent":"p1","to_agent":"agent-default","task_id":"t1","payload":"hello"}' | grep -q 'handoff_dispatched'
echo "ALL E2E SMOKE TESTS PASSED!"
