///|
test "tap: basic version 13 plan and ok/not ok" {
  let tap =
    #|TAP version 13
    #|1..2
    #|ok 1 - parses headers
    #|not ok 2 - validates token
  let report = @mbt-junit-diff.parse_tap(tap).unwrap()
  inspect(report.format, content="tap")
  let counts = report.counts()
  inspect(counts.total, content="2")
  inspect(counts.passed, content="1")
  inspect(counts.failed, content="1")
  inspect(report.cases[0].name, content="parses headers")
  inspect(report.cases[1].name, content="validates token")
}

///|
test "tap: trailing plan and comments" {
  let tap =
    #|# suite start
    #|ok 1 alpha
    #|ok 2 beta
    #|1..2
  let report = @mbt-junit-diff.parse_tap(tap).unwrap()
  inspect(report.cases.length(), content="2")
  inspect(report.cases[0].name, content="alpha")
  inspect(report.cases[1].name, content="beta")
}

///|
test "tap: skip and todo directives case-insensitive" {
  let tap =
    #|TAP version 13
    #|1..3
    #|ok 1 - legacy endpoint # skip deprecated
    #|not ok 2 - future feature # TODO not implemented
    #|ok 3 - active feature
  let report = @mbt-junit-diff.parse_tap(tap).unwrap()
  let counts = report.counts()
  inspect(counts.passed, content="1")
  inspect(counts.skipped, content="2")
  inspect(report.cases[0].status.detail(), content="deprecated")
  inspect(report.cases[1].status.detail(), content="TODO: not implemented")
}

///|
test "tap: yamlish diagnostic block message and duration_ms" {
  let tap =
    #|TAP version 13
    #|1..1
    #|not ok 1 - retry webhook
    #|  ---
    #|  message: "upstream 503"
    #|  duration_ms: 145
    #|  ...
  let report = @mbt-junit-diff.parse_tap(tap).unwrap()
  inspect(report.cases[0].time_ms, content="145")
  inspect(report.cases[0].status.detail(), content="upstream 503")
}

///|
test "tap: bail out recorded as errored case" {
  let tap =
    #|TAP version 13
    #|1..3
    #|ok 1 - db connect
    #|Bail out! database unreachable
    #|ok 2 - never reached
  let report = @mbt-junit-diff.parse_tap(tap).unwrap()
  inspect(report.cases.length(), content="2")
  inspect(report.cases[1].name, content="bail_out")
  assert_true(report.cases[1].is_failure())
  inspect(report.cases[1].status.detail(), content="database unreachable")
}

///|
test "tap: 1..0 skipped suite plan" {
  let tap =
    #|TAP version 13
    #|1..0 # SKIP no gpu available
  let report = @mbt-junit-diff.parse_tap(tap).unwrap()
  inspect(report.cases.length(), content="0")
}

///|
test "tap: unnamed ok lines generate deterministic names" {
  let tap =
    #|1..2
    #|ok 1
    #|not ok
  let report = @mbt-junit-diff.parse_tap(tap).unwrap()
  inspect(report.cases[0].name, content="test_1")
  inspect(report.cases[1].name, content="test_2")
}

///|
test "tap: error on empty input" {
  let res = @mbt-junit-diff.parse_tap("   \n  \n")
  match res {
    Err(e) => assert_true(e.message.contains("Empty or unrecognized TAP"))
    Ok(_) => abort("expected ParseError")
  }
}

///|
test "tap: error on unrecognized first line" {
  let res = @mbt-junit-diff.parse_tap("hello world\nnot tap")
  match res {
    Err(e) => {
      inspect(e.line, content="1")
      assert_true(e.message.contains("Expected TAP"))
    }
    Ok(_) => abort("expected ParseError")
  }
}

///|
test "tap: error on unterminated yamlish block" {
  let tap =
    #|TAP version 13
    #|1..1
    #|not ok 1 - broken
    #|  ---
    #|  message: "missing end"
  let res = @mbt-junit-diff.parse_tap(tap)
  match res {
    Err(e) => {
      inspect(e.line, content="4")
      assert_true(e.message.contains("Unterminated TAP YAMLish"))
    }
    Ok(_) => abort("expected ParseError")
  }
}
