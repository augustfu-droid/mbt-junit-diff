///|
/// Outcome status of a single test case.
#derive(Debug, Eq)
pub(all) enum CaseStatus {
  Passed
  Failed(String)
  Errored(String)
  Skipped(String)
}

///|
/// A normalized test case parsed from JUnit XML or TAP v13.
#derive(Debug, Eq)
pub(all) struct TestCase {
  suite : String
  classname : String
  name : String
  time_ms : Int32
  status : CaseStatus
}

///|
/// Unique deterministic key for matching a test case across runs.
pub fn TestCase::key(self : TestCase) -> String {
  if self.classname.length() > 0 {
    self.classname + "::" + self.name
  } else if self.suite.length() > 0 {
    self.suite + "::" + self.name
  } else {
    self.name
  }
}

///|
/// Returns true if this test case represents a failure or error.
pub fn TestCase::is_failure(self : TestCase) -> Bool {
  match self.status {
    Failed(_) | Errored(_) => true
    Passed | Skipped(_) => false
  }
}

///|
/// Returns true if this test case was skipped.
pub fn TestCase::is_skipped(self : TestCase) -> Bool {
  match self.status {
    Skipped(_) => true
    Passed | Failed(_) | Errored(_) => false
  }
}

///|
/// Extract diagnostic detail text from a case status.
pub fn CaseStatus::detail(self : CaseStatus) -> String {
  match self {
    Passed => ""
    Failed(msg) | Errored(msg) | Skipped(msg) => msg
  }
}

///|
/// A parsed test report containing all normalized test cases.
#derive(Debug, Eq)
pub(all) struct TestReport {
  format : String
  cases : Array[TestCase]
}

///|
/// Structured parser diagnostic with 1-based line and column numbers.
#derive(Debug, Eq)
pub(all) struct ParseError {
  line : Int32
  col : Int32
  message : String
}

///|
/// Summary counts for a test report.
#derive(Debug, Eq)
pub(all) struct ReportCounts {
  total : Int32
  passed : Int32
  failed : Int32
  errored : Int32
  skipped : Int32
}

///|
/// Compute aggregate pass/fail/error/skip counts for a report.
pub fn TestReport::counts(self : TestReport) -> ReportCounts {
  let mut passed = 0
  let mut failed = 0
  let mut errored = 0
  let mut skipped = 0
  for c in self.cases {
    match c.status {
      Passed => passed += 1
      Failed(_) => failed += 1
      Errored(_) => errored += 1
      Skipped(_) => skipped += 1
    }
  }
  { total: self.cases.length(), passed, failed, errored, skipped, }
}

///|
/// Classification of a test case change between baseline and current runs.
#derive(Debug, Eq)
pub(all) enum DiffKind {
  NewFailure
  Fixed
  ExistingFailure
  NewSkipped
  AddedPassed
  Removed
  Slowdown
  UnchangedPassed
}

///|
/// A single diff entry comparing baseline and current runs for one test key.
#derive(Debug, Eq)
pub(all) struct DiffEntry {
  key : String
  kind : DiffKind
  baseline_ms : Int32
  current_ms : Int32
  detail : String
}

///|
/// Aggregate counts for a regression diff report.
#derive(Debug, Eq)
pub(all) struct DiffCounts {
  new_failures : Int32
  fixed : Int32
  existing_failures : Int32
  new_skipped : Int32
  added_passed : Int32
  removed : Int32
  slowdowns : Int32
  unchanged_passed : Int32
}

///|
/// Full regression diff between a baseline report and a current report.
#derive(Debug, Eq)
pub(all) struct DiffReport {
  baseline_total : Int32
  current_total : Int32
  entries : Array[DiffEntry]
  counts : DiffCounts
}

///|
/// Flaky test statistics aggregated across multiple runs.
#derive(Debug, Eq)
pub(all) struct FlakyEntry {
  key : String
  runs : Int32
  passes : Int32
  failures : Int32
  skipped : Int32
  flake_rate_pct : Int32
}

///|
/// Configurable CI quality gate policy.
#derive(Debug, Eq)
pub(all) struct GatePolicy {
  max_new_failures : Int32
  max_total_failures : Int32
  max_slowdown_pct : Int32
  min_slowdown_ms : Int32
  fail_on_removed : Bool
}

///|
/// Default strict CI quality gate policy.
pub fn GatePolicy::default() -> GatePolicy {
  {
    max_new_failures: 0,
    max_total_failures: 0,
    max_slowdown_pct: 50,
    min_slowdown_ms: 20,
    fail_on_removed: false,
  }
}

///|
/// Deterministic CI quality gate verdict and exit code.
#derive(Debug, Eq)
pub(all) struct GateVerdict {
  passed : Bool
  exit_code : Int32
  reasons : Array[String]
}
