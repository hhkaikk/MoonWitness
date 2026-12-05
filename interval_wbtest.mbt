///|
test "finds the first uncovered integer across an unsorted interval union" {
  assert_eq(
    first_uncovered([{ lower: 1L, upper: 100L, }], [
      { lower: 52L, upper: 100L, },
      { lower: 1L, upper: 50L, },
    ]),
    Some(51L),
  )
}

///|
test "covers adjacent and overlapping intervals without leaving gaps" {
  assert_eq(
    first_uncovered([{ lower: -7L, upper: 2L, }, { lower: -2L, upper: 6L, }], [
      { lower: -7L, upper: -1L, },
      { lower: 0L, upper: 3L, },
      { lower: 2L, upper: 6L, },
    ]),
    None,
  )
}

///|
test "treats an empty source as included and retains negative witnesses" {
  assert_eq(first_uncovered([], []), None)
  assert_eq(first_uncovered([{ lower: -3L, upper: -3L, }], []), Some(-3L))
}
