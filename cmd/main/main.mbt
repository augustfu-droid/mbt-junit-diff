///|
/// End-to-end runnable demo CLI for mbt-junit-diff.
/// Run with `moon run cmd/main` from the repository root.
fn main {
  let baseline_xml =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<testsuites>
    #|  <testsuite name="checkout" tests="4">
    #|    <testcase classname="checkout.Cart" name="adds_item" time="0.012"/>
    #|    <testcase classname="checkout.Cart" name="applies_coupon" time="0.025"/>
    #|    <testcase classname="checkout.Pay" name="rejects_expired_card" time="0.040"/>
    #|    <testcase classname="checkout.Pay" name="handles_retry" time="0.030">
    #|      <failure message="timeout waiting for gateway"/>
    #|    </testcase>
    #|  </testsuite>
    #|</testsuites>

  let current_xml =
    #|<?xml version="1.0" encoding="UTF-8"?>
    #|<testsuites>
    #|  <testsuite name="checkout" tests="5">
    #|    <testcase classname="checkout.Cart" name="adds_item" time="0.014"/>
    #|    <testcase classname="checkout.Cart" name="applies_coupon" time="0.095"/>
    #|    <testcase classname="checkout.Pay" name="rejects_expired_card" time="0.045">
    #|      <failure message="expected 402, got 500"/>
    #|    </testcase>
    #|    <testcase classname="checkout.Pay" name="handles_retry" time="0.028"/>
    #|    <testcase classname="checkout.Tax" name="computes_vat" time="0.010"/>
    #|  </testsuite>
    #|</testsuites>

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

  let tap_run_3 =
    #|TAP version 13
    #|1..2
    #|ok 1 - auth token refresh
    #|not ok 2 - webhook delivery retry

  match
    (
      @lib.parse_junit(baseline_xml),
      @lib.parse_junit(current_xml),
      @lib.parse_tap(tap_run_1),
      @lib.parse_tap(tap_run_2),
      @lib.parse_tap(tap_run_3),
    ) {
    (Ok(base), Ok(curr), Ok(t1), Ok(t2), Ok(t3)) => {
      let policy = @lib.GatePolicy::default()
      let diff = @lib.diff_reports(base, curr, policy)
      let verdict = @lib.evaluate_gate(diff, curr, policy)
      let flaky = @lib.flaky_summary([t1, t2, t3])
      println(@lib.render_markdown(diff, verdict, flaky))
      println("--- JSON ---")
      println(@lib.render_json(diff, verdict, flaky))
    }
    _ => println("error: failed to parse demo fixtures")
  }
}
