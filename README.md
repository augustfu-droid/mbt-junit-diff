# mbt-junit-diff

Zero-dependency MoonBit library & runnable CLI for **JUnit XML / TAP v13 test report parsing, baseline-vs-current regression diffing, multi-run flaky test detection, and deterministic CI quality gates**.

纯 MoonBit 零外部依赖实现的 **JUnit XML / TAP v13 测试报告解析、基线回归 Diff、多次运行抖动（Flaky）统计与 CI 质量门禁库**，面向 Wasm / JS / Native 多端 CI 流水线。

---

## Why `mbt-junit-diff`? / 解决什么痛点？

In multi-language CI pipelines, raw test logs make it hard to answer four critical questions on a Pull Request:
1. **New Failures vs. Existing Failures**: Did this PR introduce a new regression, or was the test already failing on `main`?
2. **Fixes & Coverage Drops**: Which previously failing tests were fixed, and were any tests silently removed or skipped?
3. **Performance Regressions**: Which passing tests slowed down significantly (both relative `%` and absolute `ms` thresholds)?
4. **Flaky Tests**: Across repeated CI runs, which tests flip between pass and fail?

`mbt-junit-diff` answers all four in **pure MoonBit with zero external dependencies**, outputting GitHub PR-ready **Markdown**, machine-readable **JSON**, and deterministic **CI exit codes** (`0` pass / `1` gate violation).

---

## Architecture / 模块架构

```
mbt-junit-diff/
├── model.mbt                # Strongly-typed ADTs: CaseStatus, TestCase, TestReport, ParseError, DiffKind, DiffReport, FlakyEntry, GatePolicy, GateVerdict
├── junit.mbt                # Deterministic zero-dep JUnit XML parser (entities, CDATA, comments, nested <testsuites>, line/col errors)
├── tap.mbt                  # Deterministic zero-dep TAP v13 parser (plan 1..N, SKIP/TODO, YAMLish blocks, Bail out!)
├── diff.mbt                 # Baseline vs. current regression diffing + multi-run flaky_summary
├── gate.mbt                 # Configurable CI quality gate evaluator (exit code 0 / 1 + reasons)
├── report.mbt               # GitHub PR Markdown table renderer + escaped JSON renderer
├── cmd/main/main.mbt        # End-to-end runnable demo CLI (`moon run cmd/main`)
├── examples/                # Sample JUnit XML & TAP v13 fixtures
└── *_test.mbt               # 40+ blackbox unit & integration tests
```

---

## Quickstart / 快速开始

Requires [MoonBit CLI](https://www.moonbitlang.com/) (`moon`).

```bash
# 1. Type-check with warnings denied
moon check --deny-warn

# 2. Run the full test suite
moon test

# 3. Run the end-to-end demo CLI (prints Markdown PR report + JSON)
moon run cmd/main
```

---

## Library Usage / 核心 API 示例

```moonbit
let base = @lib.parse_junit(baseline_xml).unwrap()
let curr = @lib.parse_junit(current_xml).unwrap()
let policy = @lib.GatePolicy::default()

let diff = @lib.diff_reports(base, curr, policy)
let verdict = @lib.evaluate_gate(diff, curr, policy)
let flaky = @lib.flaky_summary([tap_run_1, tap_run_2, tap_run_3])

println(@lib.render_markdown(diff, verdict, flaky))
println(@lib.render_json(diff, verdict, flaky))
```

### Sample Markdown Output / 输出示例

```markdown
## mbt-junit-diff CI Gate: FAIL

- Baseline cases: `4` | Current cases: `5` | Exit code: `1`

| Metric | Count |
| --- | ---: |
| New Failures | 1 |
| Existing Failures | 0 |
| Fixed | 1 |
| Slowdowns | 1 |
| New Skipped | 0 |
| Added Passed | 1 |
| Removed | 0 |
| Unchanged Passed | 1 |
```

---

## License

Licensed under the [Apache-2.0 License](LICENSE).
