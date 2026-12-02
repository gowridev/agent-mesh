import gleam/int
import gleam/list
import gleam/regexp.{type Regexp}
import gleam/result
import gleam/string

pub type CompiledPiiRule {
  CompiledPiiRule(name: String, pattern: Regexp, tag: String, check: fn(String) -> Bool)
}

pub type ScrubOutcome {
  CleanOrMasked(text: String)
  BlockedByPii(reason: String)
}

fn always_ok(_s: String) -> Bool { True }

pub fn verify_luhn(raw: String) -> Bool {
  let digits = raw |> string.replace(" ", "") |> string.replace("-", "") |> string.to_graphemes |> list.filter_map(int.parse)
  case list.length(digits) >= 13 && list.length(digits) <= 16 {
    False -> False
    True -> {
      let sum = digits |> list.reverse |> list.index_fold(0, fn(acc, d, idx) {
        case idx % 2 == 1 {
          False -> acc + d
          True -> { let x = d * 2 case x > 9 { True -> acc + x - 9 False -> acc + x } }
        }
      })
      sum % 10 == 0
    }
  }
}

pub fn verify_verhoeff(raw: String) -> Bool {
  let digits = raw |> string.replace(" ", "") |> string.to_graphemes |> list.filter_map(int.parse)
  case list.length(digits) == 12 {
    False -> False
    True -> {
      let d_flat = [0,1,2,3,4,5,6,7,8,9, 1,2,3,4,0,6,7,8,9,5, 2,3,4,0,1,7,8,9,5,6, 3,4,0,1,2,8,9,5,6,7, 4,0,1,2,3,9,5,6,7,8, 5,9,8,7,6,0,4,3,2,1, 6,5,9,8,7,1,0,4,3,2, 7,6,5,9,8,2,1,0,4,3, 8,7,6,5,9,3,2,1,0,4, 9,8,7,6,5,4,3,2,1,0]
      let p_flat = [0,1,2,3,4,5,6,7,8,9, 1,5,7,6,2,8,3,0,9,4, 5,8,0,3,7,9,6,1,4,2, 8,9,1,6,0,4,3,5,2,7, 9,4,5,3,1,2,6,8,7,0, 4,2,8,6,5,7,3,9,0,1, 2,7,9,3,8,0,6,4,1,5, 7,0,4,6,9,1,3,2,5,8]
      let cs = digits |> list.reverse |> list.index_fold(0, fn(c, dig, idx) {
        let pv = list_at(p_flat, { idx % 8 } * 10 + dig, 0)
        list_at(d_flat, c * 10 + pv, 0)
      })
      cs == 0
    }
  }
}

fn list_at(xs: List(a), i: Int, def: a) -> a { xs |> list.drop(i) |> list.first |> result.unwrap(def) }

pub fn compile_static_rules() -> List(CompiledPiiRule) {
  let specs = [
    #("secret", "(sk-[a-zA-Z0-9]{20,64}|AKIA[0-9A-Z]{16})", "[REDACTED_SECRET]", always_ok),
    #("card", "\\b\\d{4}[ -]?\\d{4}[ -]?\\d{4}[ -]?\\d{1,4}\\b", "[REDACTED_CARD]", verify_luhn),
    #("ssn", "\\b\\d{3}-\\d{2}-\\d{4}\\b", "[REDACTED_SSN]", always_ok),
    #("pan", "\\b[A-Z]{5}[0-9]{4}[A-Z]{1}\\b", "[REDACTED_PAN]", always_ok),
    #("aadhaar", "\\b[2-9][0-9]{3}\\s?[0-9]{4}\\s?[0-9]{4}\\b", "[REDACTED_AADHAAR]", verify_verhoeff),
  ]
  list.filter_map(specs, fn(s) {
    case regexp.from_string(s.1) { Ok(re) -> Ok(CompiledPiiRule(s.0, re, s.2, s.3)) Error(_) -> Error(Nil) }
  })
}

pub fn scrub(text: String, canary: String, rules: List(CompiledPiiRule)) -> ScrubOutcome {
  case canary != "" && string.contains(text, canary) {
    True -> BlockedByPii("Canary token exfiltration detected")
    False ->
      CleanOrMasked(list.fold(rules, text, fn(curr, r) {
        let verified = regexp.scan(r.pattern, curr) |> list.filter(fn(m) { r.check(m.content) })
        list.fold(verified, curr, fn(t, m) { string.replace(t, m.content, r.tag) })
      }))
  }
}
