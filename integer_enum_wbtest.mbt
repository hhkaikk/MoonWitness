///|
test "can compare an interval with an integer enum without enumerating the interval" {
  let interval =
    #|{"type":"integer","minimum":-9007199254740991,"maximum":9007199254740991}
  let whitelist =
    #|{"type":"integer","enum":[-9007199254740991,-9007199254740990,"other"]}
  assert_eq(
    compare_schemas(interval, whitelist).to_json(),
    ({ "status": "incompatible", "witness": -9007199254740989 } : Json),
  )
  assert_eq(
    compare_schemas(whitelist, interval).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "applies const and enum constraints through nested integer unions" {
  let source =
    #|{"type":"integer","enum":[-2,0,3],"anyOf":[{"maximum":-1},{"minimum":2}]}
  let target = "{\"type\":\"integer\",\"const\":-2}"
  assert_eq(
    compare_schemas(source, target).to_json(),
    ({ "status": "incompatible", "witness": 3 } : Json),
  )
  let empty = "{\"type\":\"integer\",\"const\":0,\"enum\":[-2,3]}"
  assert_eq(
    compare_schemas(empty, target).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "checks integer enum lexemes before treating them as exact numbers" {
  let source = "{\"type\":\"integer\",\"const\":1}"
  let target = "{\"type\":\"integer\",\"enum\":[1.00000000000000001]}"
  match compare_schemas(source, target) {
    Unknown(_) => ()
    _ => fail("expected unknown for an unsupported numeric literal")
  }
}
