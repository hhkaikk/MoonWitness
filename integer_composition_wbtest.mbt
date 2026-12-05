///|
test "checks simultaneous union and intersection constraints" {
  let source = "{\"type\":\"integer\",\"minimum\":1,\"maximum\":5}"
  let target =
    #|{"type":"integer","allOf":[true,{"minimum":1},{"enum":[1,2,4,5]}],"anyOf":[{"maximum":2},{"minimum":3}]}
  assert_eq(
    compare_schemas(source, target).to_json(),
    ({ "status": "incompatible", "witness": 3 } : Json),
  )
  assert_eq(
    compare_schemas(target, source).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "false eliminates an integer branch without eliminating its siblings" {
  let source =
    #|{"type":"integer","anyOf":[{"allOf":[false,{"maximum":100}]},{"const":3}]}
  let target = "{\"type\":\"integer\",\"const\":3}"
  assert_eq(
    compare_schemas(source, target).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas(target, source).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "refuses malformed and unsupported allOf branches" {
  let source = "{\"type\":\"integer\",\"const\":3}"
  for
    target in [
      "{\"type\":\"integer\",\"allOf\":[]}", "{\"type\":\"integer\",\"allOf\":[false,{\"multipleOf\":2}]}",
      "{\"type\":\"integer\",\"allOf\":[2]}",
    ] {
    match compare_schemas(source, target) {
      Unknown(_) => ()
      _ => fail("expected unknown for \{target}")
    }
  }
}
