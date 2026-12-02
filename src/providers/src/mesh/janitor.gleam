import gleam/erlang/process.{type Subject}
import gleam/otp/actor

@external(erlang, "ledger_ffi", "sweep_expired")
fn ffi_sweep_expired() -> Int

pub type JanitorMsg {
  SweepTick
}

pub fn start(interval_ms: Int) -> Result(Subject(JanitorMsg), actor.StartError) {
  actor.start_spec(actor.Spec(
    init: fn() {
      let self = process.new_subject()
      process.send_after(self, interval_ms, SweepTick)
      actor.Ready(interval_ms, process.new_selector() |> process.selecting(self, fn(m) { m }))
    },
    init_timeout: 1000,
    loop: fn(msg, interval) {
      case msg {
        SweepTick -> {
          let _ = ffi_sweep_expired()
          let self = process.new_subject()
          process.send_after(self, interval, SweepTick)
          actor.continue(interval)
        }
      }
    },
  ))
}
