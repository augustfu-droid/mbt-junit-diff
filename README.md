# mbt-junit-diff

Zero-dependency **MoonBit** library and runnable CLI for parsing **JUnit XML** and **TAP v13** test reports, computing deterministic baseline-vs-current regression diffs and flaky rates, and enforcing CI quality gates with Markdown/JSON reporting.

纯 **MoonBit** 零依赖实现的 **JUnit XML / TAP v13** 测试报告解析、基线回归 Diff、抖动（Flaky）统计与 CI 质量门禁库及可运行演示 CLI（2026 MoonBit 十二月线上开源黑客松参赛项目）。

## Quick Start / 快速开始

```bash
moon check --deny-warn
moon test
moon run cmd/main
```

## Architecture / 模块规划

- `model.mbt` — Core immutable ADTs (`CaseStatus`, `TestCase`, `TestReport`, `ParseError`, `DiffReport`, `GatePolicy`, `GateVerdict`)
- `junit.mbt` — Zero-dependency JUnit XML parser with line/col diagnostics (`#1`)
- `tap.mbt` — TAP v13 stream parser with SKIP/TODO/YAML/Bail-out support (`#2`)
- `diff.mbt` — Baseline regression diff (`NewFailure`, `Fixed`, `StillFailing`, `Added`, `Removed`, `Slowdown`) & multi-run flaky statistics (`#3`)
- `gate.mbt` & `report.mbt` — Deterministic CI quality gate + Markdown PR summary & JSON output (`#4`)
- `cmd/main/main.mbt` — Runnable end-to-end demo CLI (`#4`)

## License

Apache-2.0
