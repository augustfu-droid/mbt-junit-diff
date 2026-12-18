///|
/// Enterprise CI exporters:
/// - SARIF 2.1.0 JSON for GitHub Code Scanning / Security tab
/// - GitHub Actions workflow inline annotations (`::error` / `::warning`)
/// - Zero-dependency self-contained HTML + inline SVG dashboard report
fn escape_html(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    if ch == '&' {
      sb.write_string("&amp;")
    } else if ch == '<' {
      sb.write_string("&lt;")
    } else if ch == '>' {
      sb.write_string("&gt;")
    } else if ch == '"' {
      sb.write_string("&quot;")
    } else if ch == '\'' {
      sb.write_string("&#39;")
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
fn escape_gha_msg(s : String) -> String {
  let sb = StringBuilder()
  for ch in s {
    if ch == '%' {
      sb.write_string("%25")
    } else if ch == '\r' {
      sb.write_string("%0D")
    } else if ch == '\n' {
      sb.write_string("%0A")
    } else {
      sb.write_char(ch)
    }
  }
  sb.to_string()
}

///|
/// Render regressions and failure clusters as a valid SARIF 2.1.0 JSON document.
pub fn render_sarif(
  diff : DiffReport,
  clusters : Array[FailureCluster],
) -> String {
  let key_to_fp : Map[String, String] = Map([])
  for cl in clusters {
    for k in cl.test_keys {
      key_to_fp[k] = cl.fingerprint
    }
  }

  let sb = StringBuilder()
  sb.write_string("{")
  sb.write_string(
    "\"$schema\":\"https://json.schemastore.org/sarif-2.1.0.json\",",
  )
  sb.write_string("\"version\":\"2.1.0\",")
  sb.write_string("\"runs\":[{")
  sb.write_string(
    "\"tool\":{\"driver\":{\"name\":\"mbt-junit-diff\",\"version\":\"0.2.0\",\"rules\":[",
  )
  sb.write_string(
    "{\"id\":\"MJD001\",\"name\":\"NewTestFailure\",\"shortDescription\":{\"text\":\"Newly introduced test failure\"}},",
  )
  sb.write_string(
    "{\"id\":\"MJD002\",\"name\":\"ExistingTestFailure\",\"shortDescription\":{\"text\":\"Pre-existing test failure\"}},",
  )
  sb.write_string(
    "{\"id\":\"MJD003\",\"name\":\"LatencySlowdown\",\"shortDescription\":{\"text\":\"Test latency slowdown regression\"}}",
  )
  sb.write_string("]}},\"results\":[")

  let mut emitted = 0
  for e in diff.entries {
    let rule_and_level : (String, String)? = match e.kind {
      NewFailure => Some(("MJD001", "error"))
      ExistingFailure => Some(("MJD002", "warning"))
      Slowdown => Some(("MJD003", "warning"))
      _ => None
    }
    match rule_and_level {
      Some((rule_id, level)) => {
        if emitted > 0 {
          sb.write_char(',')
        }
        emitted += 1
        let msg = escape_json_string(
          if e.detail.length() > 0 {
            "\{e.key}: \{e.detail}"
          } else {
            e.key
          },
        )
        let fp = match key_to_fp.get(e.key) {
          Some(f) => f
          None => fnv1a_hex(e.key)
        }
        sb.write_string("{\"ruleId\":\"\{rule_id}\",\"level\":\"\{level}\",")
        sb.write_string("\"message\":{\"text\":\"\{msg}\"},")
        sb.write_string(
          "\"partialFingerprints\":{\"mbtJunitDiffHash/v1\":\"\{fp}\"}}",
        )
      }
      None => ()
    }
  }

  sb.write_string("]}]}")
  sb.to_string()
}

///|
/// Render GitHub Actions inline workflow commands (`::error` / `::warning`).
pub fn render_github_annotations(
  diff : DiffReport,
  verdict : GateVerdict,
) -> String {
  let sb = StringBuilder()
  for e in diff.entries {
    match e.kind {
      NewFailure => {
        let msg = escape_gha_msg("\{e.key} - \{e.detail}")
        sb.write_string("::error title=New Test Failure::\{msg}\n")
      }
      Slowdown => {
        let msg = escape_gha_msg("\{e.key} - \{e.detail}")
        sb.write_string("::warning title=Test Slowdown::\{msg}\n")
      }
      Removed => {
        let msg = escape_gha_msg("\{e.key} removed from current suite")
        sb.write_string("::warning title=Test Removed::\{msg}\n")
      }
      _ => ()
    }
  }
  for r in verdict.reasons {
    let msg = escape_gha_msg(r)
    sb.write_string("::error title=CI Quality Gate Violation::\{msg}\n")
  }
  sb.to_string()
}

///|
fn render_svg_bar(
  label : String,
  count : Int32,
  max_count : Int32,
  y : Int32,
  color : String,
) -> String {
  let bar_max = 260
  let width = if max_count > 0 { count * bar_max / max_count } else { 0 }
  let w = if count > 0 && width < 4 { 4 } else { width }
  let y_text = y + 14
  "<text x=\"0\" y=\"\{y_text}\" fill=\"#cbd5e1\" font-size=\"12\">\{label}</text>" +
  "<rect x=\"130\" y=\"\{y}\" width=\"\{w}\" height=\"18\" rx=\"4\" fill=\"\{color}\"/>" +
  "<text x=\"\{138 + w}\" y=\"\{y_text}\" fill=\"#f8fafc\" font-size=\"12\">\{count}</text>"
}

///|
/// Render a zero-dependency self-contained HTML dashboard with inline SVG bar chart,
/// root-cause failure clusters, flaky tests, and latency percentile stats.
pub fn render_html_report(
  diff : DiffReport,
  verdict : GateVerdict,
  flaky : Array[FlakyEntry],
  clusters : Array[FailureCluster],
  stats : Array[LatencyStat],
) -> String {
  let sb = StringBuilder()
  let status_text = if verdict.passed { "PASS" } else { "FAIL" }
  let status_color = if verdict.passed { "#10b981" } else { "#ef4444" }

  let c = diff.counts
  let mut max_c = 1
  for
    v in [
      c.new_failures,
      c.existing_failures,
      c.fixed,
      c.slowdowns,
      c.added_passed,
      c.unchanged_passed,
    ] {
    if v > max_c {
      max_c = v
    }
  }

  sb.write_string(
    "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\">",
  )
  sb.write_string("<title>mbt-junit-diff CI Report</title>")
  sb.write_string(
    "<style>body{font-family:system-ui,sans-serif;background:#0f172a;color:#e2e8f0;margin:24px;line-height:1.5}h1,h2{color:#f8fafc}.badge{display:inline-block;padding:4px 10px;border-radius:6px;font-weight:700;color:#fff;background:\{status_color}}table{border-collapse:collapse;width:100%;margin:12px 0 24px}th,td{border:1px solid #334155;padding:8px 10px;text-align:left}th{background:#1e293b}code{background:#1e293b;padding:2px 6px;border-radius:4px}</style>",
  )
  sb.write_string("</head><body>")
  sb.write_string(
    "<h1>mbt-junit-diff CI Intelligence Report <span class=\"badge\">\{status_text}</span></h1>",
  )
  sb.write_string(
    "<p>Baseline: <code>\{diff.baseline_total}</code> | Current: <code>\{diff.current_total}</code> | Exit code: <code>\{verdict.exit_code}</code></p>",
  )

  sb.write_string("<h2>Diff Distribution</h2>")
  sb.write_string(
    "<svg width=\"440\" height=\"168\" role=\"img\" aria-label=\"Diff counts chart\">",
  )
  sb.write_string(
    render_svg_bar("New Failures", c.new_failures, max_c, 4, "#ef4444"),
  )
  sb.write_string(
    render_svg_bar("Existing Fails", c.existing_failures, max_c, 30, "#f97316"),
  )
  sb.write_string(render_svg_bar("Fixed", c.fixed, max_c, 56, "#10b981"))
  sb.write_string(
    render_svg_bar("Slowdowns", c.slowdowns, max_c, 82, "#eab308"),
  )
  sb.write_string(
    render_svg_bar("Added Passed", c.added_passed, max_c, 108, "#38bdf8"),
  )
  sb.write_string(
    render_svg_bar("Unchanged", c.unchanged_passed, max_c, 134, "#64748b"),
  )
  sb.write_string("</svg>")

  if clusters.length() > 0 {
    sb.write_string("<h2>Root-Cause Failure Clusters</h2>")
    sb.write_string(
      "<table><tr><th>Fingerprint</th><th>Count</th><th>Normalized Signature</th><th>Sample</th></tr>",
    )
    for cl in clusters {
      sb.write_string(
        "<tr><td><code>\{escape_html(cl.fingerprint)}</code></td><td>\{cl.count}</td><td><code>\{escape_html(cl.signature)}</code></td><td>\{escape_html(cl.sample_detail)}</td></tr>",
      )
    }
    sb.write_string("</table>")
  }

  if flaky.length() > 0 {
    sb.write_string("<h2>Flaky Tests</h2>")
    sb.write_string(
      "<table><tr><th>Test</th><th>Runs</th><th>Passes</th><th>Failures</th><th>Flake Rate</th></tr>",
    )
    for f in flaky {
      sb.write_string(
        "<tr><td><code>\{escape_html(f.key)}</code></td><td>\{f.runs}</td><td>\{f.passes}</td><td>\{f.failures}</td><td>\{f.flake_rate_pct}%</td></tr>",
      )
    }
    sb.write_string("</table>")
  }

  if stats.length() > 0 {
    sb.write_string("<h2>Latency Percentiles (ms)</h2>")
    sb.write_string(
      "<table><tr><th>Test</th><th>Samples</th><th>P50</th><th>P90</th><th>P95</th><th>P99</th><th>IQR Upper</th></tr>",
    )
    for st in stats {
      sb.write_string(
        "<tr><td><code>\{escape_html(st.key)}</code></td><td>\{st.samples}</td><td>\{st.p50_ms}</td><td>\{st.p90_ms}</td><td>\{st.p95_ms}</td><td>\{st.p99_ms}</td><td>\{st.iqr_upper_ms}</td></tr>",
      )
    }
    sb.write_string("</table>")
  }

  sb.write_string("</body></html>")
  sb.to_string()
}
