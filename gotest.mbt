///|
/// Stateful `go test -json` NDJSON event stream parser and automatic format detector.
priv struct GoTestAcc {
  pkg : String
  name : String
  output : StringBuilder
  mut elapsed_ms : Int32
  mut status : CaseStatus
  mut completed : Bool
}

///|
/// Parse a `go test -json` NDJSON stream into a normalized `TestReport`.
/// Correlates interleaved `run`, `output`, `pass`, `fail`, and `skip` events by `(Package, Test)`.
pub fn parse_go_test_json(input : String) -> Result[TestReport, ParseError] {
  let lines = split_lines(input)
  let acc_map : Map[String, GoTestAcc] = Map([])
  let order : Array[String] = []
  let mut saw_event = false

  let mut idx = 0
  while idx < lines.length() {
    let line_no = idx + 1
    let trimmed = trim_ascii(lines[idx])
    idx += 1
    if trimmed.length() == 0 {
      continue
    }
    let obj = match parse_json(trimmed) {
      Ok(JObj(m)) => m
      Ok(_) =>
        return Err({
          line: line_no,
          col: 1,
          message: "Expected JSON object per line in go test -json stream",
        })
      Err(e) => return Err({ line: line_no, col: e.col, message: e.message, })
    }
    let action = to_lower_ascii(json_get_str(obj, "Action"))
    if action.length() == 0 {
      return Err({
        line: line_no,
        col: 1,
        message: "go test -json event missing 'Action' field",
      })
    }
    saw_event = true
    let test_name = json_get_str(obj, "Test")
    if test_name.length() == 0 {
      // Package-level lifecycle/summary event; skip as a test case
      continue
    }
    let pkg = json_get_str(obj, "Package")
    let key = if pkg.length() > 0 { pkg + "::" + test_name } else { test_name }
    let acc = match acc_map.get(key) {
      Some(existing) => existing
      None => {
        let fresh : GoTestAcc = {
          pkg,
          name: test_name,
          output: StringBuilder(),
          elapsed_ms: 0,
          status: Passed,
          completed: false,
        }
        acc_map[key] = fresh
        order.push(key)
        fresh
      }
    }

    if action == "output" {
      let out = json_get_str(obj, "Output")
      let clean = trim_ascii(out)
      if clean.length() > 0 &&
        !starts_with_str(clean, "=== RUN") &&
        !starts_with_str(clean, "--- PASS:") &&
        !starts_with_str(clean, "--- FAIL:") &&
        !starts_with_str(clean, "--- SKIP:") {
        if acc.output.to_string().length() > 0 {
          acc.output.write_string(" | ")
        }
        acc.output.write_string(clean)
      }
    } else if action == "pass" || action == "fail" || action == "skip" {
      match obj.get("Elapsed") {
        Some(JNum(s)) => acc.elapsed_ms = parse_seconds_to_ms(s)
        Some(JStr(s)) => acc.elapsed_ms = parse_seconds_to_ms(s)
        _ => ()
      }
      acc.completed = true
      let detail = acc.output.to_string()
      if action == "pass" {
        acc.status = Passed
      } else if action == "fail" {
        acc.status = Failed(if detail.length() > 0 { detail } else { "FAIL" })
      } else {
        acc.status = Skipped(if detail.length() > 0 { detail } else { "SKIP" })
      }
    }
  }

  if !saw_event {
    return Err({ line: 1, col: 1, message: "Empty go test -json input", })
  }

  let cases : Array[TestCase] = []
  for k in order {
    match acc_map.get(k) {
      Some(acc) =>
        if acc.completed {
          cases.push({
            suite: acc.pkg,
            classname: acc.pkg,
            name: acc.name,
            time_ms: acc.elapsed_ms,
            status: acc.status,
          })
        }
      None => ()
    }
  }
  Ok({ format: "go-test-json", cases, })
}

///|
/// Automatically detect format (JUnit XML, CTRF JSON, `go test -json` NDJSON, or TAP v13)
/// and parse into a normalized `TestReport`.
pub fn parse_auto(input : String) -> Result[TestReport, ParseError] {
  let trimmed = trim_ascii(input)
  if trimmed.length() == 0 {
    return Err({ line: 1, col: 1, message: "Empty test report input", })
  }
  if starts_with_str(trimmed, "<") {
    return parse_junit(input)
  }
  if starts_with_str(trimmed, "{") {
    // Distinguish CTRF JSON vs go test -json NDJSON
    match parse_ctrf(input) {
      Ok(r) => return Ok(r)
      Err(_) => return parse_go_test_json(input)
    }
  }
  parse_tap(input)
}
