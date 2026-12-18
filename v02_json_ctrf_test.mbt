///|
test "json: parses nested object array primitives and escapes" {
  let raw = "{\"ok\":true,\"n\":42,\"f\":1.25,\"empty\":null,\"arr\":[1,\"a\\nb\\t\\u0041\"]}"
  let val = @mbt-junit-diff.parse_json(raw).unwrap()
  match val {
    JObj(m) => {
      assert_true(m.get("ok") == Some(JBool(true)))
      assert_true(m.get("n") == Some(JNum("42")))
      assert_true(m.get("empty") == Some(JNull))
      match m.get("arr") {
        Some(JArr(items)) => {
          inspect(items.length(), content="2")
          assert_true(items[1] == JStr("a\nb\tA"))
        }
        _ => abort("expected array")
      }
    }
    _ => abort("expected object")
  }
}

///|
test "json: reports line and col on trailing tokens" {
  let res = @mbt-junit-diff.parse_json("{\"a\":1}\n  extra")
  match res {
    Err(e) => {
      inspect(e.line, content="2")
      assert_true(e.message.contains("trailing"))
    }
    Ok(_) => abort("expected error")
  }
}

///|
test "json: reports unterminated string" {
  let res = @mbt-junit-diff.parse_json("{\"a\":\"unterminated}")
  match res {
    Err(e) => assert_true(e.message.contains("Unterminated JSON string"))
    Ok(_) => abort("expected error")
  }
}

///|
test "json: reports invalid unicode escape" {
  let res = @mbt-junit-diff.parse_json("\"\\u12ZZ\"")
  match res {
    Err(e) => assert_true(e.message.contains("Invalid hex"))
    Ok(_) => abort("expected error")
  }
}

///|
test "ctrf: parses passed failed skipped pending and other statuses" {
  let raw =
    #|{
    #|  "results": {
    #|    "tool": { "name": "vitest" },
    #|    "tests": [
    #|      { "name": "adds_tax", "suite": "billing", "status": "passed", "duration": 18 },
    #|      { "name": "rejects_card", "suite": "billing", "filePath": "billing/pay.spec.ts", "status": "failed", "duration": 44, "message": "expected 402" },
    #|      { "name": "legacy_flow", "suite": "billing", "status": "skipped", "duration": 0 },
    #|      { "name": "future_flow", "suite": "billing", "status": "pending", "duration": 0 },
    #|      { "name": "crashed_worker", "suite": "billing", "status": "other", "duration": 100, "trace": "OOM killed" }
    #|    ]
    #|  }
    #|}
  let report = @mbt-junit-diff.parse_ctrf(raw).unwrap()
  inspect(report.format, content="ctrf")
  let counts = report.counts()
  inspect(counts.total, content="5")
  inspect(counts.passed, content="1")
  inspect(counts.failed, content="1")
  inspect(counts.skipped, content="2")
  inspect(counts.errored, content="1")
  inspect(report.cases[1].key(), content="billing/pay.spec.ts::rejects_card")
  inspect(report.cases[1].time_ms, content="44")
  inspect(report.cases[4].status.detail(), content="OOM killed")
}

///|
test "ctrf: error when results object is missing" {
  let res = @mbt-junit-diff.parse_ctrf("{\"tests\":[]}")
  match res {
    Err(e) => assert_true(e.message.contains("missing 'results'"))
    Ok(_) => abort("expected error")
  }
}

///|
test "ctrf: error when tests array is missing" {
  let res = @mbt-junit-diff.parse_ctrf("{\"results\":{}}")
  match res {
    Err(e) => assert_true(e.message.contains("missing 'tests'"))
    Ok(_) => abort("expected error")
  }
}

///|
test "ctrf: error when root is not object" {
  let res = @mbt-junit-diff.parse_ctrf("[1, 2, 3]")
  match res {
    Err(e) => assert_true(e.message.contains("must be a JSON object"))
    Ok(_) => abort("expected error")
  }
}
