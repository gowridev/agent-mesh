# Multi-Node Clustering & Agent-to-Agent Handoff

## Connecting Multiple AgentFuse Nodes
Set `PEER_NODES` as a comma-separated list of Erlang node names sharing the same `ERLANG_COOKIE`:
```bash
ERLANG_COOKIE=prod_mesh_cookie PEER_NODES=agentfuse@10.0.1.12,agentfuse@10.0.1.13 gleam run
```
Once connected via `net_kernel:connect_node/1`, Erlang `:pg` automatically synchronizes all scope memberships and broadcasts across every node in the cluster.

## Governed Agent Handoff (`POST /mesh/handoff`)
```bash
curl -X POST http://localhost:8080/mesh/handoff \
  -H "Content-Type: application/json" \
  -d '{"from_agent":"planner-1","to_agent":"executor-1","task_id":"t-42","payload":"Summarize Q4 invoice"}'
```
