///|
test "gotest: parses interleaved concurrent packages and buffered failure output" {
  let ndjson =
    #|{"Action":"run","Package":"example.com/auth","Test":"TestToken"}
    #|{"Action":"run","Package":"example.com/pay","Test":"TestCharge"}
    #|{"Action":"output","Package":"example.com/pay","Test":"TestCharge","Output":"    pay_test.go:42: expected 200, got 502\n"}
    #|{"Action":"pass","Package":"example.com/auth","Test":"TestToken","Elapsed":0.015}
    #|{"Action":"fail","Package":"example.com/pay","Test":"TestCharge","Elapsed":0.125}
    #|{"Action":"fail","Package":"example.com/pay","Elapsed":0.13}
  let report = @mbt-junit-diff.parse_go_test_json(ndjson).unwrap()
  inspect(report.format, content="go-test-json")
  inspect(report.cases.length(), content="2")
  inspect(report.cases[0].key(), content="example.com/auth::TestToken")
  inspect(report.cases[0].time_ms, content="15")
  assert_false(report.cases[0].is_failure())
  inspect(report.cases[1].key(), content="example.com/pay::TestCharge")
  inspect(report.cases[1].time_ms, content="125")
  assert_true(report.cases[1].is_failure())
  assert_true(report.cases[1].status.detail().contains("expected 200, got 502"))
}

///|
test "gotest: parses skipped test and filters runner boilerplate lines" {
  let ndjson =
    #|{"Action":"run","Package":"pkg/db","Test":"TestReplica"}
    #|{"Action":"output","Package":"pkg/db","Test":"TestReplica","Output":"=== RUN   TestReplica\n"}
    #|{"Action":"output","Package":"pkg/db","Test":"TestReplica","Output":"    db_test.go:10: requires docker\n"}
    #|{"Action":"output","Package":"pkg/db","Test":"TestReplica","Output":"--- SKIP: TestReplica (0.00s)\n"}
    #|{"Action":"skip","Package":"pkg/db","Test":"TestReplica","Elapsed":0}
  let report = @mbt-junit-diff.parse_go_test_json(ndjson).unwrap()
  inspect(report.cases.length(), content="1")
  assert_true(report.cases[0].is_skipped())
  inspect(
    report.cases[0].status.detail(),
    content="db_test.go:10: requires docker",
  )
}

///|
test "gotest: error on missing Action field with line number" {
  let ndjson =
    #|{"Action":"run","Package":"p","Test":"T1"}
    #|{"Package":"p","Test":"T1"}
  let res = @mbt-junit-diff.parse_go_test_json(ndjson)
  match res {
    Err(e) => {
      inspect(e.line, content="2")
      assert_true(e.message.contains("missing 'Action'"))
    }
    Ok(_) => abort("expected error")
  }
}

///|
test "gotest: error on empty stream" {
  let res = @mbt-junit-diff.parse_go_test_json("  \n\t\n")
  match res {
    Err(e) => assert_true(e.message.contains("Empty go test -json"))
    Ok(_) => abort("expected error")
  }
}

///|
test "parse_auto: detects junit xml" {
  let r = @mbt-junit-diff.parse_auto(
    "<testsuite name=\"s\"><testcase name=\"ok\" time=\"0.01\"/></testsuite>",
  ).unwrap()
  inspect(r.format, content="junit")
  inspect(r.cases.length(), content="1")
}

///|
test "parse_auto: detects ctrf json" {
  let r = @mbt-junit-diff.parse_auto(
    "{\"results\":{\"tests\":[{\"name\":\"t1\",\"status\":\"passed\",\"duration\":7}]}}",
  ).unwrap()
  inspect(r.format, content="ctrf")
  inspect(r.cases[0].time_ms, content="7")
}

///|
test "parse_auto: detects go test json ndjson" {
  let r = @mbt-junit-diff.parse_auto(
    "{\"Action\":\"pass\",\"Package\":\"p\",\"Test\":\"T1\",\"Elapsed\":0.02}\n",
  ).unwrap()
  inspect(r.format, content="go-test-json")
  inspect(r.cases[0].time_ms, content="20")
}

///|
test "parse_auto: detects tap v13 and rejects empty input" {
  let r = @mbt-junit-diff.parse_auto("TAP version 13\n1..1\nok 1 - works\n").unwrap()
  inspect(r.format, content="tap")
  inspect(r.cases.length(), content="1")
  match @mbt-junit-diff.parse_auto("   ") {
    Err(e) => assert_true(e.message.contains("Empty test report"))
    Ok(_) => abort("expected error")
  }
}
