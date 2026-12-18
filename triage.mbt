///|
/// Stack-trace normalization, FNV-1a 32-bit fingerprinting, Jaccard similarity,
/// and root-cause failure clustering.
#derive(Debug, Eq)
pub(all) struct FailureCluster {
  fingerprint : String
  signature : String
  count : Int32
  test_keys : Array[String]
  sample_detail : String
}

///|
fn is_hex_digit(ch : Char) -> Bool {
  (ch >= '0' && ch <= '9') ||
  (ch >= 'a' && ch <= 'f') ||
  (ch >= 'A' && ch <= 'F')
}

///|
fn is_uuid_at(chars : Array[Char], pos : Int32) -> Bool {
  // 8-4-4-4-12 = 36 chars
  if pos + 36 > chars.length() {
    return false
  }
  let mut i = 0
  while i < 36 {
    let ch = chars[pos + i]
    if i == 8 || i == 13 || i == 18 || i == 23 {
      if ch != '-' {
        return false
      }
    } else if !is_hex_digit(ch) {
      return false
    }
    i += 1
  }
  true
}

///|
/// Normalize volatile tokens in a failure message or stack trace
/// (UUIDs, 0x... hex addresses, numeric IDs/line numbers, extra whitespace).
pub fn normalize_trace(raw : String) -> String {
  let chars = string_to_chars(to_lower_ascii(raw))
  let sb = StringBuilder()
  let len = chars.length()
  let mut i = 0
  let mut prev_space = true

  while i < len {
    let ch = chars[i]
    if is_xml_ws(ch) {
      if !prev_space {
        sb.write_char(' ')
        prev_space = true
      }
      i += 1
      continue
    }
    if is_uuid_at(chars, i) {
      sb.write_string("<uuid>")
      prev_space = false
      i += 36
      continue
    }
    if ch == '0' &&
      i + 2 < len &&
      chars[i + 1] == 'x' &&
      is_hex_digit(chars[i + 2]) {
      i += 2
      while i < len && is_hex_digit(chars[i]) {
        i += 1
      }
      sb.write_string("<hex>")
      prev_space = false
      continue
    }
    if ch >= '0' && ch <= '9' {
      while i < len && chars[i] >= '0' && chars[i] <= '9' {
        i += 1
      }
      sb.write_string("<num>")
      prev_space = false
      continue
    }
    sb.write_char(ch)
    prev_space = false
    i += 1
  }
  trim_ascii(sb.to_string())
}

///|
fn hex_nibble(n : UInt32) -> Char {
  let d = (n & 0xFU).reinterpret_as_int()
  if d < 10 {
    ('0'.to_int() + d).to_char().unwrap()
  } else {
    ('a'.to_int() + (d - 10)).to_char().unwrap()
  }
}

///|
/// Compute a deterministic 8-character lowercase hex FNV-1a 32-bit fingerprint.
pub fn fnv1a_hex(s : String) -> String {
  let mut hash : UInt32 = 0x811c9dc5U
  let prime : UInt32 = 0x01000193U
  for ch in s {
    let code = ch.to_int().reinterpret_as_uint()
    hash = (hash ^ (code & 0xFFU)) * prime
    if code > 0xFFU {
      hash = (hash ^ ((code >> 8) & 0xFFU)) * prime
    }
  }
  let sb = StringBuilder()
  let mut shift = 28
  while shift >= 0 {
    sb.write_char(hex_nibble(hash >> shift))
    shift -= 4
  }
  sb.to_string()
}

///|
fn tokenize_signature(s : String) -> Map[String, Bool] {
  let set : Map[String, Bool] = Map([])
  let sb = StringBuilder()
  for ch in s {
    let is_tok = (ch >= 'a' && ch <= 'z') ||
      (ch >= '0' && ch <= '9') ||
      ch == '_' ||
      ch == '<' ||
      ch == '>'
    if is_tok {
      sb.write_char(ch)
    } else {
      let w = sb.to_string()
      if w.length() > 0 {
        set[w] = true
        sb.reset()
      }
    }
  }
  let last = sb.to_string()
  if last.length() > 0 {
    set[last] = true
  }
  set
}

///|
/// Compute token-set Jaccard similarity percentage (0..100) between two normalized signatures.
pub fn jaccard_similarity_pct(a : String, b : String) -> Int32 {
  let sa = tokenize_signature(a)
  let sb = tokenize_signature(b)
  let mut inter = 0
  let mut union_cnt = 0
  for k, _ in sa {
    union_cnt += 1
    if sb.contains(k) {
      inter += 1
    }
  }
  for k, _ in sb {
    if !sa.contains(k) {
      union_cnt += 1
    }
  }
  if union_cnt == 0 {
    return 100
  }
  inter * 100 / union_cnt
}

///|
priv struct ClusterAcc {
  fingerprint : String
  signature : String
  test_keys : Array[String]
  sample_detail : String
}

///|
/// Cluster failing and errored test cases by normalized root-cause fingerprint
/// (merging near-duplicate signatures with Jaccard similarity >= 70%).
pub fn cluster_failures(report : TestReport) -> Array[FailureCluster] {
  let clusters : Array[ClusterAcc] = []
  let fp_index : Map[String, Int32] = Map([])

  for c in report.cases {
    if !c.is_failure() {
      continue
    }
    let detail = c.status.detail()
    let norm = normalize_trace(
      if detail.length() > 0 {
        detail
      } else {
        "unknown_failure"
      },
    )
    let fp = fnv1a_hex(norm)
    let key = c.key()

    match fp_index.get(fp) {
      Some(idx) => clusters[idx].test_keys.push(key)
      None => {
        // Check near-duplicate merge via Jaccard similarity >= 70%
        let mut merged_idx = -1
        let mut j = 0
        while j < clusters.length() {
          if jaccard_similarity_pct(clusters[j].signature, norm) >= 70 {
            merged_idx = j
            break
          }
          j += 1
        }
        if merged_idx >= 0 {
          clusters[merged_idx].test_keys.push(key)
        } else {
          let new_idx = clusters.length()
          fp_index[fp] = new_idx
          clusters.push({
            fingerprint: fp,
            signature: norm,
            test_keys: [key],
            sample_detail: detail,
          })
        }
      }
    }
  }

  let out : Array[FailureCluster] = []
  for acc in clusters {
    acc.test_keys.sort_by(fn(a, b) { lexical_compare(a, b) })
    out.push({
      fingerprint: acc.fingerprint,
      signature: acc.signature,
      count: acc.test_keys.length(),
      test_keys: acc.test_keys,
      sample_detail: acc.sample_detail,
    })
  }
  out.sort_by(fn(a, b) {
    if a.count != b.count {
      b.count - a.count
    } else {
      lexical_compare(a.fingerprint, b.fingerprint)
    }
  })
  out
}
