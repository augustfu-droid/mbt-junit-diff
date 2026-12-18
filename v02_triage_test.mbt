///|
test "triage: normalize_trace strips hex addresses uuids and numbers" {
  let raw = "ConnRefused at 0x7fff5fbff8a0 req=550e8400-e29b-41d4-a716-446655440000 port 5432 line 128"
  let norm = @mbt-junit-diff.normalize_trace(raw)
  inspect(norm, content="connrefused at <hex> req=<uuid> port <num> line <num>")
}

///|
test "triage: fnv1a_hex is deterministic 8-char lowercase hex" {
  let h1 = @mbt-junit-diff.fnv1a_hex("timeout connecting to db:<num>")
  let h2 = @mbt-junit-diff.fnv1a_hex("timeout connecting to db:<num>")
  let h3 = @mbt-junit-diff.fnv1a_hex("null pointer dereference")
  inspect(h1.length(), content="8")
  assert_true(h1 == h2)
  assert_false(h1 == h3)
}

///|
test "triage: jaccard_similarity_pct handles identical partial and disjoint" {
  inspect(
    @mbt-junit-diff.jaccard_similarity_pct("a b c", "a b c"),
    content="100",
  )
  inspect(@mbt-junit-diff.jaccard_similarity_pct("a b c", "d e f"), content="0")
  inspect(
    @mbt-junit-diff.jaccard_similarity_pct("a b c d", "a b c e"),
    content="60",
  )
}

///|
test "triage: cluster_failures groups volatile failures into single root cause" {
  let report : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "api",
        classname: "api.Users",
        name: "t1",
        time_ms: 10,
        status: Failed(
          "DB timeout on host 10.0.0.1 req 550e8400-e29b-41d4-a716-446655440001",
        ),
      },
      {
        suite: "api",
        classname: "api.Orders",
        name: "t2",
        time_ms: 12,
        status: Failed(
          "DB timeout on host 10.0.0.2 req 550e8400-e29b-41d4-a716-446655440099",
        ),
      },
      {
        suite: "api",
        classname: "api.Auth",
        name: "t3",
        time_ms: 5,
        status: Errored("Invalid JWT signature"),
      },
      {
        suite: "api",
        classname: "api.Health",
        name: "t4",
        time_ms: 2,
        status: Passed,
      },
    ],
  }
  let clusters = @mbt-junit-diff.cluster_failures(report)
  inspect(clusters.length(), content="2")
  inspect(clusters[0].count, content="2")
  inspect(clusters[0].test_keys[0], content="api.Orders::t2")
  inspect(clusters[0].test_keys[1], content="api.Users::t1")
  inspect(clusters[1].count, content="1")
}

///|
test "triage: cluster_failures merges near-duplicate errors via Jaccard >= 70%" {
  let report : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "s",
        classname: "s.A",
        name: "t1",
        time_ms: 1,
        status: Failed("connection reset by peer while reading response header"),
      },
      {
        suite: "s",
        classname: "s.B",
        name: "t2",
        time_ms: 1,
        status: Failed("connection reset by peer while reading response body"),
      },
    ],
  }
  let clusters = @mbt-junit-diff.cluster_failures(report)
  inspect(clusters.length(), content="1")
  inspect(clusters[0].count, content="2")
}

///|
test "triage: cluster_failures preserves total failure count invariant" {
  let report : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      {
        suite: "s",
        classname: "",
        name: "f1",
        time_ms: 1,
        status: Failed("err alpha"),
      },
      {
        suite: "s",
        classname: "",
        name: "f2",
        time_ms: 1,
        status: Errored("err beta"),
      },
      {
        suite: "s",
        classname: "",
        name: "f3",
        time_ms: 1,
        status: Failed("err alpha"),
      },
      { suite: "s", classname: "", name: "p1", time_ms: 1, status: Passed, },
      {
        suite: "s",
        classname: "",
        name: "k1",
        time_ms: 0,
        status: Skipped("skip"),
      },
    ],
  }
  let clusters = @mbt-junit-diff.cluster_failures(report)
  let mut sum = 0
  for cl in clusters {
    sum += cl.count
  }
  let counts = report.counts()
  inspect(sum, content="3")
  assert_true(sum == counts.failed + counts.errored)
}

///|
test "triage: empty or all-passing report yields zero clusters" {
  let report : @mbt-junit-diff.TestReport = {
    format: "junit",
    cases: [
      { suite: "s", classname: "", name: "p1", time_ms: 1, status: Passed, },
    ],
  }
  inspect(@mbt-junit-diff.cluster_failures(report).length(), content="0")
}
