///|
/// Runnable entry point for mbt-junit-diff.
/// Run with `moon run cmd/main` from the repository root.
fn main {
  let sample : @lib.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "smoke",
        classname: "smoke.Core",
        name: "bootstrap_ready",
        time_ms: 5,
        status: Passed,
      },
    ],
  }
  let counts = sample.counts()
  println(
    "mbt-junit-diff bootstrap ready: total=\{counts.total}, passed=\{counts.passed}",
  )
}
