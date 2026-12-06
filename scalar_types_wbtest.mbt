///|
test "finds a string outside a finite list and proves inclusion in plain strings" {
  let source = "{\"type\":\"string\"}"
  let listed = "{\"type\":\"string\",\"enum\":[\"\",\"value-1\",\"ready\"]}"
  assert_eq(
    compare_schemas(source, listed).to_json(),
    ({ "status": "incompatible", "witness": "value-2" } : Json),
  )
  assert_eq(
    compare_schemas(listed, source).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "compares boolean values without treating numbers as booleans" {
  let source = "{\"type\":\"boolean\"}"
  let target = "{\"type\":\"boolean\",\"enum\":[true,0,1]}"
  assert_eq(
    compare_schemas(source, target).to_json(),
    ({ "status": "incompatible", "witness": false } : Json),
  )
  assert_eq(
    compare_schemas(target, source).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "compares null with typed values and respects const" {
  let null_schema = "{\"type\":\"null\"}"
  let boolean_schema = "{\"type\":\"boolean\"}"
  let empty = "{\"type\":\"null\",\"const\":0}"
  assert_eq(
    compare_schemas(null_schema, boolean_schema).to_json(),
    ({ "status": "incompatible", "witness": null } : Json),
  )
  assert_eq(
    compare_schemas(empty, "false").to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "enum and const constrain null even when the type array allows it" {
  let nullable = "{\"type\":[\"null\",\"string\"],\"enum\":[null,\"ready\"]}"
  let narrowed = "{\"type\":[\"string\",\"null\"],\"enum\":[\"ready\"]}"
  let just_null = "{\"type\":[\"string\",\"null\"],\"const\":null}"
  let allowed = "{\"type\":\"string\",\"enum\":[\"ready\"]}"
  assert_eq(
    compare_schemas(nullable, narrowed).to_json(),
    ({ "status": "incompatible", "witness": null } : Json),
  )
  assert_eq(
    compare_schemas(narrowed, allowed).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas(just_null, "{\"type\":[\"null\"]}").to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "integer bounds constrain integers but leave explicitly allowed null intact" {
  let source = "{\"type\":[\"integer\",\"null\"],\"minimum\":1}"
  let same_numbers = "{\"type\":\"integer\",\"minimum\":1}"
  let fewer_numbers = "{\"type\":[\"null\",\"integer\"],\"minimum\":2}"
  assert_eq(
    compare_schemas(source, same_numbers).to_json(),
    ({ "status": "incompatible", "witness": null } : Json),
  )
  assert_eq(
    compare_schemas(source, fewer_numbers).to_json(),
    ({ "status": "incompatible", "witness": 1 } : Json),
  )
}

///|
test "accepts single-member integer type arrays inside composition branches" {
  let nested =
    #|{"type":["integer"],"anyOf":[{"type":["integer"],"minimum":1}]}
  let plain = "{\"type\":\"integer\",\"minimum\":1}"
  assert_eq(
    compare_schemas(nested, plain).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas(plain, nested).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "constructs a whole OpenAPI request when a required nullable field tightens" {
  let old_schema =
    #|{"type":"object","required":["enabled","shipping"],"properties":{"enabled":{"type":"boolean","const":true},"shipping":{"type":["object","null"],"required":["method"],"properties":{"method":{"type":"string"}}}}}
  let new_schema =
    #|{"type":"object","required":["enabled","shipping"],"properties":{"enabled":{"type":"boolean","const":true},"shipping":{"type":"object","required":["method"],"properties":{"method":{"type":"string"}}}}}
  let old = make_openapi(@json.parse(old_schema))
  let next = make_openapi(@json.parse(new_schema))
  assert_eq(
    compare_openapi(old, next, "/orders", "post", Request).to_json(),
    (
      {
        "status": "incompatible",
        "witness": { "enabled": true, "shipping": null },
      } : Json),
  )
  assert_eq(
    compare_openapi(next, old, "/orders", "post", Request).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "does not use null as a witness when the target already accepts it" {
  let target = "{\"type\":[\"string\",\"null\"]}"
  assert_eq(
    compare_schemas("true", target).to_json(),
    ({ "status": "incompatible", "witness": {} } : Json),
  )
}

///|
test "null can satisfy a nullable object even when its object part is empty" {
  let null_only = "{\"type\":\"null\"}"
  let source =
    #|{"type":["object","null"],"required":["disabled"],"properties":{"disabled":false}}
  assert_eq(
    compare_schemas(source, null_only).to_json(),
    ({ "status": "compatible" } : Json),
  )
  let enclosing =
    #|{"type":"object","required":["note"],"properties":{"note":{"type":["object","null"],"required":["disabled"],"properties":{"disabled":false}}}}
  assert_eq(
    compare_schemas(enclosing, "false").to_json(),
    ({ "status": "incompatible", "witness": { "note": null } } : Json),
  )
}

///|
test "declines type arrays and combinations outside the documented fragment" {
  for
    schema in [
      "{\"type\":[]}", "{\"type\":[\"null\",\"null\"]}", "{\"type\":[\"string\",\"integer\"]}",
      "{\"type\":[\"integer\",\"null\"],\"minimum\":0,\"anyOf\":[{\"type\":\"integer\"}]}",
    ] {
    match compare_schemas(schema, "true") {
      Unknown(_) => ()
      _ => fail("expected unknown for \{schema}")
    }
  }
}
