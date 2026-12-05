///|
priv struct Interval {
  lower : Int64
  upper : Int64
}

///|
fn normalize_intervals(input : Array[Interval]) -> Array[Interval] {
  let sorted = input.copy()
  sorted.sort_by_key(interval => interval.lower)
  let merged : Array[Interval] = []
  for interval in sorted {
    let last = merged.length() - 1
    if last >= 0 && interval.lower <= merged[last].upper {
      let previous = merged[last]
      if interval.upper > previous.upper {
        merged[last] = { lower: previous.lower, upper: interval.upper, }
      }
    } else {
      merged.push(interval)
    }
  }
  merged
}

///|
fn first_uncovered(
  source : Array[Interval],
  target : Array[Interval],
) -> Int64? {
  let target = normalize_intervals(target)
  let mut target_index = 0
  for interval in normalize_intervals(source) {
    let mut candidate = interval.lower
    let mut covered = false
    while target_index < target.length() {
      let current = target[target_index]
      if current.lower > candidate {
        break
      }
      if current.upper >= interval.upper {
        covered = true
        break
      }
      if current.upper >= candidate {
        // The increment stays within this source interval.
        candidate = current.upper + 1L
      }
      target_index += 1
    }
    if !covered {
      return Some(candidate)
    }
  }
  None
}
