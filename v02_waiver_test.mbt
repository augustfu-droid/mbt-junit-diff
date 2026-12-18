///|
test "waiver: glob_match supports stars question marks and exact strings" {
  assert_true(@mbt-junit-diff.glob_match("checkout.*", "checkout.Pay::retry"))
  assert_true(@mbt-junit-diff.glob_match("*::retry", "checkout.Pay::retry"))
  assert_true(@mbt-junit-diff.glob_match("a?c", "abc"))
  assert_false(@mbt-junit-diff.glob_match("a?c", "ac"))
  assert_true(@mbt-junit-diff.glob_match("a**b*c", "a123b456c"))
  assert_false(@mbt-junit-diff.glob_match("auth.*", "checkout.Pay::retry"))
  assert_true(@mbt-junit-diff.glob_match("", ""))
  assert_true(@mbt-junit-diff.glob_match("*", ""))
}

///|
test "waiver: active waiver suppresses blocking new failure and gate passes" {
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "pay",
        classname: "pay.Gw",
        name: "flaky_net",
        time_ms: 10,
        status: Passed,
      },
    ],
  }
  let curr : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "pay",
        classname: "pay.Gw",
        name: "flaky_net",
        time_ms: 12,
        status: Failed("503"),
      },
    ],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let rules : Array[@mbt-junit-diff.WaiverRule] = [
    {
      pattern: "pay.Gw::flaky_*",
      owner: "@qa-team",
      reason: "TRACK-101 upstream sandbox unstable",
      expires_date: "2027-01-15",
    },
  ]
  let waived = @mbt-junit-diff.apply_waivers(diff, rules, "2026-12-18")
  inspect(waived.waived_keys.length(), content="1")
  inspect(waived.expired_rules.length(), content="0")
  inspect(waived.effective_diff.counts.new_failures, content="0")
  inspect(waived.effective_diff.counts.new_skipped, content="1")
  let verdict = @mbt-junit-diff.evaluate_gate_with_waivers(
    waived, curr, policy, true,
  )
  assert_true(verdict.passed)
  inspect(verdict.exit_code, content="0")
}

///|
test "waiver: expired waiver does not suppress failure and triggers expiry violation" {
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "pay",
        classname: "pay.Gw",
        name: "old_bug",
        time_ms: 10,
        status: Passed,
      },
    ],
  }
  let curr : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "pay",
        classname: "pay.Gw",
        name: "old_bug",
        time_ms: 10,
        status: Failed("boom"),
      },
    ],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let rules : Array[@mbt-junit-diff.WaiverRule] = [
    {
      pattern: "pay.Gw::*",
      owner: "@qa-team",
      reason: "old temporary waiver",
      expires_date: "2026-12-01",
    },
  ]
  let waived = @mbt-junit-diff.apply_waivers(diff, rules, "2026-12-18")
  inspect(waived.waived_keys.length(), content="0")
  inspect(waived.expired_rules.length(), content="1")
  inspect(waived.effective_diff.counts.new_failures, content="1")
  let verdict = @mbt-junit-diff.evaluate_gate_with_waivers(
    waived, curr, policy, true,
  )
  assert_false(verdict.passed)
  inspect(verdict.exit_code, content="1")
  assert_true(verdict.reasons.length() >= 2)
}

///|
test "waiver: expired waiver fails gate even when all tests currently pass" {
  let r : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      { suite: "s", classname: "", name: "ok", time_ms: 5, status: Passed, },
    ],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(r, r, policy)
  let rules : Array[@mbt-junit-diff.WaiverRule] = [
    {
      pattern: "*",
      owner: "@eng",
      reason: "stale",
      expires_date: "2026-11-01",
    },
  ]
  let waived = @mbt-junit-diff.apply_waivers(diff, rules, "2026-12-18")
  let verdict = @mbt-junit-diff.evaluate_gate_with_waivers(
    waived, r, policy, true,
  )
  assert_false(verdict.passed)
  assert_true(verdict.reasons[0].contains("expired_waivers=1"))
}

///|
test "waiver: preserves total entry count invariant" {
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      { suite: "s", classname: "", name: "a", time_ms: 10, status: Passed, },
      {
        suite: "s",
        classname: "",
        name: "b",
        time_ms: 10,
        status: Failed("f"),
      },
    ],
  }
  let curr : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "s",
        classname: "",
        name: "a",
        time_ms: 10,
        status: Failed("f2"),
      },
      {
        suite: "s",
        classname: "",
        name: "b",
        time_ms: 10,
        status: Failed("f"),
      },
    ],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let waived = @mbt-junit-diff.apply_waivers(
    diff,
    [
      {
        pattern: "s::a",
        owner: "@qa",
        reason: "r",
        expires_date: "2027-01-01",
      },
    ],
    "2026-12-18",
  )
  let c = waived.effective_diff.counts
  let sum = c.new_failures +
    c.fixed +
    c.existing_failures +
    c.new_skipped +
    c.added_passed +
    c.removed +
    c.slowdowns +
    c.unchanged_passed
  inspect(sum, content="2")
  assert_true(sum == diff.entries.length())
}
