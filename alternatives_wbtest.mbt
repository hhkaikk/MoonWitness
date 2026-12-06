///|
test "recognizes anyOf with a null branch and a constrained object" {
  let object =
    #|{"type":"object","required":["name"],"properties":{"name":{"type":"string"}}}
  let nullable = "{\"anyOf\":[{\"type\":\"null\"},\{object}]}"
  assert_eq(
    compare_schemas(nullable, object).to_json(),
    ({ "status": "incompatible", "witness": Json::null() } : Json),
  )
  assert_eq(
    compare_schemas(object, nullable).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "compares distinct oneOf branches by JSON instance type" {
  let title =
    #|{"oneOf":[{"type":"string","minLength":1},{"type":"integer","minimum":3,"maximum":5}],"description":"Title"}
  let narrow =
    #|{"anyOf":[{"type":"integer","minimum":4,"maximum":5},{"type":"string","minLength":1}]}
  assert_eq(
    compare_schemas(title, narrow).to_json(),
    ({ "status": "incompatible", "witness": 3 } : Json),
  )
  assert_eq(
    compare_schemas(narrow, title).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "outer type filters composition branches and does not grant null on its own" {
  let milestone =
    #|{"oneOf":[{"type":"string"},{"type":"integer"}],"type":["null","string","integer"]}
  let title =
    #|{"anyOf":[{"type":"string"},{"type":"integer"}]}
  assert_eq(
    compare_schemas(milestone, title).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas(title, milestone).to_json(),
    ({ "status": "compatible" } : Json),
  )
  let filtered =
    #|{"type":"string","anyOf":[{"type":"string","maxLength":2},{"type":"integer"}]}
  assert_eq(
    compare_schemas(filtered, "{\"type\":\"integer\"}").to_json(),
    ({ "status": "incompatible", "witness": "" } : Json),
  )
}

///|
test "a plain number includes integers and also permits fractional witnesses" {
  let number = "{\"type\":\"number\"}"
  let integer = "{\"type\":\"integer\"}"
  let choice =
    #|{"oneOf":[{"type":"number"},{"type":"string"},{"type":"array","items":{"type":"string"}}]}
  assert_eq(
    compare_schemas(integer, choice).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas(number, integer).to_json(),
    ({ "status": "incompatible", "witness": 0.5 } : Json),
  )
  let all_types =
    #|{"oneOf":[{"type":"number"},{"type":"string"},{"type":"boolean"},{"type":"array"},{"type":"object"},{"type":"null"}]}
  assert_eq(
    compare_schemas("true", all_types).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "composition does not treat numbers and integers as disjoint" {
  let overlap =
    #|{"oneOf":[{"type":"integer"},{"type":"number"}]}
  match compare_schemas(overlap, "{\"type\":\"number\"}") {
    Unknown(reason) => assert_true(reason.contains("oneOf"))
    _ => fail("expected overlapping numeric branches to return unknown")
  }
  let union =
    #|{"anyOf":[{"type":"integer"},{"type":"number"}]}
  assert_eq(
    compare_schemas("{\"type\":\"number\"}", union).to_json(),
    ({ "status": "compatible" } : Json),
  )
  let filtered =
    #|{"type":"integer","allOf":[{"type":"number"}]}
  assert_eq(
    compare_schemas("{\"type\":\"integer\"}", filtered).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "anyOf absorbs redundant branches independently of their order" {
  let number = "{\"type\":\"number\"}"
  let next =
    #|{"anyOf":[{"type":"integer","const":1},{"type":"integer","const":2},{"type":"number"}]}
  assert_eq(
    compare_schemas(number, next).to_json(),
    ({ "status": "compatible" } : Json),
  )
  let universal =
    #|{"anyOf":[{"type":"string","const":"a"},{"type":"string","const":"b"},true]}
  assert_eq(
    compare_schemas("true", universal).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "uses another type when the first witness would exceed the output budget" {
  let target =
    #|{"anyOf":[{"type":"number"},{"type":"string","maxLength":65536},{"type":"null"}]}
  assert_eq(
    compare_schemas("true", target).to_json(),
    ({ "status": "incompatible", "witness": false } : Json),
  )
}

///|
test "resolves local reference branches before applying a type intersection" {
  let user : Json = { "type": "object" }
  let filtered : Json = {
    "type": ["null"],
    "allOf": [{ "$ref": "#/components/schemas/User" }],
  }
  let empty = openapi_with_components(filtered, { "User": user })
  let impossible = openapi_with_components(Json::boolean(false), {})
  assert_eq(
    compare_openapi(empty, impossible, "/orders", "post", Request).to_json(),
    ({ "status": "compatible" } : Json),
  )
  let nullable : Json = {
    "anyOf": [{ "type": "null" }, { "$ref": "#/components/schemas/User" }],
  }
  let old = openapi_with_components(nullable, { "User": user })
  let next = openapi_with_components(user, {})
  assert_eq(
    compare_openapi(old, next, "/orders", "post", Request).to_json(),
    ({ "status": "incompatible", "witness": Json::null() } : Json),
  )
}

///|
test "compares object allOf with separate properties in each branch" {
  let old =
    #|{"allOf":[{"type":"object","required":["id"],"properties":{"id":{"type":"integer","const":1}}},{"type":"object","required":["status"],"properties":{"status":{"type":"string","enum":["paid","pending"]}}}]}
  let next =
    #|{"allOf":[{"type":"object","required":["id"],"properties":{"id":{"type":"integer","const":1}}},{"type":"object","required":["status"],"properties":{"status":{"type":"string","const":"paid"}}}]}
  assert_eq(
    compare_schemas_detailed(old, next).to_json(),
    (
      {
        "status": "incompatible",
        "witness": { "id": 1, "status": "pending" },
        "diagnostic": { "instancePath": "/status", "keyword": "const" },
      } : Json),
  )
  assert_eq(
    compare_schemas(next, old).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "object allOf applies the strongest property count bounds" {
  let combined =
    #|{"allOf":[{"type":"object","minProperties":1,"maxProperties":3},{"type":"object","minProperties":2,"maxProperties":2,"additionalProperties":true}]}
  let flat = "{\"type\":\"object\",\"minProperties\":2,\"maxProperties\":2}"
  for (source, target) in [(combined, flat), (flat, combined)] {
    assert_eq(
      compare_schemas(source, target).to_json(),
      ({ "status": "compatible" } : Json),
    )
  }
}

///|
test "object allOf is empty when its combined required fields exceed the maximum" {
  let schema =
    #|{"allOf":[{"type":"object","required":["a"],"maxProperties":1},{"type":"object","required":["b"]}]}
  assert_eq(
    compare_schemas(schema, "false").to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "declines object allOf with repeated property rules or limited extras" {
  let overlap =
    #|{"allOf":[{"type":"object","properties":{"id":{"type":"integer"}}},{"type":"object","properties":{"id":{"type":"integer","minimum":2}}}]}
  let closed =
    #|{"allOf":[{"type":"object","additionalProperties":false},{"type":"object","required":["extra"]}]}
  let constrained =
    #|{"allOf":[{"type":"object","additionalProperties":{"type":"string"}},{"type":"object"}]}
  for schema in [overlap, closed, constrained] {
    match compare_schemas(schema, "true") {
      Unknown(_) => ()
      _ => fail("expected unknown for \{schema}")
    }
  }
}

///|
test "declines overlapping non-null alternatives and constraining siblings" {
  for
    schema in [
      "{\"oneOf\":[{\"type\":\"string\"},{\"type\":\"string\",\"minLength\":1}]}",
      "{\"oneOf\":[true,{\"type\":\"string\"}]}", "{\"anyOf\":[{\"type\":\"string\"},{\"type\":\"null\"}],\"enum\":[null]}",
    ] {
    match compare_schemas(schema, "true") {
      Unknown(_) => ()
      _ => fail("expected unknown for \{schema}")
    }
  }
}

///|
test "counts matches for a null value in nested oneOf branches" {
  let schema =
    #|{"oneOf":[{"anyOf":[{"type":"string"},{"type":"null"}]},{"type":"null"},{"type":"boolean"}]}
  assert_eq(
    compare_schemas("{\"type\":\"null\"}", schema).to_json(),
    ({ "status": "incompatible", "witness": Json::null() } : Json),
  )
  assert_eq(
    compare_schemas("{\"type\":\"boolean\"}", schema).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "accepts default and deprecated annotations as data" {
  let old =
    #|{"type":"boolean","default":{"$ref":"literal data"},"deprecated":true}
  let next =
    #|{"type":"boolean","default":false,"deprecated":false,"const":true}
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": false } : Json),
  )
  match
    compare_schemas("{\"type\":\"boolean\",\"deprecated\":\"true\"}", "true") {
    Unknown(reason) => assert_true(reason.contains("deprecated"))
    _ => fail("expected malformed deprecated to return unknown")
  }
}

///|
test "nullable metadata leaves the declared 2020-12 types intact" {
  let null_schema = "{\"type\":\"null\"}"
  assert_eq(
    compare_schemas(
      null_schema, "{\"type\":[\"string\",\"null\"],\"nullable\":false}",
    ).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas(null_schema, "{\"type\":\"string\",\"nullable\":true}").to_json(),
    ({ "status": "incompatible", "witness": Json::null() } : Json),
  )
}
