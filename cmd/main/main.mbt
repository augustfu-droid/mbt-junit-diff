///|
/// End-to-end v0.2.0 CI Intelligence Engine demo CLI for mbt-junit-diff.
/// Run with `moon run cmd/main` from the repository root.
fn main {
  let baseline_xml =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<testsuites>
    #|  <testsuite name="checkout" tests="5">
    #|    <testcase classname="checkout.Cart" name="adds_item" time="0.012"/>
    #|    <testcase classname="checkout.Cart" name="applies_coupon" time="0.025"/>
    #|    <testcase classname="checkout.Pay" name="rejects_expired_card" time="0.040"/>
    #|    <testcase classname="checkout.Pay" name="charges_webhook" time="0.035"/>
    #|    <testcase classname="checkout.Pay" name="handles_retry" time="0.030">
    #|      <failure message="timeout waiting for gateway"/>
    #|    </testcase>
    #|  </testsuite>
    #|</testsuites>

  let current_xml =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<testsuites>
    #|  <testsuite name="checkout" tests="6">
    #|    <testcase classname="checkout.Cart" name="adds_item" time="0.014"/>
    #|    <testcase classname="checkout.Cart" name="applies_coupon" time="0.095"/>
    #|    <testcase classname="checkout.Pay" name="rejects_expired_card" time="0.045">
    #|      <failure message="DB timeout on host 10.0.0.1 req 550e8400-e29b-41d4-a716-446655440001"/>
    #|    </testcase>
    #|    <testcase classname="checkout.Pay" name="charges_webhook" time="0.041">
    #|      <failure message="DB timeout on host 10.0.0.2 req 550e8400-e29b-41d4-a716-446655440099"/>
    #|    </testcase>
    #|    <testcase classname="checkout.Pay" name="handles_retry" time="0.028"/>
    #|    <testcase classname="checkout.Tax" name="computes_vat" time="0.010"/>
    #|  </testsuite>
    #|</testsuites>

  let ctrf_sample =
    #|{"results":{"tests":[{"name":"renders_cart","suite":"ui","status":"passed","duration":18}]}}

  let gotest_sample =
    #|{"Action":"run","Package":"svc/ledger","Test":"TestReconcile"}
    #|{"Action":"pass","Package":"svc/ledger","Test":"TestReconcile","Elapsed":0.022}

  let tap_run_1 =
    #|TAP version 13
    #|1..2
    #|ok 1 - auth token refresh
    #|not ok 2 - webhook delivery retry
    #|  ---
    #|  message: "transient 503"
    #|  duration_ms: 140
    #|  ...

  let tap_run_2 =
    #|TAP version 13
    #|1..2
    #|ok 1 - auth token refresh
    #|ok 2 - webhook delivery retry

  match
    (
      @lib.parse_auto(baseline_xml),
      @lib.parse_auto(current_xml),
      @lib.parse_auto(ctrf_sample),
      @lib.parse_auto(gotest_sample),
      @lib.parse_auto(tap_run_1),
      @lib.parse_auto(tap_run_2),
    ) {
    (Ok(base), Ok(curr), Ok(ctrf), Ok(go_r), Ok(t1), Ok(t2)) => {
      let policy = @lib.GatePolicy::default()
      let raw_diff = @lib.diff_reports(base, curr, policy)
      let waivers : Array[@lib.WaiverRule] = [
        {
          pattern: "checkout.Pay::charges_*",
          owner: "@payments-qa",
          reason: "TRACK-204 sandbox timeout",
          expires_date: "2027-01-15",
        },
      ]
      let waived = @lib.apply_waivers(raw_diff, waivers, "2026-12-18")
      let verdict = @lib.evaluate_gate_with_waivers(waived, curr, policy, true)
      let clusters = @lib.cluster_failures(curr)
      let flaky = @lib.flaky_summary([t1, t2])
      let stats = @lib.compute_latency_stats([base, base, base, curr])
      let anomalies = @lib.detect_latency_anomalies(
        [base, base, base],
        curr,
        25,
      )
      let sarif = @lib.render_sarif(waived.effective_diff, clusters)
      let html = @lib.render_html_report(
        waived.effective_diff,
        verdict,
        flaky,
        clusters,
        stats,
      )

      println(
        "mbt-junit-diff v0.2.0 | formats parsed: junit, \{ctrf.format} (\{ctrf.cases.length()}), \{go_r.format} (\{go_r.cases.length()}), tap",
      )
      println(
        "waived=\{waived.waived_keys.length()} | clusters=\{clusters.length()} | latency_anomalies=\{anomalies.length()} | sarif_bytes=\{sarif.length()} | html_bytes=\{html.length()}",
      )
      println("")
      println(@lib.render_markdown(waived.effective_diff, verdict, flaky))
      println("--- GITHUB ANNOTATIONS ---")
      println(@lib.render_github_annotations(waived.effective_diff, verdict))
    }
    _ => println("error: failed to parse v0.2.0 demo fixtures")
  }
}
