///|
test "model: TestCase key and failure detection" {
  let tc1 : @mbt-junit-diff.TestCase = {
    suite: "auth",
    classname: "auth.LoginTest",
    name: "rejects_expired_token",
    time_ms: 42,
    status: Failed("expected 401"),
  }
  let tc2 : @mbt-junit-diff.TestCase = {
    suite: "auth",
    classname: "",
    name: "allows_valid_token",
    time_ms: 12,
    status: Passed,
  }
  inspect(tc1.key(), content="auth.LoginTest::rejects_expired_token")
  inspect(tc2.key(), content="auth::allows_valid_token")
  assert_true(tc1.is_failure())
  assert_false(tc2.is_failure())
}

///|
test "model: TestReport counts" {
  let report : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      { suite: "s", classname: "", name: "a", time_ms: 10, status: Passed, },
      {
        suite: "s",
        classname: "",
        name: "b",
        time_ms: 20,
        status: Failed("boom"),
      },
      {
        suite: "s",
        classname: "",
        name: "c",
        time_ms: 30,
        status: Errored("panic"),
      },
      {
        suite: "s",
        classname: "",
        name: "d",
        time_ms: 0,
        status: Skipped("todo"),
      },
    ],
  }
  let counts = report.counts()
  inspect(counts.total, content="4")
  inspect(counts.passed, content="1")
  inspect(counts.failed, content="1")
  inspect(counts.errored, content="1")
  inspect(counts.skipped, content="1")
}
