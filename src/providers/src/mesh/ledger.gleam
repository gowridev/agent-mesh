import gleam/int

@external(erlang, "ledger_ffi", "set_budget")
fn ffi_set_budget(wf_id: String, tokens: Int, ttl_sec: Int) -> Nil

@external(erlang, "ledger_ffi", "get_budget")
fn ffi_get_budget(wf_id: String) -> Result(Int, Nil)

@external(erlang, "ledger_ffi", "reserve_tokens")
fn ffi_reserve_tokens(wf_id: String, amount: Int) -> Result(Int, Int)

@external(erlang, "ledger_ffi", "refund_tokens")
fn ffi_refund_tokens(wf_id: String, amount: Int) -> Nil

pub type IdempotencyState {
  NewExecution
  AlreadyCompleted(result_ref: String)
  InProgress
}

@external(erlang, "ledger_ffi", "lock_idempotency")
fn ffi_lock_idempotency(key: String, ttl_sec: Int) -> IdempotencyState

@external(erlang, "ledger_ffi", "complete_idempotency")
fn ffi_complete_idempotency(key: String, ref: String, ttl_sec: Int) -> Nil

pub type ReservationOutcome {
  Reserved(reservation_id: String, tokens: Int)
  InsufficientBudget(remaining: Int)
}

pub fn init_workflow_budget(workflow_id: String, total_tokens: Int) -> Nil {
  ffi_set_budget(workflow_id, total_tokens, 86_400)
}

pub fn remaining_budget(workflow_id: String) -> Result(Int, Nil) {
  ffi_get_budget(workflow_id)
}

pub fn reserve_tokens(workflow_id: String, amount: Int) -> ReservationOutcome {
  case ffi_reserve_tokens(workflow_id, amount) {
    Ok(rem) -> Reserved("res_" <> int.to_string(rem), amount)
    Error(rem) -> InsufficientBudget(rem)
  }
}

pub fn release_reservation(workflow_id: String, unused: Int) -> Nil {
  case unused > 0 {
    True -> ffi_refund_tokens(workflow_id, unused)
    False -> Nil
  }
}

pub fn check_idempotency(key: String) -> IdempotencyState {
  ffi_lock_idempotency(key, 3600)
}

pub fn mark_idempotency_done(key: String, result_json: String) -> Nil {
  ffi_complete_idempotency(key, result_json, 3600)
}
