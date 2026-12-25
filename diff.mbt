///|
/// Regression diff engine and multi-run flaky test detector.
fn lexical_compare(a : String, b : String) -> Int32 {
  let ac = string_to_chars(a)
  let bc = string_to_chars(b)
  let min_len = if ac.length() < bc.length() {
    ac.length()
  } else {
    bc.length()
  }
  let mut i = 0
  while i < min_len {
    let diff = ac[i].to_int() - bc[i].to_int()
    if diff != 0 {
      return diff
    }
    i += 1
  }
  ac.length() - bc.length()
}

///|
fn is_slowdown(
  baseline_ms : Int32,
  current_ms : Int32,
  policy : GatePolicy,
) -> Bool {
  let delta = current_ms - baseline_ms
  if delta < policy.min_slowdown_ms {
    return false
  }
  if baseline_ms <= 0 {
    return delta >= policy.min_slowdown_ms
  }
  delta * 100 >= baseline_ms * policy.max_slowdown_pct
}

///|
// Detect ambiguity within each run, so a suite rename alone retains the legacy key.
fn collect_diff_suite_collisions(
  cases : Array[TestCase],
  ambiguous : Map[String, Bool],
  reserved : Map[String, Bool],
) -> Unit {
  let first_suite : Map[String, String] = Map([])
  for c in cases {
    let k = c.key()
    reserved[k] = true
    match first_suite.get(k) {
      Some(suite) => if suite != c.suite { ambiguous[k] = true }
      None => first_suite[k] = c.suite
    }
  }
}

///|
// Length-prefix both components, then avoid every legacy key in either run.
// Extra leading '@' characters cannot collide with another encoded pair.
fn diff_suite_key(
  c : TestCase,
  ambiguous : Map[String, Bool],
  reserved : Map[String, Bool],
) -> String {
  let k = c.key()
  if !ambiguous.contains(k) {
    return k
  }
  let mut qualified = "@suite:\{c.suite.length()}:\{c.suite}:\{k.length()}:\{k}"
  while reserved.contains(qualified) {
    qualified = "@" + qualified
  }
  qualified
}

