///|
fn mk_lat_report(times : Array[(String, Int32)]) -> @mbt-junit-diff.TestReport {
  let cases : Array[@mbt-junit-diff.TestCase] = []
  for pair in times {
    let (name, ms) = pair
    cases.push({
      suite: "perf",
      classname: "perf.Bench",
      name,
      time_ms: ms,
      status: Passed,
    })
  }
  { format: "junit", cases, }
}

///|
test "stats: computes exact percentiles mean and tukey iqr fence" {
  let history = [
    mk_lat_report([("query", 10)]),
    mk_lat_report([("query", 12)]),
    mk_lat_report([("query", 14)]),
    mk_lat_report([("query", 16)]),
    mk_lat_report([("query", 18)]),
    mk_lat_report([("query", 20)]),
    mk_lat_report([("query", 22)]),
    mk_lat_report([("query", 24)]),
  ]
  let stats = @mbt-junit-diff.compute_latency_stats(history)
  inspect(stats.length(), content="1")
  let st = stats[0]
  inspect(st.samples, content="8")
  inspect(st.min_ms, content="10")
  inspect(st.p50_ms, content="16")
  inspect(st.max_ms, content="24")
  inspect(st.mean_ms, content="17")
  assert_true(st.iqr_upper_ms >= st.p50_ms)
}

///|
test "stats: monotonic percentile invariant min <= p50 <= p90 <= p95 <= p99 <= max" {
  let history = [
    mk_lat_report([("op", 95)]),
    mk_lat_report([("op", 12)]),
    mk_lat_report([("op", 40)]),
    mk_lat_report([("op", 18)]),
    mk_lat_report([("op", 22)]),
    mk_lat_report([("op", 15)]),
    mk_lat_report([("op", 27)]),
    mk_lat_report([("op", 33)]),
    mk_lat_report([("op", 11)]),
    mk_lat_report([("op", 29)]),
  ]
  let st = @mbt-junit-diff.compute_latency_stats(history)[0]
  assert_true(st.min_ms <= st.p50_ms)
  assert_true(st.p50_ms <= st.p90_ms)
  assert_true(st.p90_ms <= st.p95_ms)
  assert_true(st.p95_ms <= st.p99_ms)
  assert_true(st.p99_ms <= st.max_ms)
}

///|
test "stats: single-sample test returns identical percentiles" {
  let st = @mbt-junit-diff.compute_latency_stats([mk_lat_report([("solo", 42)])])[0]
  inspect(st.min_ms, content="42")
  inspect(st.p50_ms, content="42")
  inspect(st.p99_ms, content="42")
  inspect(st.iqr_upper_ms, content="42")
}

///|
test "stats: ignores skipped tests in history" {
  let r1 : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "s",
        classname: "",
        name: "sk",
        time_ms: 0,
        status: Skipped("off"),
      },
    ],
  }
  inspect(@mbt-junit-diff.compute_latency_stats([r1]).length(), content="0")
}

///|
test "stats: detects significant latency anomaly and suppresses micro-noise" {
  let history = [
    mk_lat_report([("fast_op", 5), ("search", 20)]),
    mk_lat_report([("fast_op", 6), ("search", 22)]),
    mk_lat_report([("fast_op", 5), ("search", 24)]),
    mk_lat_report([("fast_op", 7), ("search", 21)]),
  ]
  // fast_op jumps +10ms (below min_delta_ms=25 -> suppressed), search jumps to 140ms -> flagged!
  let current = mk_lat_report([("fast_op", 17), ("search", 140)])
  let anomalies = @mbt-junit-diff.detect_latency_anomalies(history, current, 25)
  inspect(anomalies.length(), content="1")
  inspect(anomalies[0].key, content="perf.Bench::search")
  inspect(anomalies[0].current_ms, content="140")
  assert_true(anomalies[0].ratio_pct >= 600)
}

///|
test "stats: anomalies sorted by ratio_pct descending" {
  let history = [
    mk_lat_report([("a", 20), ("b", 20)]),
    mk_lat_report([("a", 20), ("b", 20)]),
    mk_lat_report([("a", 20), ("b", 20)]),
    mk_lat_report([("a", 20), ("b", 20)]),
  ]
  let current = mk_lat_report([("a", 80), ("b", 200)])
  let anomalies = @mbt-junit-diff.detect_latency_anomalies(history, current, 20)
  inspect(anomalies.length(), content="2")
  inspect(anomalies[0].key, content="perf.Bench::b")
  inspect(anomalies[1].key, content="perf.Bench::a")
}

///|
test "stats: failing tests in current run are excluded from latency anomalies" {
  let history = [mk_lat_report([("x", 10)]), mk_lat_report([("x", 10)])]
  let current : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "perf",
        classname: "perf.Bench",
        name: "x",
        time_ms: 999,
        status: Failed("timeout"),
      },
    ],
  }
  inspect(
    @mbt-junit-diff.detect_latency_anomalies(history, current, 10).length(),
    content="0",
  )
}
