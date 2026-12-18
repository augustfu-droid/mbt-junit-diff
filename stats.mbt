///|
/// Statistical latency regression engine:
/// P50/P90/P95/P99 percentiles, mean, Tukey IQR upper fence, and anomaly detection.
#derive(Debug, Eq)
pub(all) struct LatencyStat {
  key : String
  samples : Int32
  min_ms : Int32
  p50_ms : Int32
  p90_ms : Int32
  p95_ms : Int32
  p99_ms : Int32
  max_ms : Int32
  mean_ms : Int32
  iqr_upper_ms : Int32
}

///|
#derive(Debug, Eq)
pub(all) struct LatencyAnomaly {
  key : String
  current_ms : Int32
  p50_ms : Int32
  p95_ms : Int32
  iqr_upper_ms : Int32
  ratio_pct : Int32
  reason : String
}

///|
fn percentile_sorted(sorted : Array[Int32], pct : Int32) -> Int32 {
  let n = sorted.length()
  if n == 0 {
    return 0
  }
  if n == 1 {
    return sorted[0]
  }
  // Nearest-rank ceiling index: ceil(pct/100 * n) - 1, clamped to [0, n-1]
  let raw_idx = (pct * n + 99) / 100 - 1
  let idx = if raw_idx < 0 { 0 } else if raw_idx >= n { n - 1 } else { raw_idx }
  sorted[idx]
}

///|
/// Compute per-test latency distribution statistics across multiple historical runs.
/// Only non-skipped runs with non-negative `time_ms` are included.
pub fn compute_latency_stats(history : Array[TestReport]) -> Array[LatencyStat] {
  let series : Map[String, Array[Int32]] = Map([])
  let keys : Array[String] = []

  for report in history {
    for c in report.cases {
      if c.is_skipped() {
        continue
      }
      let k = c.key()
      match series.get(k) {
        Some(arr) => arr.push(c.time_ms)
        None => {
          series[k] = [c.time_ms]
          keys.push(k)
        }
      }
    }
  }
  keys.sort_by(fn(a, b) { lexical_compare(a, b) })

  let out : Array[LatencyStat] = []
  for k in keys {
    match series.get(k) {
      Some(vals) => {
        vals.sort_by(fn(a, b) { a - b })
        let n = vals.length()
        let mut sum = 0
        for v in vals {
          sum += v
        }
        let q1 = percentile_sorted(vals, 25)
        let q3 = percentile_sorted(vals, 75)
        let iqr = q3 - q1
        // Tukey upper fence: Q3 + 1.5 * IQR
        let iqr_upper = q3 + iqr * 3 / 2
        out.push({
          key: k,
          samples: n,
          min_ms: vals[0],
          p50_ms: percentile_sorted(vals, 50),
          p90_ms: percentile_sorted(vals, 90),
          p95_ms: percentile_sorted(vals, 95),
          p99_ms: percentile_sorted(vals, 99),
          max_ms: vals[n - 1],
          mean_ms: sum / n,
          iqr_upper_ms: iqr_upper,
        })
      }
      None => ()
    }
  }
  out
}

///|
/// Detect statistically significant latency regressions in `current` compared against
/// multi-run `history`. Flags passing tests whose `current_ms` exceeds both `p95_ms`
/// and `iqr_upper_ms` by at least `min_delta_ms`, sorted by `ratio_pct` desc then `key` asc.
pub fn detect_latency_anomalies(
  history : Array[TestReport],
  current : TestReport,
  min_delta_ms : Int32,
) -> Array[LatencyAnomaly] {
  let stats = compute_latency_stats(history)
  let stat_map : Map[String, LatencyStat] = Map([])
  for s in stats {
    stat_map[s.key] = s
  }

  let anomalies : Array[LatencyAnomaly] = []
  for c in current.cases {
    if c.is_failure() || c.is_skipped() {
      continue
    }
    let k = c.key()
    match stat_map.get(k) {
      Some(st) => {
        let fence = if st.p95_ms > st.iqr_upper_ms {
          st.p95_ms
        } else {
          st.iqr_upper_ms
        }
        let delta = c.time_ms - fence
        if delta >= min_delta_ms {
          let denom = if st.p50_ms > 0 { st.p50_ms } else { 1 }
          let ratio_pct = c.time_ms * 100 / denom
          anomalies.push({
            key: k,
            current_ms: c.time_ms,
            p50_ms: st.p50_ms,
            p95_ms: st.p95_ms,
            iqr_upper_ms: st.iqr_upper_ms,
            ratio_pct,
            reason: "\{c.time_ms}ms exceeds p95=\{st.p95_ms}ms and iqr_upper=\{st.iqr_upper_ms}ms (+\{delta}ms)",
          })
        }
      }
      None => ()
    }
  }
  anomalies.sort_by(fn(a, b) {
    if a.ratio_pct != b.ratio_pct {
      b.ratio_pct - a.ratio_pct
    } else {
      lexical_compare(a.key, b.key)
    }
  })
  anomalies
}
