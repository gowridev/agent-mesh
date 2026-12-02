# AgentFuse Mesh Architecture

## 1. Stateful OTP Agent Actors (`src/mesh/agent_actor.gleam`)
Every `agent_id` is backed by a stateful BEAM actor (`gleam/otp/actor`) registered in ETS and subscribed to four hierarchical Erlang `:pg` process groups:
- `scope:global`
- `scope:wf:<workflow_id>`
- `scope:role:<role>`
- `scope:agent:<agent_id>`

## 2. Live Constraint Sync & Kill-Switch (`src/mesh/bus.gleam`)
- **Monotonic Revision Ordering:** Incoming `PolicyBroadcast` messages are only applied when `incoming.revision > current.revision`, preventing stale policies from overwriting newer updates during network partitions.
- **Immediate Worker Preemption:** When `KillSwitchBroadcast` arrives, the actor immediately calls `process.kill(worker_pid)` on its active worker and transitions to `HaltedStatus`.

## 3. Circuit Breaker & Atomic Budget Ledger (`src/mesh/ledger.gleam`)
- **3-Strike Auto-Halt:** Consecutive blocked tool calls increment `consecutive_strikes`; hitting `max_strikes` trips the circuit breaker and halts the agent automatically.
- **Lock-Free ETS CAS:** Token reservations use `ets:select_replace/2` to prevent race conditions across concurrent agents sharing a workflow budget.
