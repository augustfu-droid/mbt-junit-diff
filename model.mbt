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
