///|
test "keeps all required fields when an optional field becomes stricter" {
  let old =
    #|{
    #|  "type":"object",
    #|  "properties":{
    #|    "sku":{"type":"string","const":"A17"},
    #|    "warehouse":{"type":"string","const":"north"},
    #|    "quantity":{"type":"integer","enum":[1,2]}
    #|  },
    #|  "required":["sku","warehouse"],
    #|  "additionalProperties":false
    #|}
  let next =
    #|{
    #|  "type":"object",
    #|  "properties":{
    #|    "sku":{"type":"string","const":"A17"},
    #|    "warehouse":{"type":"string","const":"north"},
    #|    "quantity":{"type":"integer","const":1}
    #|  },
    #|  "required":["sku","warehouse"],
    #|  "additionalProperties":false
    #|}
  assert_eq(
    compare_schemas(old, next).to_json(),
    (
      {
        "status": "incompatible",
        "witness": { "sku": "A17", "warehouse": "north", "quantity": 2 },
      } : Json),
  )
  assert_eq(
    compare_schemas(next, old).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "leaves a newly required property out of the witness" {
  let old =
    #|{"type":"object","properties":{"note":{"type":"string","const":"ok"}}}
  let next =
    #|{"type":"object","required":["note"],"properties":{"note":{"type":"string","const":"ok"}}}
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": {} } : Json),
  )
}

///|
test "embeds a nested witness alongside the outer required property" {
  let old =
    #|{
    #|  "type":"object","required":["orderId","shipping"],
    #|  "properties":{
    #|    "orderId":{"type":"integer","const":17},
    #|    "shipping":{
    #|      "type":"object","required":["method"],
    #|      "properties":{"method":{"type":"string","enum":["regular","express"]}}
    #|    }
    #|  }
    #|}
  let next =
    #|{
    #|  "type":"object","required":["orderId","shipping"],
    #|  "properties":{
    #|    "orderId":{"type":"integer","const":17},
    #|    "shipping":{
    #|      "type":"object","required":["method"],
    #|      "properties":{"method":{"type":"string","const":"regular"}}
    #|    }
    #|  }
    #|}
  assert_eq(
    compare_schemas(old, next).to_json(),
    (
      {
        "status": "incompatible",
        "witness": { "orderId": 17, "shipping": { "method": "express" } },
      } : Json),
  )
}

///|
test "compares the allowed values of unnamed additional properties" {
  let old =
    #|{"type":"object","properties":{"extra":false},"additionalProperties":{"type":"integer","enum":[1,2]}}
  let next =
    #|{"type":"object","properties":{"extra":false},"additionalProperties":{"type":"integer","const":1}}
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": { "extra2": 2 } } : Json),
  )
}

///|
test "a newly constrained field may have been accepted as an extra field" {
  let old =
    #|{"type":"object","required":["flag"],"additionalProperties":{"type":"integer","const":4}}
  let next =
    #|{"type":"object","required":["flag"],"properties":{"flag":{"type":"string","const":"ready"}}}
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": { "flag": 4 } } : Json),
  )
}

///|
test "an impossible required property makes the source empty" {
  let impossible =
    #|{"type":"object","required":["missing"],"additionalProperties":false}
  let impossible_nested =
    #|{"type":"object","required":["child"],"properties":{"child":{"type":"object","required":["disabled"],"properties":{"disabled":false}}}}
  let optional =
    #|{"type":"object","properties":{"disabled":false},"additionalProperties":false}
  for schema in [impossible, impossible_nested, "false"] {
    assert_eq(
      compare_schemas(schema, "false").to_json(),
      ({ "status": "compatible" } : Json),
    )
  }
  assert_eq(
    compare_schemas(optional, "false").to_json(),
    ({ "status": "incompatible", "witness": {} } : Json),
  )
}

///|
test "rejects duplicate required fields and unsupported nested constraints" {
  for
    invalid in [
      "{\"type\":\"object\",\"required\":[\"a\",\"a\"]}", "{\"type\":\"object\",\"properties\":{\"nested\":{\"type\":\"object\",\"patternProperties\":{}}}}",
    ] {
    match compare_schemas(invalid, "true") {
      Unknown(_) => ()
      _ => fail("expected unknown for \{invalid}")
    }
  }
}

///|
test "empty schema objects and true accept arbitrary property values" {
  let source =
    #|{"type":"object","required":["meta"],"properties":{"meta":{}}}
  let target =
    #|{"type":"object","required":["meta"],"properties":{"meta":{"type":"integer"}}}
  assert_eq(
    compare_schemas(source, target).to_json(),
    ({ "status": "incompatible", "witness": { "meta": null } } : Json),
  )
  assert_eq(
    compare_schemas("true", "{}").to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas("true", "{\"description\":\"Any value\"}").to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
fn repeated_object(depth : Int32) -> String {
  let mut schema = "true"
  for _ in 0..<depth {
    schema = "{\"type\":\"object\",\"required\":[\"a\",\"b\"],\"additionalProperties\":\{schema}}"
  }
  schema
}

///|
test "object comparison does not eagerly expand shared additional property rules" {
  let schema = repeated_object(24)
  assert_eq(
    compare_schemas(schema, schema).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "large object counterexamples respect the output budget" {
  match compare_schemas(repeated_object(15), "false") {
    Unknown(reason) => assert_true(reason.contains("output size"))
    _ => fail("expected the expanded witness to exceed the output budget")
  }
}
