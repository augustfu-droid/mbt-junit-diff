///|
/// Deterministic CI quality gate evaluator.

///|
/// Evaluate a regression diff and current report against a `GatePolicy`.
/// Returns `exit_code = 0` when all hard thresholds pass, and `exit_code = 1` otherwise.
pub fn evaluate_gate(
  diff : DiffReport,
  current : TestReport,
  policy : GatePolicy,
) -> GateVerdict {
  let reasons : Array[String] = []
  let cur_counts = current.counts()
  let total_failures = cur_counts.failed + cur_counts.errored

  if diff.counts.new_failures > policy.max_new_failures {
    reasons.push(
      "new_failures=\{diff.counts.new_failures} exceeds max_new_failures=\{policy.max_new_failures}",
    )
  }
  if total_failures > policy.max_total_failures {
    reasons.push(
      "total_failures=\{total_failures} exceeds max_total_failures=\{policy.max_total_failures}",
    )
  }
  if policy.fail_on_removed && diff.counts.removed > 0 {
    reasons.push(
      "removed_tests=\{diff.counts.removed} violates fail_on_removed=true",
    )
  }

  let passed = reasons.length() == 0
  { passed, exit_code: if passed { 0 } else { 1 }, reasons, }
}
