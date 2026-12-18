///|
/// Deterministic Markdown (GitHub PR comment) and JSON report renderers.
fn diff_kind_label(kind : DiffKind) -> String {
  match kind {
    NewFailure => "new_failure"
    Fixed => "fixed"
    ExistingFailure => "existing_failure"
    NewSkipped => "new_skipped"
    AddedPassed => "added_passed"
    Removed => "removed"
    Slowdown => "slowdown"
    UnchangedPassed => "unchanged_passed"
  }
}

///|
fn escape_json_string(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    if ch == '"' {
      sb.write_string("\\\"")
    } else if ch == '\\' {
      sb.write_string("\\\\")
    } else if ch == '\n' {
      sb.write_string("\\n")
    } else if ch == '\r' {
      sb.write_string("\\r")
    } else if ch == '\t' {
      sb.write_string("\\t")
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
fn escape_md_cell(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    if ch == '|' {
      sb.write_string("\\|")
    } else if ch == '\n' || ch == '\r' {
      sb.write_char(' ')
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
/// Render a GitHub PR-friendly Markdown summary of diff, gate verdict, and flaky tests.
pub fn render_markdown(
  diff : DiffReport,
  verdict : GateVerdict,
  flaky : Array[FlakyEntry],
) -> String {
  let sb = StringBuilder()
  let status_badge = if verdict.passed { "PASS" } else { "FAIL" }
  sb.write_string("## mbt-junit-diff CI Gate: \{status_badge}\n\n")
  sb.write_string(
    "- Baseline cases: `\{diff.baseline_total}` | Current cases: `\{diff.current_total}` | Exit code: `\{verdict.exit_code}`\n\n",
  )

  sb.write_string("| Metric | Count |\n")
  sb.write_string("| --- | ---: |\n")
  sb.write_string("| New Failures | \{diff.counts.new_failures} |\n")
  sb.write_string("| Existing Failures | \{diff.counts.existing_failures} |\n")
  sb.write_string("| Fixed | \{diff.counts.fixed} |\n")
  sb.write_string("| Slowdowns | \{diff.counts.slowdowns} |\n")
  sb.write_string("| New Skipped | \{diff.counts.new_skipped} |\n")
  sb.write_string("| Added Passed | \{diff.counts.added_passed} |\n")
  sb.write_string("| Removed | \{diff.counts.removed} |\n")
  sb.write_string("| Unchanged Passed | \{diff.counts.unchanged_passed} |\n")

  if verdict.reasons.length() > 0 {
    sb.write_string("\n### Gate Violations\n")
    for r in verdict.reasons {
      sb.write_string("- \{r}\n")
    }
  }

  let notable : Array[DiffEntry] = []
  for e in diff.entries {
    match e.kind {
      UnchangedPassed => ()
      _ => notable.push(e)
    }
  }
  if notable.length() > 0 {
    sb.write_string("\n### Notable Changes\n")
    sb.write_string("| Kind | Test | Baseline (ms) | Current (ms) | Detail |\n")
    sb.write_string("| --- | --- | ---: | ---: | --- |\n")
    for e in notable {
      let label = diff_kind_label(e.kind)
      let key_cell = escape_md_cell(e.key)
      let detail_cell = escape_md_cell(e.detail)
      sb.write_string(
        "| `\{label}` | `\{key_cell}` | \{e.baseline_ms} | \{e.current_ms} | \{detail_cell} |\n",
      )
    }
  }

  if flaky.length() > 0 {
    sb.write_string("\n### Flaky Tests\n")
    sb.write_string("| Test | Runs | Passes | Failures | Flake Rate |\n")
    sb.write_string("| --- | ---: | ---: | ---: | ---: |\n")
    for f in flaky {
      let key_cell = escape_md_cell(f.key)
      sb.write_string(
        "| `\{key_cell}` | \{f.runs} | \{f.passes} | \{f.failures} | \{f.flake_rate_pct}% |\n",
      )
    }
  }

  sb.to_string()
}

///|
/// Render a deterministic JSON payload for CI pipelines and downstream tooling.
pub fn render_json(
  diff : DiffReport,
  verdict : GateVerdict,
  flaky : Array[FlakyEntry],
) -> String {
  let sb = StringBuilder()
  sb.write_string("{")
  sb.write_string("\"passed\":")
  sb.write_string(if verdict.passed { "true" } else { "false" })
  sb.write_string(",\"exit_code\":\{verdict.exit_code}")
  sb.write_string(",\"baseline_total\":\{diff.baseline_total}")
  sb.write_string(",\"current_total\":\{diff.current_total}")
  sb.write_string(",\"counts\":{")
  sb.write_string("\"new_failures\":\{diff.counts.new_failures},")
  sb.write_string("\"fixed\":\{diff.counts.fixed},")
  sb.write_string("\"existing_failures\":\{diff.counts.existing_failures},")
  sb.write_string("\"new_skipped\":\{diff.counts.new_skipped},")
  sb.write_string("\"added_passed\":\{diff.counts.added_passed},")
  sb.write_string("\"removed\":\{diff.counts.removed},")
  sb.write_string("\"slowdowns\":\{diff.counts.slowdowns},")
  sb.write_string("\"unchanged_passed\":\{diff.counts.unchanged_passed}")
  sb.write_string("}")

  sb.write_string(",\"reasons\":[")
  let mut i = 0
  while i < verdict.reasons.length() {
    if i > 0 {
      sb.write_char(',')
    }
    let esc = escape_json_string(verdict.reasons[i])
    sb.write_string("\"\{esc}\"")
    i += 1
  }
  sb.write_string("]")

  sb.write_string(",\"entries\":[")
  let mut j = 0
  while j < diff.entries.length() {
    if j > 0 {
      sb.write_char(',')
    }
    let e = diff.entries[j]
    let k_esc = escape_json_string(e.key)
    let kind_s = diff_kind_label(e.kind)
    let d_esc = escape_json_string(e.detail)
    sb.write_string(
      "{\"key\":\"\{k_esc}\",\"kind\":\"\{kind_s}\",\"baseline_ms\":\{e.baseline_ms},\"current_ms\":\{e.current_ms},\"detail\":\"\{d_esc}\"}",
    )
    j += 1
  }
  sb.write_string("]")

  sb.write_string(",\"flaky\":[")
  let mut f_idx = 0
  while f_idx < flaky.length() {
    if f_idx > 0 {
      sb.write_char(',')
    }
    let f = flaky[f_idx]
    let k_esc = escape_json_string(f.key)
    sb.write_string(
      "{\"key\":\"\{k_esc}\",\"runs\":\{f.runs},\"passes\":\{f.passes},\"failures\":\{f.failures},\"skipped\":\{f.skipped},\"flake_rate_pct\":\{f.flake_rate_pct}}",
    )
    f_idx += 1
  }
  sb.write_string("]}")
  sb.to_string()
}
