///|
test "treats one-sided and open integer bounds exactly" {
  let source = "{\"type\":\"integer\",\"minimum\":0}"
  let equivalent = "{\"type\":\"integer\",\"exclusiveMinimum\":-1}"
  let restricted = "{\"type\":\"integer\",\"minimum\":0,\"exclusiveMinimum\":0}"
  assert_eq(
    compare_schemas(source, equivalent).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas(source, restricted).to_json(),
    ({ "status": "incompatible", "witness": 0 } : Json),
  )
}

///|
test "finds a witness above the greatest supported bound" {
  let source = "{\"type\":\"integer\",\"exclusiveMinimum\":9007199254740991}"
  let target = "{\"type\":\"integer\",\"maximum\":9007199254740991}"
  assert_eq(
    compare_schemas(source, target).to_json(),
    ({ "status": "incompatible", "witness": 9007199254740992 } : Json),
  )
}

///|
test "does not skip the least member below the minimum supported bound" {
  let source = "{\"type\":\"integer\",\"exclusiveMaximum\":-9007199254740991}"
  let target = "{\"type\":\"integer\",\"minimum\":-9007199254740991}"
  assert_eq(
    compare_schemas(source, target).to_json(),
    ({ "status": "incompatible", "witness": -9007199254740992 } : Json),
  )
}
