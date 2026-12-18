///|
test "export: render_sarif outputs valid parseable SARIF 2.1.0 JSON" {
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "api",
        classname: "api.Auth",
        name: "login",
        time_ms: 10,
        status: Passed,
      },
      {
        suite: "api",
        classname: "api.Cart",
        name: "add",
        time_ms: 20,
        status: Passed,
      },
    ],
  }
  let curr : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "api",
        classname: "api.Auth",
        name: "login",
        time_ms: 15,
        status: Failed("401 \"bad\""),
      },
      {
        suite: "api",
        classname: "api.Cart",
        name: "add",
        time_ms: 95,
        status: Passed,
      },
    ],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let clusters = @mbt-junit-diff.cluster_failures(curr)
  let sarif = @mbt-junit-diff.render_sarif(diff, clusters)
  // Round-trip parse SARIF with our own zero-dep JSON parser!
  let parsed = @mbt-junit-diff.parse_json(sarif).unwrap()
  match parsed {
    JObj(m) => assert_true(m.get("version") == Some(JStr("2.1.0")))
    _ => abort("expected JSON object")
  }
  assert_true(sarif.contains("\"ruleId\":\"MJD001\""))
  assert_true(sarif.contains("\"ruleId\":\"MJD003\""))
  assert_true(sarif.contains(clusters[0].fingerprint))
}

///|
test "export: render_github_annotations emits error and warning commands" {
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      { suite: "s", classname: "", name: "t1", time_ms: 10, status: Passed, },
      { suite: "s", classname: "", name: "t2", time_ms: 20, status: Passed, },
    ],
  }
  let curr : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "s",
        classname: "",
        name: "t1",
        time_ms: 10,
        status: Failed("err\nline2"),
      },
    ],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, curr, policy)
  let ann = @mbt-junit-diff.render_github_annotations(diff, verdict)
  assert_true(ann.contains("::error title=New Test Failure::"))
  assert_true(ann.contains("%0Aline2"))
  assert_true(ann.contains("::warning title=Test Removed::"))
  assert_true(ann.contains("::error title=CI Quality Gate Violation::"))
}

///|
test "export: render_html_report escapes XSS payloads and embeds SVG chart" {
  let base : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "sec",
        classname: "sec.Xss",
        name: "t",
        time_ms: 10,
        status: Passed,
      },
    ],
  }
  let curr : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "sec",
        classname: "sec.Xss",
        name: "t",
        time_ms: 15,
        status: Failed("<script>alert(1)</script>"),
      },
    ],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, curr, policy)
  let clusters = @mbt-junit-diff.cluster_failures(curr)
  let stats = @mbt-junit-diff.compute_latency_stats([base, curr])
  let html = @mbt-junit-diff.render_html_report(
    diff,
    verdict,
    [],
    clusters,
    stats,
  )
  assert_true(html.contains("<svg "))
  assert_true(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
  assert_false(html.contains("<script>alert(1)</script>"))
  assert_true(html.contains("Root-Cause Failure Clusters"))
  assert_true(html.contains("Latency Percentiles"))
}

///|
test "property: render_json output always parses back cleanly via parse_json" {
  let base = @mbt-junit-diff.parse_auto(
    "<testsuite name=\"p\"><testcase classname=\"p.A\" name=\"x\" time=\"0.01\"/></testsuite>",
  ).unwrap()
  let curr = @mbt-junit-diff.parse_auto(
    "<testsuite name=\"p\"><testcase classname=\"p.A\" name=\"x\" time=\"0.02\"><failure message=\"quote &quot;a&quot; and \\slash\"/></testcase></testsuite>",
  ).unwrap()
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(base, curr, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, curr, policy)
  let json_str = @mbt-junit-diff.render_json(diff, verdict, [])
  let parsed = @mbt-junit-diff.parse_json(json_str).unwrap()
  match parsed {
    JObj(m) => assert_true(m.get("passed") == Some(JBool(false)))
    _ => abort("expected JSON object")
  }
}

