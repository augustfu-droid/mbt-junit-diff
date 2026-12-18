///|
/// Time-bounded quarantine waiver engine with iterative glob (`*` / `?`) matching
/// and expiry enforcement for CI quality gates.
#derive(Debug, Eq)
pub(all) struct WaiverRule {
  pattern : String
  owner : String
  reason : String
  expires_date : String
}

///|
#derive(Debug, Eq)
pub(all) struct WaiverResult {
  effective_diff : DiffReport
  waived_keys : Array[String]
  expired_rules : Array[WaiverRule]
}

///|
/// Zero-dependency iterative glob matcher supporting `*` (zero or more chars)
/// and `?` (any single char).
pub fn glob_match(pattern : String, text : String) -> Bool {
  let p = string_to_chars(pattern)
  let t = string_to_chars(text)
  let plen = p.length()
  let tlen = t.length()
  let mut pi = 0
  let mut ti = 0
  let mut star_idx = -1
  let mut match_idx = 0

  while ti < tlen {
    if pi < plen && (p[pi] == '?' || p[pi] == t[ti]) {
      pi += 1
      ti += 1
    } else if pi < plen && p[pi] == '*' {
      star_idx = pi
      match_idx = ti
      pi += 1
    } else if star_idx >= 0 {
      pi = star_idx + 1
      match_idx += 1
      ti = match_idx
    } else {
      return false
    }
  }
  while pi < plen && p[pi] == '*' {
    pi += 1
  }
  pi == plen
}

///|
fn is_expired_ymd(expires_date : String, today_ymd : String) -> Bool {
  if expires_date.length() == 0 || today_ymd.length() == 0 {
    return false
  }
  lexical_compare(expires_date, today_ymd) < 0
}

///|
/// Apply active quarantine waivers to a `DiffReport`, downgrading matched
/// `NewFailure` / `ExistingFailure` entries to `NewSkipped` with waiver metadata
/// while flagging any expired rules (`expires_date < today_ymd`).
pub fn apply_waivers(
  diff : DiffReport,
  rules : Array[WaiverRule],
  today_ymd : String,
) -> WaiverResult {
  let active_rules : Array[WaiverRule] = []
  let expired_rules : Array[WaiverRule] = []
  for r in rules {
    if is_expired_ymd(r.expires_date, today_ymd) {
      expired_rules.push(r)
    } else {
      active_rules.push(r)
    }
  }

  let new_entries : Array[DiffEntry] = []
  let waived_keys : Array[String] = []
  let mut new_failures = 0
  let mut fixed = 0
  let mut existing_failures = 0
  let mut new_skipped = 0
  let mut added_passed = 0
  let mut removed = 0
  let mut slowdowns = 0
  let mut unchanged_passed = 0

  for e in diff.entries {
    let mut matched_rule : WaiverRule? = None
    match e.kind {
      NewFailure | ExistingFailure =>
        for r in active_rules {
          if glob_match(r.pattern, e.key) {
            matched_rule = Some(r)
            break
          }
        }
      _ => ()
    }
    match matched_rule {
      Some(r) => {
        waived_keys.push(e.key)
        new_skipped += 1
        new_entries.push({
          ..e,
          kind: NewSkipped,
          detail: "WAIVED by \{r.owner} until \{r.expires_date}: \{r.reason}",
        })
      }
      None => {
        new_entries.push(e)
        match e.kind {
          NewFailure => new_failures += 1
          Fixed => fixed += 1
          ExistingFailure => existing_failures += 1
          NewSkipped => new_skipped += 1
          AddedPassed => added_passed += 1
          Removed => removed += 1
          Slowdown => slowdowns += 1
          UnchangedPassed => unchanged_passed += 1
        }
      }
    }
  }

  {
    effective_diff: {
      baseline_total: diff.baseline_total,
      current_total: diff.current_total,
      entries: new_entries,
      counts: {
        new_failures,
        fixed,
        existing_failures,
        new_skipped,
        added_passed,
        removed,
        slowdowns,
        unchanged_passed,
      },
    },
    waived_keys,
    expired_rules,
  }
}

///|
/// Evaluate a CI quality gate after quarantine waivers have been applied,
/// optionally failing the build if any expired waivers remain in config.
pub fn evaluate_gate_with_waivers(
  waived : WaiverResult,
  current : TestReport,
  policy : GatePolicy,
  fail_on_expired_waiver : Bool,
) -> GateVerdict {
  let reasons : Array[String] = []
  let diff = waived.effective_diff
  let cur_counts = current.counts()
  let raw_failures = cur_counts.failed + cur_counts.errored
  let effective_failures = if raw_failures > waived.waived_keys.length() {
    raw_failures - waived.waived_keys.length()
  } else {
    0
  }

  if diff.counts.new_failures > policy.max_new_failures {
    reasons.push(
      "new_failures=\{diff.counts.new_failures} exceeds max_new_failures=\{policy.max_new_failures}",
    )
  }
  if effective_failures > policy.max_total_failures {
    reasons.push(
      "effective_failures=\{effective_failures} exceeds max_total_failures=\{policy.max_total_failures}",
    )
  }
  if policy.fail_on_removed && diff.counts.removed > 0 {
    reasons.push(
      "removed_tests=\{diff.counts.removed} violates fail_on_removed=true",
    )
  }
  if fail_on_expired_waiver && waived.expired_rules.length() > 0 {
    reasons.push(
      "expired_waivers=\{waived.expired_rules.length()} must be renewed or removed",
    )
  }

  let passed = reasons.length() == 0
  { passed, exit_code: if passed { 0 } else { 1 }, reasons, }
}
