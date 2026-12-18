///|
fn mk_case(
  name : String,
  time_ms : Int32,
  status : @mbt-junit-diff.CaseStatus,
) -> @mbt-junit-diff.TestCase {
  { suite: "core", classname: "core.Suite", name, time_ms, status, }
}

///|
test "diff: classifies all 8 DiffKind categories deterministically" {
  let baseline : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      mk_case("a_unchanged", 10, Passed),
      mk_case("b_new_fail", 15, Passed),
      mk_case("c_fixed", 20, Failed("old bug")),
      mk_case("d_existing_fail", 20, Failed("still broken")),
      mk_case("e_new_skip", 10, Passed),
      mk_case("f_removed", 12, Passed),
      mk_case("g_slowdown", 30, Passed),
    ],
  }
  let current : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      mk_case("a_unchanged", 12, Passed),
      mk_case("b_new_fail", 18, Failed("regression")),
      mk_case("c_fixed", 19, Passed),
      mk_case("d_existing_fail", 21, Failed("still broken")),
      mk_case("e_new_skip", 0, Skipped("disabled")),
      mk_case("g_slowdown", 95, Passed),
      mk_case("h_added", 8, Passed),
    ],
  }
  let diff = @mbt-junit-diff.diff_reports(
    baseline,
    current,
    @mbt-junit-diff.GatePolicy::default(),
  )
  inspect(diff.counts.new_failures, content="1")
  inspect(diff.counts.fixed, content="1")
  inspect(diff.counts.existing_failures, content="1")
  inspect(diff.counts.new_skipped, content="1")
  inspect(diff.counts.added_passed, content="1")
  inspect(diff.counts.removed, content="1")
  inspect(diff.counts.slowdowns, content="1")
  inspect(diff.counts.unchanged_passed, content="1")
  inspect(diff.entries.length(), content="8")
  // Deterministic lexicographic ordering by key
  inspect(diff.entries[0].key, content="core.Suite::a_unchanged")
  inspect(diff.entries[7].key, content="core.Suite::h_added")
}

///|
test "diff: slowdown respects min_slowdown_ms threshold" {
  let baseline : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("fast", 5, Passed)],
  }
  // +10ms is +200%, but below default min_slowdown_ms=20
  let current : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("fast", 15, Passed)],
  }
  let diff = @mbt-junit-diff.diff_reports(
    baseline,
    current,
    @mbt-junit-diff.GatePolicy::default(),
  )
  inspect(diff.counts.slowdowns, content="0")
  inspect(diff.counts.unchanged_passed, content="1")
}

///|
test "diff: newly added failing test counts as NewFailure" {
  let baseline : @mbt-junit-diff.TestReport = { format: "junit", cases: [], }
  let current : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("brand_new_fail", 10, Failed("broken on arrival"))],
  }
  let diff = @mbt-junit-diff.diff_reports(
    baseline,
    current,
    @mbt-junit-diff.GatePolicy::default(),
  )
  inspect(diff.counts.new_failures, content="1")
  assert_true(diff.entries[0].kind == NewFailure)
}

///|
test "diff: both skipped stays UnchangedPassed" {
  let baseline : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("s", 0, Skipped("skip1"))],
  }
  let current : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("s", 0, Skipped("skip1"))],
  }
  let diff = @mbt-junit-diff.diff_reports(
    baseline,
    current,
    @mbt-junit-diff.GatePolicy::default(),
  )
  inspect(diff.counts.new_skipped, content="0")
  inspect(diff.counts.unchanged_passed, content="1")
}

///|
test "flaky: detects intermittent tests and sorts by rate desc then key asc" {
  let r1 : @mbt-junit-diff.TestReport = {
    format: "tap",
    cases: [
      mk_case("stable_pass", 10, Passed),
      mk_case("stable_fail", 10, Failed("always")),
      mk_case("flaky_low", 10, Passed),
      mk_case("flaky_high", 10, Failed("f1")),
    ],
  }
  let r2 : @mbt-junit-diff.TestReport = {
    format: "tap",
    cases: [
      mk_case("stable_pass", 10, Passed),
      mk_case("stable_fail", 10, Failed("always")),
      mk_case("flaky_low", 10, Passed),
      mk_case("flaky_high", 10, Failed("f2")),
    ],
  }
  let r3 : @mbt-junit-diff.TestReport = {
    format: "tap",
    cases: [
      mk_case("stable_pass", 10, Passed),
      mk_case("stable_fail", 10, Failed("always")),
      mk_case("flaky_low", 10, Failed("f1")),
      mk_case("flaky_high", 10, Passed),
    ],
  }
  let flaky = @mbt-junit-diff.flaky_summary([r1, r2, r3])
  inspect(flaky.length(), content="2")
  inspect(flaky[0].key, content="core.Suite::flaky_high")
  inspect(flaky[0].flake_rate_pct, content="66")
  inspect(flaky[1].key, content="core.Suite::flaky_low")
  inspect(flaky[1].flake_rate_pct, content="33")
}

