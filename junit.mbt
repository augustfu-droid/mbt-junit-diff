///|
/// Pure MoonBit zero-dependency JUnit XML parser.
priv struct XmlScanner {
  chars : Array[Char]
  mut pos : Int32
  mut line : Int32
  mut col : Int32
}

///|
fn XmlScanner::new(input : String) -> XmlScanner {
  let chars : Array[Char] = []
  for ch in input {
    chars.push(ch)
  }
  { chars, pos: 0, line: 1, col: 1, }
}

///|
fn XmlScanner::eof(self : XmlScanner) -> Bool {
  self.pos >= self.chars.length()
}

///|
fn XmlScanner::peek(self : XmlScanner) -> Char? {
  if self.pos < self.chars.length() {
    Some(self.chars[self.pos])
  } else {
    None
  }
}

///|
fn XmlScanner::advance(self : XmlScanner) -> Char? {
  if self.pos >= self.chars.length() {
    return None
  }
  let ch = self.chars[self.pos]
  self.pos += 1
  if ch == '\n' {
    self.line += 1
    self.col = 1
  } else {
    self.col += 1
  }
  Some(ch)
}

///|
fn XmlScanner::starts_with(self : XmlScanner, pat : String) -> Bool {
  let mut idx = self.pos
  for ch in pat {
    if idx >= self.chars.length() || self.chars[idx] != ch {
      return false
    }
    idx += 1
  }
  true
}

///|
fn XmlScanner::consume_literal(self : XmlScanner, pat : String) -> Bool {
  if !self.starts_with(pat) {
    return false
  }
  for _ in pat {
    let _ = self.advance()
  }
  true
}