///|
/// Compute a deterministic regression diff between `baseline` and `current` test reports.
pub fn diff_reports(
  baseline : TestReport,
  current : TestReport,
  policy : GatePolicy,
) -> DiffReport {
  let base_map : Map[String, TestCase] = Map([])
  let cur_map : Map[String, TestCase] = Map([])
  let all_keys_set : Map[String, Bool] = Map([])
  let all_keys : Array[String] = []
  let ambiguous : Map[String, Bool] = Map([])
  let reserved : Map[String, Bool] = Map([])
  collect_diff_suite_collisions(baseline.cases, ambiguous, reserved)
  collect_diff_suite_collisions(current.cases, ambiguous, reserved)

  for c in baseline.cases {
    let k = diff_suite_key(c, ambiguous, reserved)
    base_map[k] = c
    if !all_keys_set.contains(k) {
      all_keys_set[k] = true
      all_keys.push(k)
    }
  }
  for c in current.cases {
    let k = diff_suite_key(c, ambiguous, reserved)
    cur_map[k] = c
    if !all_keys_set.contains(k) {
      all_keys_set[k] = true
      all_keys.push(k)
    }
  }
  all_keys.sort_by(fn(a, b) { lexical_compare(a, b) })

  let entries : Array[DiffEntry] = []
  let mut new_failures = 0
  let mut fixed = 0
  let mut existing_failures = 0
  let mut new_skipped = 0
  let mut added_passed = 0
  let mut removed = 0
  let mut slowdowns = 0
  let mut unchanged_passed = 0

  for k in all_keys {
    match (base_map.get(k), cur_map.get(k)) {
      (Some(b), Some(c)) =>
        if c.is_failure() {
          if b.is_failure() {
            existing_failures += 1
            entries.push({
              key: k,
              kind: ExistingFailure,
              baseline_ms: b.time_ms,
              current_ms: c.time_ms,
              detail: c.status.detail(),
            })
          } else {
            new_failures += 1
            entries.push({
              key: k,
              kind: NewFailure,
              baseline_ms: b.time_ms,
              current_ms: c.time_ms,
              detail: c.status.detail(),
            })
          }
        } else if c.is_skipped() {
          if b.is_skipped() {
            unchanged_passed += 1
            entries.push({
              key: k,
              kind: UnchangedPassed,
              baseline_ms: b.time_ms,
              current_ms: c.time_ms,
              detail: c.status.detail(),
            })
          } else {
            new_skipped += 1
            entries.push({
              key: k,
              kind: NewSkipped,
              baseline_ms: b.time_ms,
              current_ms: c.time_ms,
              detail: c.status.detail(),
            })
          }
        } else if b.is_failure() {
          fixed += 1
          entries.push({
            key: k,
            kind: Fixed,
            baseline_ms: b.time_ms,
            current_ms: c.time_ms,
            detail: "",
          })
        } else if is_slowdown(b.time_ms, c.time_ms, policy) {
          slowdowns += 1
          let delta = c.time_ms - b.time_ms
          entries.push({
            key: k,
            kind: Slowdown,
            baseline_ms: b.time_ms,
            current_ms: c.time_ms,
            detail: "+\{delta}ms (\{b.time_ms}ms -> \{c.time_ms}ms)",
          })
        } else {
          unchanged_passed += 1
          entries.push({
            key: k,
            kind: UnchangedPassed,
            baseline_ms: b.time_ms,
            current_ms: c.time_ms,
            detail: "",
          })
        }
      (None, Some(c)) =>
        if c.is_failure() {
          new_failures += 1
          entries.push({
            key: k,
            kind: NewFailure,
            baseline_ms: 0,
            current_ms: c.time_ms,
            detail: c.status.detail(),
          })
        } else if c.is_skipped() {
          new_skipped += 1
          entries.push({
            key: k,
            kind: NewSkipped,
            baseline_ms: 0,
            current_ms: c.time_ms,
            detail: c.status.detail(),
          })
        } else {
          added_passed += 1
          entries.push({
            key: k,
            kind: AddedPassed,
            baseline_ms: 0,
            current_ms: c.time_ms,
            detail: "",
          })
        }
      (Some(b), None) => {
        removed += 1
        entries.push({
          key: k,
          kind: Removed,
          baseline_ms: b.time_ms,
          current_ms: 0,
          detail: "removed from current run",
        })
      }
      (None, None) => ()
    }
  }

  {
    baseline_total: baseline.cases.length(),
    current_total: current.cases.length(),
    entries,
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
  }
}

///|
priv struct FlakyAcc {
  mut runs : Int32
  mut passes : Int32
  mut failures : Int32
  mut skipped : Int32
}

///|
/// Identify flaky tests (both passed and failed across multiple runs),
/// sorted by `flake_rate_pct` descending then `key` ascending.
pub fn flaky_summary(runs : Array[TestReport]) -> Array[FlakyEntry] {
  let stats : Map[String, FlakyAcc] = Map([])
  let keys : Array[String] = []
  for report in runs {
    for c in report.cases {
      let k = c.key()
      let acc = match stats.get(k) {
        Some(existing) => existing
        None => {
          let fresh : FlakyAcc = {
            runs: 0,
            passes: 0,
            failures: 0,
            skipped: 0,
          }
          stats[k] = fresh
          keys.push(k)
          fresh
        }
      }
      acc.runs += 1
      match c.status {
        Passed => acc.passes += 1
        Failed(_) | Errored(_) => acc.failures += 1
        Skipped(_) => acc.skipped += 1
      }
    }
  }

  let flaky : Array[FlakyEntry] = []
  for k in keys {
    match stats.get(k) {
      Some(acc) =>
        if acc.passes > 0 && acc.failures > 0 {
          let active = acc.passes + acc.failures
          let minor = if acc.passes < acc.failures {
            acc.passes
          } else {
            acc.failures
          }
          // Flake rate = percentage of failure runs over executed (non-skipped) runs
          let rate = if active > 0 { acc.failures * 100 / active } else { 0 }
          let _ = minor
          flaky.push({
            key: k,
            runs: acc.runs,
            passes: acc.passes,
            failures: acc.failures,
            skipped: acc.skipped,
            flake_rate_pct: rate,
          })
        }
      None => ()
    }
  }

  flaky.sort_by(fn(a, b) {
    if a.flake_rate_pct != b.flake_rate_pct {
      b.flake_rate_pct - a.flake_rate_pct
    } else {
      lexical_compare(a.key, b.key)
    }
  })
  flaky
}