///|
test "flaky: ignores skipped runs in flake rate denominator" {
  let r1 : @mbt-junit-diff.TestReport = {
    format: "tap",
    cases: [mk_case("t", 1, Passed)],
  }
  let r2 : @mbt-junit-diff.TestReport = {
    format: "tap",
    cases: [mk_case("t", 1, Failed("err"))],
  }
  let r3 : @mbt-junit-diff.TestReport = {
    format: "tap",
    cases: [mk_case("t", 0, Skipped("skip"))],
  }
  let flaky = @mbt-junit-diff.flaky_summary([r1, r2, r3])
  inspect(flaky.length(), content="1")
  inspect(flaky[0].runs, content="3")
  inspect(flaky[0].skipped, content="1")
  inspect(flaky[0].flake_rate_pct, content="50")
}

///|
test "gate: passes when no regressions and within policy" {
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("a", 10, Passed)],
  }
  let curr : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("a", 12, Passed), mk_case("b", 5, Passed)],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, curr, policy)
  assert_true(verdict.passed)
  inspect(verdict.exit_code, content="0")
  inspect(verdict.reasons.length(), content="0")
}

///|
test "gate: fails on new failure with exit code 1" {
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("a", 10, Passed)],
  }
  let curr : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("a", 10, Failed("boom"))],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, curr, policy)
  assert_false(verdict.passed)
  inspect(verdict.exit_code, content="1")
  assert_true(verdict.reasons.length() >= 1)
}

///|
test "gate: enforces fail_on_removed when enabled" {
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("gone", 10, Passed)],
  }
  let curr : @mbt-junit-diff.TestReport = { format: "junit", cases: [], }
  let policy : @mbt-junit-diff.GatePolicy = {
    ..@mbt-junit-diff.GatePolicy::default(),
    fail_on_removed: true,
  }
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, curr, policy)
  assert_false(verdict.passed)
  inspect(verdict.exit_code, content="1")
  assert_true(verdict.reasons[0].contains("removed_tests=1"))
}

///|
test "gate: allows existing failures when max_total_failures permits" {
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("known", 10, Failed("known issue"))],
  }
  let curr : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("known", 10, Failed("known issue"))],
  }
  let policy : @mbt-junit-diff.GatePolicy = {
    ..@mbt-junit-diff.GatePolicy::default(),
    max_total_failures: 1,
  }
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, curr, policy)
  assert_true(verdict.passed)
  inspect(verdict.exit_code, content="0")
}

///|
test "report: render_markdown includes status badge tables and escapes pipes" {
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("p", 10, Passed)],
  }
  let curr : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("p", 10, Failed("a | b\nline2"))],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, curr, policy)
  let md = @mbt-junit-diff.render_markdown(diff, verdict, [])
  assert_true(md.contains("## mbt-junit-diff CI Gate: FAIL"))
  assert_true(md.contains("| New Failures | 1 |"))
  assert_true(md.contains("a \\| b line2"))
}

///|
test "report: render_json escapes quotes backslashes and newlines" {
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("j", 10, Passed)],
  }
  let curr : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [mk_case("j", 10, Failed("say \"hi\"\\ok\nend"))],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, curr, policy)
  let json = @mbt-junit-diff.render_json(diff, verdict, [])
  assert_true(json.contains("\"passed\":false"))
  assert_true(json.contains("\"exit_code\":1"))
  assert_true(json.contains("say \\\"hi\\\"\\\\ok\\nend"))
}

///|
test "report: render_markdown and render_json include flaky section" {
  let r1 : @mbt-junit-diff.TestReport = {
    format: "tap",
    cases: [mk_case("flk", 10, Passed)],
  }
  let r2 : @mbt-junit-diff.TestReport = {
    format: "tap",
    cases: [mk_case("flk", 10, Failed("blip"))],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(r1, r1, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, r1, policy)
  let flaky = @mbt-junit-diff.flaky_summary([r1, r2])
  let md = @mbt-junit-diff.render_markdown(diff, verdict, flaky)
  let json = @mbt-junit-diff.render_json(diff, verdict, flaky)
  assert_true(md.contains("### Flaky Tests"))
  assert_true(md.contains("50%"))
  assert_true(json.contains("\"flake_rate_pct\":50"))
}

///|
test "e2e: junit baseline vs current plus tap flaky pipeline" {
  let b = @mbt-junit-diff.parse_junit(
    "<testsuite name=\"api\"><testcase classname=\"api.Auth\" name=\"login\" time=\"0.020\"/></testsuite>",
  ).unwrap()
  let c = @mbt-junit-diff.parse_junit(
    "<testsuite name=\"api\"><testcase classname=\"api.Auth\" name=\"login\" time=\"0.080\"/></testsuite>",
  ).unwrap()
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(b, c, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, c, policy)
  inspect(diff.counts.slowdowns, content="1")
  assert_true(verdict.passed)
  inspect(verdict.exit_code, content="0")
}
