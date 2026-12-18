# mbt-junit-diff (`v0.2.0`)

Zero-dependency MoonBit **CI Test Intelligence Engine** & runnable CLI: multi-format test report ingestion (**JUnit XML, TAP v13, CTRF JSON, `go test -json` NDJSON**), baseline-vs-current regression diffing, **FNV-1a + Jaccard root-cause failure clustering**, **P50/P90/P95/P99 & Tukey IQR latency anomaly detection**, **time-bounded quarantine waivers**, and **SARIF 2.1.0 / GitHub Actions annotations / self-contained HTML+SVG / PR Markdown / JSON** exporters — verified on both **Wasm** and **JS** backends.

纯 MoonBit 零外部依赖实现的 **CI 测试智能分析与质量门禁引擎**（支持 Wasm / JS 多后端）：统一解析 JUnit XML、TAP v13、CTRF JSON 与 `go test -json` 事件流，提供基线回归 Diff、失败堆栈规范化与 FNV-1a/Jaccard 根因聚类、P50–P99 / Tukey IQR 耗时异常检测、带到期强约束的 Glob 豁免规则（Quarantine Waivers），以及 SARIF 2.1.0 / GitHub Actions 注解 / 自包含 HTML+SVG 仪表盘 / PR Markdown 报告输出。

---

## Architecture / 模块架构（12 Core Modules, 0 External Deps）

```
mbt-junit-diff/
├── model.mbt          # Strongly-typed ADTs (CaseStatus, TestReport, DiffKind, GatePolicy, GateVerdict, ParseError)
├── junit.mbt          # Zero-dep JUnit XML parser (entities, CDATA, comments, nested <testsuites>, line/col errors)
├── tap.mbt            # Zero-dep TAP v13 parser (plan 1..N, SKIP/TODO, YAMLish blocks, Bail out!)
├── json_ctrf.mbt      # Zero-dep recursive-descent JSON parser + CTRF (Common Test Report Format) ingestion
├── gotest.mbt         # Stateful `go test -json` NDJSON event stream parser + `parse_auto` format router
├── diff.mbt           # Baseline-vs-current regression diffing (8 DiffKinds) + multi-run `flaky_summary`
├── triage.mbt         # Stack-trace normalizer (UUID/hex/nums), FNV-1a 32-bit fingerprinting, Jaccard >=70% clustering
├── stats.mbt          # Multi-run P50/P90/P95/P99 latency percentiles, mean, Tukey IQR upper fence & anomaly detector
├── waiver.mbt         # Iterative `*`/`?` glob matcher, time-bounded quarantine waivers & expired-waiver gate enforcement
├── gate.mbt           # Deterministic CI quality gate evaluator (exit code 0 / 1)
├── report.mbt         # GitHub PR Markdown table & escaped JSON renderers
├── export.mbt         # SARIF 2.1.0 JSON, GitHub Actions `::error`/`::warning`, self-contained HTML + inline SVG chart
├── cmd/main/main.mbt  # End-to-end v0.2.0 demo CLI (`moon run cmd/main`)
├── examples/          # Sample JUnit XML, TAP v13, CTRF JSON, and `go test -json` fixtures
└── *_test.mbt         # 86+ blackbox unit, edge-case & property tests verified on both Wasm and JS
```

---

## Quickstart / 快速开始

```bash
# Type-check with warnings denied
moon check --deny-warn

# Run 86+ tests on WebAssembly target
moon test --target wasm

# Run 86+ tests on JavaScript target
moon test --target js

# Run the end-to-end v0.2.0 demo CLI
moon run cmd/main
```

---

## Library Usage / 核心 API

```moonbit
let base = @lib.parse_auto(baseline_input).unwrap()
let curr = @lib.parse_auto(current_input).unwrap()
let policy = @lib.GatePolicy::default()

let diff = @lib.diff_reports(base, curr, policy)
let waived = @lib.apply_waivers(diff, waiver_rules, "2026-12-18")
let verdict = @lib.evaluate_gate_with_waivers(waived, curr, policy, true)

let clusters = @lib.cluster_failures(curr)
let flaky = @lib.flaky_summary(history_runs)
let stats = @lib.compute_latency_stats(history_runs)
let anomalies = @lib.detect_latency_anomalies(history_runs, curr, 25)

let md = @lib.render_markdown(waived.effective_diff, verdict, flaky)
let sarif = @lib.render_sarif(waived.effective_diff, clusters)
let html = @lib.render_html_report(waived.effective_diff, verdict, flaky, clusters, stats)
```

---

## License

Licensed under the [Apache-2.0 License](LICENSE).