///|
fn is_xml_ws(ch : Char) -> Bool {
  ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

///|
fn is_name_char(ch : Char) -> Bool {
  (ch >= 'a' && ch <= 'z') ||
  (ch >= 'A' && ch <= 'Z') ||
  (ch >= '0' && ch <= '9') ||
  ch == '_' ||
  ch == '-' ||
  ch == ':' ||
  ch == '.'
}

///|
fn XmlScanner::skip_ws(self : XmlScanner) -> Unit {
  while !self.eof() {
    match self.peek() {
      Some(ch) if is_xml_ws(ch) => {
        let _ = self.advance()
      }
      _ => break
    }
  }
}

///|
fn XmlScanner::read_name(self : XmlScanner) -> String {
  let sb = StringBuilder()
  while !self.eof() {
    match self.peek() {
      Some(ch) if is_name_char(ch) => {
        let _ = self.advance()
        sb.write_char(ch)
      }
      _ => break
    }
  }
  sb.to_string()
}

///|
fn trim_ascii(s : String) -> String {
  let chars : Array[Char] = []
  for ch in s {
    chars.push(ch)
  }
  let mut start = 0
  let mut end = chars.length()
  while start < end && is_xml_ws(chars[start]) {
    start += 1
  }
  while end > start && is_xml_ws(chars[end - 1]) {
    end -= 1
  }
  let sb = StringBuilder()
  let mut i = start
  while i < end {
    sb.write_char(chars[i])
    i += 1
  }
  sb.to_string()
}

///|
fn parse_uint_dec(s : String) -> Int32? {
  if s.length() == 0 {
    return None
  }
  let mut acc = 0
  for ch in s {
    if ch < '0' || ch > '9' {
      return None
    }
    acc = acc * 10 + (ch.to_int() - '0'.to_int())
  }
  Some(acc)
}

///|
fn parse_uint_hex(s : String) -> Int32? {
  if s.length() == 0 {
    return None
  }
  let mut acc = 0
  for ch in s {
    let digit = if ch >= '0' && ch <= '9' {
      ch.to_int() - '0'.to_int()
    } else if ch >= 'a' && ch <= 'f' {
      10 + (ch.to_int() - 'a'.to_int())
    } else if ch >= 'A' && ch <= 'F' {
      10 + (ch.to_int() - 'A'.to_int())
    } else {
      return None
    }
    acc = acc * 16 + digit
  }
  Some(acc)
}

///|
fn unescape_xml(raw : String) -> String {
  let chars : Array[Char] = []
  for ch in raw {
    chars.push(ch)
  }
  let sb = StringBuilder()
  let len = chars.length()
  let mut i = 0
  while i < len {
    if chars[i] == '&' {
      let mut semi = i + 1
      while semi < len && chars[semi] != ';' && semi - i <= 12 {
        semi += 1
      }
      if semi < len && chars[semi] == ';' {
        let ent_sb = StringBuilder()
        let mut j = i + 1
        while j < semi {
          ent_sb.write_char(chars[j])
          j += 1
        }
        let ent = ent_sb.to_string()
        if ent == "amp" {
          sb.write_char('&')
          i = semi + 1
          continue
        } else if ent == "lt" {
          sb.write_char('<')
          i = semi + 1
          continue
        } else if ent == "gt" {
          sb.write_char('>')
          i = semi + 1
          continue
        } else if ent == "quot" {
          sb.write_char('"')
          i = semi + 1
          continue
        } else if ent == "apos" {
          sb.write_char('\'')
          i = semi + 1
          continue
        } else if ent.length() >= 2 && chars[i + 1] == '#' {
          let num_sb = StringBuilder()
          let is_hex = ent.length() >= 3 &&
            (chars[i + 2] == 'x' || chars[i + 2] == 'X')
          let mut k = if is_hex { i + 3 } else { i + 2 }
          while k < semi {
            num_sb.write_char(chars[k])
            k += 1
          }
          let parsed = if is_hex {
            parse_uint_hex(num_sb.to_string())
          } else {
            parse_uint_dec(num_sb.to_string())
          }
          match parsed {
            Some(code) =>
              match code.to_char() {
                Some(decoded) => {
                  sb.write_char(decoded)
                  i = semi + 1
                  continue
                }
                None => ()
              }
            None => ()
          }
        }
      }
    }
    sb.write_char(chars[i])
    i += 1
  }
  sb.to_string()
}

///|
/// Parse a decimal seconds string (e.g. "0.042", "1.5", "2") into integer milliseconds.
fn parse_seconds_to_ms(raw : String) -> Int32 {
  let s = trim_ascii(raw)
  if s.length() == 0 {
    return 0
  }
  let mut whole = 0
  let mut frac_ms = 0
  let mut frac_digits = 0
  let mut seen_dot = false
  for ch in s {
    if ch == '.' {
      if seen_dot {
        break
      }
      seen_dot = true
    } else if ch >= '0' && ch <= '9' {
      let d = ch.to_int() - '0'.to_int()
      if !seen_dot {
        whole = whole * 10 + d
      } else if frac_digits < 3 {
        frac_ms = frac_ms * 10 + d
        frac_digits += 1
      } else if frac_digits == 3 {
        if d >= 5 {
          frac_ms += 1
        }
        frac_digits += 1
      }
    } else if ch == ',' {
      continue
    } else {
      break
    }
  }
  while frac_digits < 3 {
    frac_ms = frac_ms * 10
    frac_digits += 1
  }
  whole * 1000 + frac_ms
}

///|
fn XmlScanner::skip_until(
  self : XmlScanner,
  delim : String,
  err_msg : String,
) -> Result[String, ParseError] {
  let start_line = self.line
  let start_col = self.col
  let sb = StringBuilder()
  while !self.eof() {
    if self.consume_literal(delim) {
      return Ok(sb.to_string())
    }
    match self.advance() {
      Some(ch) => sb.write_char(ch)
      None => break
    }
  }
  Err({ line: start_line, col: start_col, message: err_msg, })
}

///|
fn XmlScanner::read_attributes(
  self : XmlScanner,
) -> Result[(Map[String, String], Bool), ParseError] {
  let attrs : Map[String, String] = Map([])
  while !self.eof() {
    self.skip_ws()
    if self.consume_literal("/>") {
      return Ok((attrs, true))
    }
    if self.consume_literal(">") {
      return Ok((attrs, false))
    }
    let key_line = self.line
    let key_col = self.col
    let key = self.read_name()
    if key.length() == 0 {
      return Err({
        line: key_line,
        col: key_col,
        message: "Expected XML attribute name or tag close",
      })
    }
    self.skip_ws()
    if !self.consume_literal("=") {
      return Err({
        line: self.line,
        col: self.col,
        message: "Expected '=' after attribute '\{key}'",
      })
    }
    self.skip_ws()
    let quote = match self.advance() {
      Some('"') => '"'
      Some('\'') => '\''
      _ =>
        return Err({
          line: self.line,
          col: self.col,
          message: "Expected quoted value for attribute '\{key}'",
        })
    }
    let val_line = self.line
    let val_col = self.col
    let sb = StringBuilder()
    let mut closed = false
    while !self.eof() {
      match self.advance() {
        Some(ch) if ch == quote => {
          closed = true
          break
        }
        Some(ch) => sb.write_char(ch)
        None => break
      }
    }
    if !closed {
      return Err({
        line: val_line,
        col: val_col,
        message: "Unterminated attribute value for '\{key}'",
      })
    }
    attrs[key] = unescape_xml(sb.to_string())
  }
  Err({
    line: self.line,
    col: self.col,
    message: "Unexpected end of input while reading XML tag attributes",
  })
}

///|
/// Parse a JUnit XML string (single `<testsuite>` or `<testsuites>`) into a normalized `TestReport`.
pub fn parse_junit(input : String) -> Result[TestReport, ParseError] {
  let sc = XmlScanner::new(input)
  let cases : Array[TestCase] = []
  let tag_stack : Array[String] = []
  let suite_stack : Array[String] = []
  let mut saw_junit_root = false

  let mut in_case = false
  let mut case_suite = ""
  let mut case_class = ""
  let mut case_name = ""
  let mut case_time_ms = 0
  let mut case_status : CaseStatus = Passed

  let mut status_tag = ""
  let mut status_attr_msg = ""
  let mut status_body = StringBuilder()

  while !sc.eof() {
    match sc.peek() {
      Some('<') => {
        let open_line = sc.line
        let open_col = sc.col
        if sc.consume_literal("<!--") {
          match sc.skip_until("-->", "Unterminated XML comment") {
            Ok(_) => continue
            Err(e) => return Err(e)
          }
        }
        if sc.consume_literal("<![CDATA[") {
          match sc.skip_until("]]>", "Unterminated CDATA section") {
            Ok(text) => {
              if status_tag.length() > 0 {
                status_body.write_string(text)
              }
              continue
            }
            Err(e) => return Err(e)
          }
        }
        if sc.consume_literal("<?") {
          match sc.skip_until("?>", "Unterminated XML processing instruction") {
            Ok(_) => continue
            Err(e) => return Err(e)
          }
        }
        if sc.consume_literal("</") {
          let close_name = sc.read_name()
          sc.skip_ws()
          if close_name.length() == 0 || !sc.consume_literal(">") {
            return Err({
              line: open_line,
              col: open_col,
              message: "Malformed closing XML tag",
            })
          }
          match tag_stack.pop() {
            Some(expected) =>
              if expected != close_name {
                return Err({
                  line: open_line,
                  col: open_col,
                  message: "Mismatched closing tag </\{close_name}>, expected </\{expected}>",
                })
              }
            None =>
              return Err({
                line: open_line,
                col: open_col,
                message: "Unexpected closing tag </\{close_name}>",
              })
          }
          if close_name == "testsuite" {
            let _ = suite_stack.pop()
          } else if close_name == "testcase" && in_case {
            cases.push({
              suite: case_suite,
              classname: case_class,
              name: case_name,
              time_ms: case_time_ms,
              status: case_status,
            })
            in_case = false
          } else if status_tag.length() > 0 && close_name == status_tag {
            let body_trimmed = trim_ascii(status_body.to_string())
            let msg = if status_attr_msg.length() > 0 {
              status_attr_msg
            } else {
              body_trimmed
            }
            if status_tag == "failure" {
              case_status = Failed(msg)
            } else if status_tag == "error" {
              case_status = Errored(msg)
            } else if status_tag == "skipped" {
              case_status = Skipped(msg)
            }
            status_tag = ""
            status_attr_msg = ""
            status_body = StringBuilder()
          }
          continue
        }
        // Regular opening tag
        let _ = sc.advance() // consume '<'
        let tag_name = sc.read_name()
        if tag_name.length() == 0 {
          return Err({
            line: open_line,
            col: open_col,
            message: "Expected XML tag name after '<'",
          })
        }
        let (attrs, self_closing) = match sc.read_attributes() {
          Ok(pair) => pair
          Err(e) => return Err(e)
        }
        if tag_name == "testsuites" || tag_name == "testsuite" {
          saw_junit_root = true
        }
        if tag_name == "testsuite" {
          let sname = match attrs.get("name") {
            Some(v) => v
            None => ""
          }
          if !self_closing {
            suite_stack.push(sname)
          }
        } else if tag_name == "testcase" {
          saw_junit_root = true
          let cur_suite = if suite_stack.length() > 0 {
            suite_stack[suite_stack.length() - 1]
          } else {
            ""
          }
          let cname = match attrs.get("classname") {
            Some(v) => v
            None => ""
          }
          let tname = match attrs.get("name") {
            Some(v) => v
            None => ""
          }
          let tms = match attrs.get("time") {
            Some(v) => parse_seconds_to_ms(v)
            None => 0
          }
          if self_closing {
            cases.push({
              suite: cur_suite,
              classname: cname,
              name: tname,
              time_ms: tms,
              status: Passed,
            })
          } else {
            in_case = true
            case_suite = cur_suite
            case_class = cname
            case_name = tname
            case_time_ms = tms
            case_status = Passed
          }
        } else if in_case &&
          (
            tag_name == "failure" ||
            tag_name == "error" ||
            tag_name == "skipped"
          ) {
          let msg = match attrs.get("message") {
            Some(v) => v
            None =>
              match attrs.get("type") {
                Some(t) => t
                None => ""
              }
          }
          if self_closing {
            if tag_name == "failure" {
              case_status = Failed(msg)
            } else if tag_name == "error" {
              case_status = Errored(msg)
            } else {
              case_status = Skipped(msg)
            }
          } else {
            status_tag = tag_name
            status_attr_msg = msg
            status_body = StringBuilder()
          }
        }
        if !self_closing {
          tag_stack.push(tag_name)
        }
      }
      Some(_) => {
        let text_sb = StringBuilder()
        while !sc.eof() {
          match sc.peek() {
            Some('<') | None => break
            Some(_) =>
              match sc.advance() {
                Some(ch) => text_sb.write_char(ch)
                None => break
              }
          }
        }
        if status_tag.length() > 0 {
          status_body.write_string(unescape_xml(text_sb.to_string()))
        }
      }
      None => break
    }
  }

  if tag_stack.length() > 0 {
    let unclosed = tag_stack[tag_stack.length() - 1]
    return Err({
      line: sc.line,
      col: sc.col,
      message: "Unclosed XML tag <\{unclosed}>",
    })
  }
  if !saw_junit_root {
    return Err({
      line: 1,
      col: 1,
      message: "Input does not contain a JUnit <testsuite> or <testcase> element",
    })
  }
  Ok({ format: "junit", cases, })
}
