///|
test "produces a whole request object for a property gap" {
  let old =
    #|{"type":"object","required":["quantity"],"properties":{"quantity":{"type":"integer","minimum":1,"maximum":100}}}
  let next =
    #|{"type":"object","required":["quantity"],"properties":{"quantity":{"type":"integer","anyOf":[{"minimum":1,"maximum":50},{"minimum":52,"maximum":100}]}}}
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": { "quantity": 51 } } : Json),
  )
}

///|
test "reports added restrictions on additional properties" {
  let open_object =
    #|{"type":"object","required":["extra"],"properties":{"extra":{"type":"integer","minimum":1,"maximum":1}}}
  let closed_object =
    #|{"type":"object","required":["extra"],"properties":{"extra":{"type":"integer","minimum":1,"maximum":1}},"additionalProperties":false}
  assert_eq(
    compare_schemas(open_object, closed_object).to_json(),
    (
      { "status": "incompatible", "witness": { "extra": 1, "extra2": null } } :
      Json),
  )
  assert_eq(
    compare_schemas(closed_object, open_object).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "demonstrates a renamed required property and disjoint root types" {
  let old =
    #|{"type":"object","required":["quantity"],"properties":{"quantity":{"type":"integer","minimum":1,"maximum":1}}}
  let renamed =
    #|{"type":"object","required":["count"],"properties":{"count":{"type":"integer","minimum":1,"maximum":1}}}
  let integer = "{\"type\":\"integer\",\"minimum\":3,\"maximum\":3}"
  let witness : Json = {
    "status": "incompatible",
    "witness": { "quantity": 1 },
  }
  assert_eq(compare_schemas(old, renamed).to_json(), witness)
  assert_eq(compare_schemas(old, integer).to_json(), witness)
  assert_eq(
    compare_schemas(integer, old).to_json(),
    ({ "status": "incompatible", "witness": 3 } : Json),
  )
}

///|
test "declines object assertions outside the supported fragment" {
  let with_optional =
    #|{"type":"object","required":["quantity"],"properties":{"quantity":{"type":"integer","minimum":1,"maximum":1},"discounts":{"type":"array","uniqueItems":true}}}
  match compare_schemas(with_optional, with_optional) {
    Unknown(_) => ()
    _ => fail("expected unsupported object shape to remain unknown")
  }
}