///|
test "property: diff counts sum always equals total diff entries" {
  let b = @mbt-junit-diff.parse_auto(
    "{\"results\":{\"tests\":[{\"name\":\"a\",\"status\":\"passed\",\"duration\":10},{\"name\":\"b\",\"status\":\"failed\",\"duration\":20}]}}",
  ).unwrap()
  let c = @mbt-junit-diff.parse_auto(
    "{\"results\":{\"tests\":[{\"name\":\"a\",\"status\":\"failed\",\"duration\":15},{\"name\":\"c\",\"status\":\"passed\",\"duration\":5}]}}",
  ).unwrap()
  let diff = @mbt-junit-diff.diff_reports(
    b,
    c,
    @mbt-junit-diff.GatePolicy::default(),
  )
  let cnt = diff.counts
  let total = cnt.new_failures +
    cnt.fixed +
    cnt.existing_failures +
    cnt.new_skipped +
    cnt.added_passed +
    cnt.removed +
    cnt.slowdowns +
    cnt.unchanged_passed
  assert_true(total == diff.entries.length())
  inspect(total, content="3")
}

///|
test "e2e: cross-format diff between CTRF baseline and go test -json current" {
  let base_ctrf =
    #|{"results":{"tests":[{"name":"TestAuth","filePath":"pkg/auth","status":"passed","duration":10}]}}
  let curr_go =
    #|{"Action":"run","Package":"pkg/auth","Test":"TestAuth"}
    #|{"Action":"output","Package":"pkg/auth","Test":"TestAuth","Output":"auth_test.go:12: token expired\n"}
    #|{"Action":"fail","Package":"pkg/auth","Test":"TestAuth","Elapsed":0.025}
  let b = @mbt-junit-diff.parse_auto(base_ctrf).unwrap()
  let c = @mbt-junit-diff.parse_auto(curr_go).unwrap()
  let diff = @mbt-junit-diff.diff_reports(
    b,
    c,
    @mbt-junit-diff.GatePolicy::default(),
  )
  inspect(diff.counts.new_failures, content="1")
  inspect(diff.entries[0].key, content="pkg/auth::TestAuth")
}

///|
test "export: clean passing diff produces zero SARIF results and empty annotations" {
  let r : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      { suite: "s", classname: "", name: "ok", time_ms: 5, status: Passed, },
    ],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(r, r, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, r, policy)
  let sarif = @mbt-junit-diff.render_sarif(diff, [])
  assert_true(sarif.contains("\"results\":[]"))
  inspect(@mbt-junit-diff.render_github_annotations(diff, verdict), content="")
}

///|
test "export: HTML report renders PASS badge when gate passes" {
  let r : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      { suite: "s", classname: "", name: "ok", time_ms: 5, status: Passed, },
    ],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(r, r, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, r, policy)
  let html = @mbt-junit-diff.render_html_report(diff, verdict, [], [], [])
  assert_true(html.contains(">PASS</span>"))
}

///|
test "property: fnv1a_hex is insensitive to volatile hex addresses after normalization" {
  let a = @mbt-junit-diff.normalize_trace("segfault at 0x1000abcd in worker 12")
  let b = @mbt-junit-diff.normalize_trace("segfault at 0xdeadbeef in worker 99")
  assert_true(@mbt-junit-diff.fnv1a_hex(a) == @mbt-junit-diff.fnv1a_hex(b))
}

///|
test "property: glob_match star-all matches arbitrary test keys" {
  for k in ["a::b", "pkg/sub::TestMain", "", "checkout.Pay::rejects_card"] {
    assert_true(@mbt-junit-diff.glob_match("*", k))
  }
}

///|
test "export: HTML report includes flaky table when flaky tests exist" {
  let r1 : @mbt-junit-diff.TestReport = {
    format: "tap",
    cases: [
      { suite: "t", classname: "", name: "flk", time_ms: 10, status: Passed, },
    ],
  }
  let r2 : @mbt-junit-diff.TestReport = {
    format: "tap",
    cases: [
      {
        suite: "t",
        classname: "",
        name: "flk",
        time_ms: 12,
        status: Failed("err"),
      },
    ],
  }
  let policy = @mbt-junit-diff.GatePolicy::default()
  let diff = @mbt-junit-diff.diff_reports(r1, r1, policy)
  let verdict = @mbt-junit-diff.evaluate_gate(diff, r1, policy)
  let flaky = @mbt-junit-diff.flaky_summary([r1, r2])
  let html = @mbt-junit-diff.render_html_report(diff, verdict, flaky, [], [])
  assert_true(html.contains("<h2>Flaky Tests</h2>"))
  assert_true(html.contains("50%"))
}
