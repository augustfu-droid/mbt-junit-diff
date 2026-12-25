///|
test "two suites swapping one failure must never produce a false pass" {
  let base_xml =
    #|<testsuites>
    #|  <testsuite name="chrome"><testcase classname="Auth" name="login"/></testsuite>
    #|  <testsuite name="firefox"><testcase classname="Auth" name="login"><failure message="known bug"/></testcase></testsuite>
    #|</testsuites>
  let base = @mbt-junit-diff.parse_junit(base_xml).unwrap()
  let curr_xml =
    #|<testsuites>
    #|  <testsuite name="chrome"><testcase classname="Auth" name="login"><failure message="new bug"/></testcase></testsuite>
    #|  <testsuite name="firefox"><testcase classname="Auth" name="login"/></testsuite>
    #|</testsuites>
  let curr = @mbt-junit-diff.parse_junit(curr_xml).unwrap()
  let policy : @mbt-junit-diff.GatePolicy = {
    ..@mbt-junit-diff.GatePolicy::default(),
    max_total_failures: 1,
  }
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let gate = @mbt-junit-diff.evaluate_gate(diff, curr, policy)
  inspect(diff.entries.length(), content="2")
  inspect(diff.counts.new_failures, content="1")
  inspect(diff.counts.fixed, content="1")
  assert_false(gate.passed)
  inspect(gate.exit_code, content="1")
}

///|
fn suite_case(
  suite : String,
  status : @mbt-junit-diff.CaseStatus,
) -> @mbt-junit-diff.TestCase {
  { suite, classname: "Auth", name: "login", time_ms: 10, status, }
}

///|
test "suite collisions are independent of input order and handle either side alone" {
  let a = suite_case("chrome", Passed)
  let b = suite_case("firefox", Failed("known"))
  let c = suite_case("chrome", Failed("new"))
  let d = suite_case("firefox", Passed)
  let policy = @mbt-junit-diff.GatePolicy::default()
  let baseline : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [a, b],
  }
  let current : @mbt-junit-diff.TestReport = { format: "junit", cases: [c, d], }
  let diff = @mbt-junit-diff.diff_reports(baseline, current, policy)
  for base_cases in [[a, b], [b, a]] {
    for curr_cases in [[c, d], [d, c]] {
      let reordered = @mbt-junit-diff.diff_reports(
        { ..baseline, cases: base_cases, },
        { ..current, cases: curr_cases, },
        policy,
      )
      assert_true(reordered == diff)
    }
  }
  let only_current = @mbt-junit-diff.diff_reports(
    { ..baseline, cases: [a], },
    current,
    policy,
  )
  inspect(only_current.counts.new_failures, content="1")
  inspect(only_current.counts.added_passed, content="1")
  inspect(only_current.entries.length(), content="2")
  let only_baseline = @mbt-junit-diff.diff_reports(
    baseline,
    { ..current, cases: [c], },
    policy,
  )
  inspect(only_baseline.counts.new_failures, content="1")
  inspect(only_baseline.counts.removed, content="1")
  inspect(only_baseline.entries.length(), content="2")
}

///|
test "suite keys preserve unambiguous waiver semantics without broadening exact waivers" {
  let policy = @mbt-junit-diff.GatePolicy::default()
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [suite_case("old-suite", Passed)],
  }
  let curr : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [suite_case("new-suite", Failed("bug"))],
  }
  let rules : Array[@mbt-junit-diff.WaiverRule] = [
    {
      pattern: "Auth::login",
      owner: "qa",
      reason: "known",
      expires_date: "2027-01-01",
    },
  ]
  let single = @mbt-junit-diff.diff_reports(base, curr, policy)
  inspect(single.entries[0].key, content="Auth::login")
  let waived = @mbt-junit-diff.apply_waivers(single, rules, "2026-12-18")
  assert_true(
    @mbt-junit-diff.evaluate_gate_with_waivers(waived, curr, policy, true).passed,
  )
  let ambiguous : @mbt-junit-diff.TestReport = {
    ..curr,
    cases: [suite_case("a", Failed("one")), suite_case("b", Failed("two"))],
  }
  let diff = @mbt-junit-diff.diff_reports(base, ambiguous, policy)
  let unwaived = @mbt-junit-diff.apply_waivers(diff, rules, "2026-12-18")
  inspect(unwaived.waived_keys.length(), content="0")
  inspect(unwaived.effective_diff.counts.new_failures, content="2")
  assert_false(
    @mbt-junit-diff.evaluate_gate_with_waivers(
      unwaived, ambiguous, policy, true,
    ).passed,
  )
}

///|
test "suite keys avoid delimiter and existing legacy key collisions" {
  let policy = @mbt-junit-diff.GatePolicy::default()
  let a = suite_case("a", Passed)
  let b = suite_case("a:11:Auth::login", Passed)
  // This natural name exactly equals the initial qualified key for suite a.
  let natural : @mbt-junit-diff.TestCase = {
    suite: "",
    classname: "",
    name: "@suite:1:a:11:Auth::login",
    time_ms: 10,
    status: Passed,
  }
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [a, b, natural],
  }
  let curr : @mbt-junit-diff.TestReport = {
    ..base,
    cases: [{ ..a, status: Failed("new"), }, b, natural],
  }
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  inspect(diff.entries.length(), content="3")
  inspect(diff.counts.new_failures, content="1")
  inspect(diff.counts.unchanged_passed, content="2")
  assert_true(diff.entries[0].key != diff.entries[1].key)
  assert_true(diff.entries[1].key != diff.entries[2].key)
  let rules : Array[@mbt-junit-diff.WaiverRule] = [
    {
      pattern: natural.name,
      owner: "qa",
      reason: "natural only",
      expires_date: "2027-01-01",
    },
  ]
  let waived = @mbt-junit-diff.apply_waivers(diff, rules, "2026-12-18")
  inspect(waived.waived_keys.length(), content="0")
  assert_false(
    @mbt-junit-diff.evaluate_gate_with_waivers(waived, curr, policy, true).passed,
  )
}
