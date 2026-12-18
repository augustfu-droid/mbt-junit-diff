///|
/// Zero-dependency recursive-descent JSON parser and CTRF (Common Test Report Format) ingestion.
#derive(Debug, Eq)
pub(all) enum JsonVal {
  JNull
  JBool(Bool)
  JNum(String)
  JStr(String)
  JArr(Array[JsonVal])
  JObj(Map[String, JsonVal])
}

///|
priv struct JsonScanner {
  chars : Array[Char]
  mut pos : Int32
  mut line : Int32
  mut col : Int32
}

///|
fn JsonScanner::new(input : String) -> JsonScanner {
  { chars: string_to_chars(input), pos: 0, line: 1, col: 1, }
}

///|
fn JsonScanner::eof(self : JsonScanner) -> Bool {
  self.pos >= self.chars.length()
}

///|
fn JsonScanner::peek(self : JsonScanner) -> Char? {
  if self.pos < self.chars.length() {
    Some(self.chars[self.pos])
  } else {
    None
  }
}

///|
fn JsonScanner::advance(self : JsonScanner) -> Char? {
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
fn JsonScanner::skip_ws(self : JsonScanner) -> Unit {
  while !self.eof() {
    match self.peek() {
      Some(' ') | Some('\t') | Some('\r') | Some('\n') => {
        let _ = self.advance()
      }
      _ => break
    }
  }
}

///|
fn JsonScanner::consume_word(self : JsonScanner, word : String) -> Bool {
  let wc = string_to_chars(word)
  if self.pos + wc.length() > self.chars.length() {
    return false
  }
  let mut i = 0
  while i < wc.length() {
    if self.chars[self.pos + i] != wc[i] {
      return false
    }
    i += 1
  }
  let mut j = 0
  while j < wc.length() {
    let _ = self.advance()
    j += 1
  }
  true
}

///|
fn JsonScanner::parse_string(self : JsonScanner) -> Result[String, ParseError] {
  let start_line = self.line
  let start_col = self.col
  match self.advance() {
    Some('"') => ()
    _ =>
      return Err({
        line: start_line,
        col: start_col,
        message: "Expected '\"' to start JSON string",
      })
  }
  let sb = StringBuilder()
  while !self.eof() {
    match self.advance() {
      Some('"') => return Ok(sb.to_string())
      Some('\\') =>
        match self.advance() {
          Some('"') => sb.write_char('"')
          Some('\\') => sb.write_char('\\')
          Some('/') => sb.write_char('/')
          Some('b') => sb.write_char('\b')
          Some('f') => sb.write_char('\u{000C}')
          Some('n') => sb.write_char('\n')
          Some('r') => sb.write_char('\r')
          Some('t') => sb.write_char('\t')
          Some('u') => {
            let hex_sb = StringBuilder()
            let mut k = 0
            while k < 4 {
              match self.advance() {
                Some(h) => hex_sb.write_char(h)
                None =>
                  return Err({
                    line: self.line,
                    col: self.col,
                    message: "Incomplete \\uXXXX escape in JSON string",
                  })
              }
              k += 1
            }
            match parse_uint_hex(hex_sb.to_string()) {
              Some(code) =>
                match code.to_char() {
                  Some(decoded) => sb.write_char(decoded)
                  None => sb.write_char('?')
                }
              None =>
                return Err({
                  line: self.line,
                  col: self.col,
                  message: "Invalid hex digits in \\uXXXX escape",
                })
            }
          }
          _ =>
            return Err({
              line: self.line,
              col: self.col,
              message: "Invalid escape sequence in JSON string",
            })
        }
      Some(ch) => sb.write_char(ch)
      None => break
    }
  }
  Err({ line: start_line, col: start_col, message: "Unterminated JSON string", })
}

///|
fn JsonScanner::parse_number(self : JsonScanner) -> Result[String, ParseError] {
  let start_line = self.line
  let start_col = self.col
  let sb = StringBuilder()
  match self.peek() {
    Some('-') => {
      let _ = self.advance()
      sb.write_char('-')
    }
    _ => ()
  }
  let mut digits = 0
  while !self.eof() {
    match self.peek() {
      Some(ch) if ch >= '0' && ch <= '9' => {
        let _ = self.advance()
        sb.write_char(ch)
        digits += 1
      }
      _ => break
    }
  }
  if digits == 0 {
    return Err({
      line: start_line,
      col: start_col,
      message: "Invalid JSON number",
    })
  }
  match self.peek() {
    Some('.') => {
      let _ = self.advance()
      sb.write_char('.')
      let mut frac = 0
      while !self.eof() {
        match self.peek() {
          Some(ch) if ch >= '0' && ch <= '9' => {
            let _ = self.advance()
            sb.write_char(ch)
            frac += 1
          }
          _ => break
        }
      }
      if frac == 0 {
        return Err({
          line: self.line,
          col: self.col,
          message: "Expected digits after decimal point in JSON number",
        })
      }
    }
    _ => ()
  }
  match self.peek() {
    Some('e') | Some('E') => {
      let _ = self.advance()
      sb.write_char('e')
      match self.peek() {
        Some('+') | Some('-') => {
          let sign = self.advance().unwrap()
          sb.write_char(sign)
        }
        _ => ()
      }
      let mut exp_digits = 0
      while !self.eof() {
        match self.peek() {
          Some(ch) if ch >= '0' && ch <= '9' => {
            let _ = self.advance()
            sb.write_char(ch)
            exp_digits += 1
          }
          _ => break
        }
      }
      if exp_digits == 0 {
        return Err({
          line: self.line,
          col: self.col,
          message: "Expected digits in JSON number exponent",
        })
      }
    }
    _ => ()
  }
  Ok(sb.to_string())
}

///|
fn JsonScanner::parse_value(self : JsonScanner) -> Result[JsonVal, ParseError] {
  self.skip_ws()
  let line = self.line
  let col = self.col
  match self.peek() {
    None => Err({ line, col, message: "Unexpected end of JSON input", })
    Some('"') =>
      match self.parse_string() {
        Ok(s) => Ok(JStr(s))
        Err(e) => Err(e)
      }
    Some('{') => self.parse_object()
    Some('[') => self.parse_array()
    Some('t') =>
      if self.consume_word("true") {
        Ok(JBool(true))
      } else {
        Err({ line, col, message: "Invalid JSON literal", })
      }
    Some('f') =>
      if self.consume_word("false") {
        Ok(JBool(false))
      } else {
        Err({ line, col, message: "Invalid JSON literal", })
      }
    Some('n') =>
      if self.consume_word("null") {
        Ok(JNull)
      } else {
        Err({ line, col, message: "Invalid JSON literal", })
      }
    Some(ch) if ch == '-' || (ch >= '0' && ch <= '9') =>
      match self.parse_number() {
        Ok(n) => Ok(JNum(n))
        Err(e) => Err(e)
      }
    Some(ch) =>
      Err({ line, col, message: "Unexpected character '\{ch}' in JSON", })
  }
}

///|
fn JsonScanner::parse_array(self : JsonScanner) -> Result[JsonVal, ParseError] {
  let _ = self.advance() // '['
  let items : Array[JsonVal] = []
  self.skip_ws()
  if self.peek() == Some(']') {
    let _ = self.advance()
    return Ok(JArr(items))
  }
  while true {
    match self.parse_value() {
      Ok(v) => items.push(v)
      Err(e) => return Err(e)
    }
    self.skip_ws()
    match self.peek() {
      Some(',') => {
        let _ = self.advance()
      }
      Some(']') => {
        let _ = self.advance()
        return Ok(JArr(items))
      }
      _ =>
        return Err({
          line: self.line,
          col: self.col,
          message: "Expected ',' or ']' in JSON array",
        })
    }
  }
  Ok(JArr(items))
}

///|
fn JsonScanner::parse_object(self : JsonScanner) -> Result[JsonVal, ParseError] {
  let _ = self.advance() // '{'
  let map : Map[String, JsonVal] = Map([])
  self.skip_ws()
  if self.peek() == Some('}') {
    let _ = self.advance()
    return Ok(JObj(map))
  }
  while true {
    self.skip_ws()
    let key = match self.parse_string() {
      Ok(k) => k
      Err(e) => return Err(e)
    }
    self.skip_ws()
    match self.advance() {
      Some(':') => ()
      _ =>
        return Err({
          line: self.line,
          col: self.col,
          message: "Expected ':' after JSON object key '\{key}'",
        })
    }
    let val = match self.parse_value() {
      Ok(v) => v
      Err(e) => return Err(e)
    }
    map[key] = val
    self.skip_ws()
    match self.peek() {
      Some(',') => {
        let _ = self.advance()
      }
      Some('}') => {
        let _ = self.advance()
        return Ok(JObj(map))
      }
      _ =>
        return Err({
          line: self.line,
          col: self.col,
          message: "Expected ',' or '}' in JSON object",
        })
    }
  }
  Ok(JObj(map))
}

///|
/// Parse a JSON document into a `JsonVal` AST with 1-based line/column diagnostics.
pub fn parse_json(input : String) -> Result[JsonVal, ParseError] {
  let sc = JsonScanner::new(input)
  let val = match sc.parse_value() {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  sc.skip_ws()
  if !sc.eof() {
    return Err({
      line: sc.line,
      col: sc.col,
      message: "Unexpected trailing tokens after JSON value",
    })
  }
  Ok(val)
}

///|
fn json_get_str(obj : Map[String, JsonVal], key : String) -> String {
  match obj.get(key) {
    Some(JStr(s)) => s
    _ => ""
  }
}

///|
fn parse_ms_num(raw : String) -> Int32 {
  let s = trim_ascii(raw)
  let mut acc = 0
  for ch in s {
    if ch == '.' {
      break
    } else if ch >= '0' && ch <= '9' {
      acc = acc * 10 + (ch.to_int() - '0'.to_int())
    }
  }
  acc
}

///|
fn json_get_int_ms(obj : Map[String, JsonVal], key : String) -> Int32 {
  match obj.get(key) {
    Some(JNum(n)) => parse_ms_num(n)
    Some(JStr(s)) => parse_ms_num(s)
    _ => 0
  }
}

///|
/// Parse a CTRF (Common Test Report Format) JSON document into a normalized `TestReport`.
pub fn parse_ctrf(input : String) -> Result[TestReport, ParseError] {
  let root = match parse_json(input) {
    Ok(v) => v
    Err(e) => return Err(e)
  }
  let root_obj = match root {
    JObj(m) => m
    _ =>
      return Err({
        line: 1,
        col: 1,
        message: "CTRF root must be a JSON object",
      })
  }
  let results_obj = match root_obj.get("results") {
    Some(JObj(m)) => m
    _ =>
      return Err({
        line: 1,
        col: 1,
        message: "CTRF document missing 'results' object",
      })
  }
  let tests_arr = match results_obj.get("tests") {
    Some(JArr(arr)) => arr
    _ =>
      return Err({
        line: 1,
        col: 1,
        message: "CTRF 'results' missing 'tests' array",
      })
  }

  let cases : Array[TestCase] = []
  for item in tests_arr {
    match item {
      JObj(t) => {
        let name = json_get_str(t, "name")
        let suite = json_get_str(t, "suite")
        let file_path = json_get_str(t, "filePath")
        let status_raw = to_lower_ascii(json_get_str(t, "status"))
        let duration_ms = json_get_int_ms(t, "duration")
        let msg = json_get_str(t, "message")
        let trace = json_get_str(t, "trace")
        let detail = if msg.length() > 0 { msg } else { trace }
        let status : CaseStatus = if status_raw == "passed" {
          Passed
        } else if status_raw == "failed" {
          Failed(if detail.length() > 0 { detail } else { "failed" })
        } else if status_raw == "skipped" || status_raw == "pending" {
          Skipped(if detail.length() > 0 { detail } else { status_raw })
        } else {
          Errored(if detail.length() > 0 { detail } else { status_raw })
        }
        cases.push({
          suite: if suite.length() > 0 {
            suite
          } else {
            "ctrf"
          },
          classname: file_path,
          name,
          time_ms: duration_ms,
          status,
        })
      }
      _ =>
        return Err({
          line: 1,
          col: 1,
          message: "CTRF test entry must be a JSON object",
        })
    }
  }
  Ok({ format: "ctrf", cases, })
}
