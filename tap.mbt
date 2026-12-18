///|
/// Pure MoonBit zero-dependency TAP v13 parser.
fn split_lines(input : String) -> Array[String] {
  let lines : Array[String] = []
  let sb = StringBuilder()
  let mut prev_cr = false
  for ch in input {
    if ch == '\r' {
      lines.push(sb.to_string())
      sb.reset()
      prev_cr = true
    } else if ch == '\n' {
      if !prev_cr {
        lines.push(sb.to_string())
        sb.reset()
      }
      prev_cr = false
    } else {
      prev_cr = false
      sb.write_char(ch)
    }
  }
  let tail = sb.to_string()
  if tail.length() > 0 || lines.length() == 0 {
    lines.push(tail)
  }
  lines
}

///|
fn to_lower_ascii(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    if ch >= 'A' && ch <= 'Z' {
      let lower = (ch.to_int() + 32).to_char()
      match lower {
        Some(c) => sb.write_char(c)
        None => sb.write_char(ch)
      }
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
fn strip_leading_ws(s : String) -> (Int32, String) {
  let chars : Array[Char] = []
  for ch in s {
    chars.push(ch)
  }
  let mut i = 0
  while i < chars.length() && (chars[i] == ' ' || chars[i] == '\t') {
    i += 1
  }
  let sb = StringBuilder()
  let mut j = i
  while j < chars.length() {
    sb.write_char(chars[j])
    j += 1
  }
  (i, sb.to_string())
}

///|
fn substr_chars(chars : Array[Char], start : Int32, end : Int32) -> String {
  let sb = StringBuilder()
  let mut i = start
  while i < end && i < chars.length() {
    sb.write_char(chars[i])
    i += 1
  }
  sb.to_string()
}

///|
fn string_to_chars(s : String) -> Array[Char] {
  let chars : Array[Char] = []
  for ch in s {
    chars.push(ch)
  }
  chars
}

///|
fn starts_with_str(s : String, prefix : String) -> Bool {
  let sc = string_to_chars(s)
  let pc = string_to_chars(prefix)
  if pc.length() > sc.length() {
    return false
  }
  let mut i = 0
  while i < pc.length() {
    if sc[i] != pc[i] {
      return false
    }
    i += 1
  }
  true
}

///|
fn unquote_yaml_scalar(raw : String) -> String {
  let trimmed = trim_ascii(raw)
  let chars = string_to_chars(trimmed)
  if chars.length() >= 2 {
    let first = chars[0]
    let last = chars[chars.length() - 1]
    if (first == '"' && last == '"') || (first == '\'' && last == '\'') {
      return substr_chars(chars, 1, chars.length() - 1)
    }
  }
  trimmed
}

///|
fn parse_tap_plan(line : String) -> Int32? {
  // Expected format: 1..N (optionally followed by # SKIP ...)
  let chars = string_to_chars(line)
  if chars.length() < 4 || chars[0] != '1' || chars[1] != '.' || chars[2] != '.' {
    return None
  }
  let mut i = 3
  let num_sb = StringBuilder()
  while i < chars.length() && chars[i] >= '0' && chars[i] <= '9' {
    num_sb.write_char(chars[i])
    i += 1
  }
  if num_sb.to_string().length() == 0 {
    return None
  }
  // Ensure remaining characters are whitespace or a # comment
  while i < chars.length() && (chars[i] == ' ' || chars[i] == '\t') {
    i += 1
  }
  if i < chars.length() && chars[i] != '#' {
    return None
  }
  parse_uint_dec(num_sb.to_string())
}

///|
/// Parse a TAP v13 test output string into a normalized `TestReport`.
pub fn parse_tap(input : String) -> Result[TestReport, ParseError] {
  let lines = split_lines(input)
  let cases : Array[TestCase] = []
  let mut saw_tap_signal = false
  let mut in_yaml = false
  let mut yaml_start_line = 0
  let mut line_idx = 0

  while line_idx < lines.length() {
    let line_no = line_idx + 1
    let raw_line = lines[line_idx]
    let (indent, trimmed_left) = strip_leading_ws(raw_line)
    let trimmed = trim_ascii(raw_line)
    line_idx += 1

    if in_yaml {
      if trimmed == "..." {
        in_yaml = false
        continue
      }
      if cases.length() > 0 {
        let last_idx = cases.length() - 1
        let cur = cases[last_idx]
        let lower = to_lower_ascii(trimmed)
        if starts_with_str(lower, "message:") {
          let chars = string_to_chars(trimmed)
          let msg = unquote_yaml_scalar(substr_chars(chars, 8, chars.length()))
          let new_status : CaseStatus = match cur.status {
            Failed(_) => Failed(msg)
            Errored(_) => Errored(msg)
            Skipped(_) => Skipped(msg)
            Passed => Passed
          }
          cases[last_idx] = { ..cur, status: new_status, }
        } else if starts_with_str(lower, "duration_ms:") {
          let chars = string_to_chars(trimmed)
          let val = unquote_yaml_scalar(substr_chars(chars, 12, chars.length()))
          match parse_uint_dec(val) {
            Some(ms) => cases[last_idx] = { ..cur, time_ms: ms, }
            None => ()
          }
        }
      }
      continue
    }

    if trimmed.length() == 0 {
      continue
    }
    if indent >= 2 && trimmed == "---" && cases.length() > 0 {
      in_yaml = true
      yaml_start_line = line_no
      continue
    }
    if starts_with_str(trimmed_left, "#") {
      continue
    }
    let lower_line = to_lower_ascii(trimmed)
    if starts_with_str(lower_line, "tap version ") {
      saw_tap_signal = true
      continue
    }
    if starts_with_str(lower_line, "bail out!") {
      saw_tap_signal = true
      let chars = string_to_chars(trimmed)
      let reason = trim_ascii(substr_chars(chars, 9, chars.length()))
      cases.push({
        suite: "tap",
        classname: "",
        name: "bail_out",
        time_ms: 0,
        status: Errored(if reason.length() > 0 { reason } else { "Bail out!" }),
      })
      break
    }
    match parse_tap_plan(trimmed) {
      Some(_) => {
        saw_tap_signal = true
        continue
      }
      None => ()
    }

    let is_ok = trimmed == "ok" || starts_with_str(trimmed, "ok ")
    let is_not_ok = trimmed == "not ok" || starts_with_str(trimmed, "not ok ")
    if is_ok || is_not_ok {
      saw_tap_signal = true
      let chars = string_to_chars(trimmed)
      let mut pos = if is_ok { 2 } else { 6 }
      while pos < chars.length() && (chars[pos] == ' ' || chars[pos] == '\t') {
        pos += 1
      }
      // Optional test number
      let num_start = pos
      while pos < chars.length() && chars[pos] >= '0' && chars[pos] <= '9' {
        pos += 1
      }
      let num_str = substr_chars(chars, num_start, pos)
      while pos < chars.length() && (chars[pos] == ' ' || chars[pos] == '\t') {
        pos += 1
      }
      // Optional '-' separator
      if pos < chars.length() && chars[pos] == '-' {
        pos += 1
        while pos < chars.length() && (chars[pos] == ' ' || chars[pos] == '\t') {
          pos += 1
        }
      }
      let rest = substr_chars(chars, pos, chars.length())
      // Split description and optional # directive (unescaped '#')
      let rest_chars = string_to_chars(rest)
      let mut hash_idx = -1
      let mut k = 0
      while k < rest_chars.length() {
        if rest_chars[k] == '#' && (k == 0 || rest_chars[k - 1] != '\\') {
          hash_idx = k
          break
        }
        k += 1
      }
      let desc_raw = if hash_idx >= 0 {
        substr_chars(rest_chars, 0, hash_idx)
      } else {
        rest
      }
      let dir_raw = if hash_idx >= 0 {
        trim_ascii(substr_chars(rest_chars, hash_idx + 1, rest_chars.length()))
      } else {
        ""
      }
      let desc = trim_ascii(desc_raw)
      let name = if desc.length() > 0 {
        desc
      } else if num_str.length() > 0 {
        "test_" + num_str
      } else {
        "test_" + (cases.length() + 1).to_string()
      }

      let dir_lower = to_lower_ascii(dir_raw)
      let status : CaseStatus = if starts_with_str(dir_lower, "skip") {
        let dchars = string_to_chars(dir_raw)
        let reason = trim_ascii(substr_chars(dchars, 4, dchars.length()))
        Skipped(if reason.length() > 0 { reason } else { "SKIP" })
      } else if starts_with_str(dir_lower, "todo") {
        let dchars = string_to_chars(dir_raw)
        let reason = trim_ascii(substr_chars(dchars, 4, dchars.length()))
        Skipped(if reason.length() > 0 { "TODO: " + reason } else { "TODO" })
      } else if is_ok {
        Passed
      } else {
        Failed(if dir_raw.length() > 0 { dir_raw } else { "not ok" })
      }

      cases.push({ suite: "tap", classname: "", name, time_ms: 0, status, })
      continue
    }

    // Unrecognized non-comment top-level line before any TAP header is an error
    if !saw_tap_signal {
      return Err({
        line: line_no,
        col: 1,
        message: "Expected TAP version, plan (1..N), or test point ('ok' / 'not ok')",
      })
    }
  }

  if in_yaml {
    return Err({
      line: yaml_start_line,
      col: 1,
      message: "Unterminated TAP YAMLish diagnostic block (missing '...')",
    })
  }
  if !saw_tap_signal {
    return Err({ line: 1, col: 1, message: "Empty or unrecognized TAP input", })
  }
  Ok({ format: "tap", cases, })
}
