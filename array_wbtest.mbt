///|
test "finds an item witness and fills the source array to its minimum length" {
  let old =
    #|{"type":"array","minItems":2,"items":{"type":"integer","enum":[1,2]}}
  let next =
    #|{"type":"array","minItems":2,"items":{"type":"integer","const":1}}
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": [2, 1] } : Json),
  )
  assert_eq(
    compare_schemas(next, old).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "finds witnesses below a raised minimum and above a lowered maximum" {
  let old = "{\"type\":\"array\",\"items\":{\"type\":\"boolean\"}}"
  let needs_one = "{\"type\":\"array\",\"minItems\":1,\"items\":{\"type\":\"boolean\"}}"
  let needs_two_or_less = "{\"type\":\"array\",\"maxItems\":2,\"items\":{\"type\":\"boolean\"}}"
  assert_eq(
    compare_schemas(old, needs_one).to_json(),
    ({ "status": "incompatible", "witness": [] } : Json),
  )
  assert_eq(
    compare_schemas(old, needs_two_or_less).to_json(),
    ({ "status": "incompatible", "witness": [false, false, false] } : Json),
  )
}

///|
test "honors tuple positions and preserves other required entries" {
  let old =
    #|{"type":"array","minItems":2,"prefixItems":[{"type":"integer","const":3},{"type":"string","enum":["current","legacy"]}],"items":false}
  let next =
    #|{"type":"array","minItems":2,"prefixItems":[{"type":"integer","const":3},{"type":"string","const":"current"}],"items":false}
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": [3, "legacy"] } : Json),
  )
  assert_eq(
    compare_schemas(next, old).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "an impossible prefix stops the array at that position" {
  let stopped =
    #|{"type":"array","prefixItems":[{"type":"integer","const":1},false,{"type":"string"}]}
  let one_or_empty =
    #|{"type":"array","prefixItems":[{"type":"integer","const":1}],"items":false}
  for pair in [(stopped, one_or_empty), (one_or_empty, stopped)] {
    assert_eq(
      compare_schemas(pair.0, pair.1).to_json(),
      ({ "status": "compatible" } : Json),
    )
  }
  let empty_set =
    #|{"type":"array","minItems":2,"prefixItems":[true,false],"items":true}
  assert_eq(
    compare_schemas(empty_set, "false").to_json(),
    ({ "status": "compatible" } : Json),
  )
  let empty_array = "{\"type\":\"array\",\"items\":false}"
  assert_eq(
    compare_schemas(empty_array, "false").to_json(),
    ({ "status": "incompatible", "witness": [] } : Json),
  )
}

///|
test "compares uniform tail rules after differently sized prefixes" {
  let old =
    #|{"type":"array","prefixItems":[{"type":"integer","const":1}],"items":{"type":"integer","enum":[2,3]}}
  let next =
    #|{"type":"array","prefixItems":[{"type":"integer","const":1},{"type":"integer","enum":[2,3]}],"items":{"type":"integer","const":2}}
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": [1, 2, 3] } : Json),
  )
}

///|
test "prefers a short element witness to a huge length witness" {
  let old = "{\"type\":\"array\",\"items\":{\"type\":\"boolean\"}}"
  let next = "{\"type\":\"array\",\"maxItems\":9007199254740991,\"items\":{\"type\":\"boolean\",\"const\":true}}"
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": [false] } : Json),
  )
  match
    compare_schemas(
      "{\"type\":\"array\",\"minItems\":9007199254740991}", "false",
    ) {
    Unknown(reason) => assert_true(reason.contains("output size"))
    _ => fail("expected the large witness to hit the output budget")
  }
}

///|
test "continues to another array witness when the first position cannot fit the output budget" {
  let old =
    #|{"type":"array","prefixItems":[{"type":["array","null"],"minItems":65536},{"type":"boolean"}]}
  let narrowed =
    #|{"type":"array","prefixItems":[{"type":"null"},{"type":"boolean","const":true}]}
  let shorter = "{\"type\":\"array\",\"prefixItems\":[{\"type\":\"null\"}],\"items\":false}"
  assert_eq(
    compare_schemas(old, narrowed).to_json(),
    ({ "status": "incompatible", "witness": [null, false] } : Json),
  )
  assert_eq(
    compare_schemas(old, shorter).to_json(),
    ({ "status": "incompatible", "witness": [null, false] } : Json),
  )
}

///|
test "handles nullable arrays and differs from non-array types" {
  let source = "{\"type\":[\"array\",\"null\"],\"minItems\":1}"
  let target = "{\"type\":\"array\",\"minItems\":1}"
  assert_eq(
    compare_schemas(source, target).to_json(),
    ({ "status": "incompatible", "witness": null } : Json),
  )
  assert_eq(
    compare_schemas(target, "{\"type\":\"object\"}").to_json(),
    ({ "status": "incompatible", "witness": [null] } : Json),
  )
}

///|
test "returns unknown for unsupported array constraints and invalid lengths" {
  for
    schema in [
      "{\"type\":\"array\",\"uniqueItems\":true}", "{\"type\":\"array\",\"contains\":true}",
      "{\"type\":\"array\",\"prefixItems\":[]}", "{\"type\":\"array\",\"items\":[true]}",
      "{\"type\":\"array\",\"minItems\":-1}",
    ] {
    match compare_schemas(schema, "true") {
      Unknown(_) => ()
      _ => fail("expected unknown for \{schema}")
    }
  }
}

///|
test "resolves both prefix and item component references in OpenAPI" {
  let batch : Json = {
    "type": "array",
    "minItems": 2,
    "prefixItems": [{ "$ref": "#/components/schemas/Header" }],
    "items": { "$ref": "#/components/schemas/Mode" },
  }
  let old = openapi_with_components(batch, {
    "Header": { "type": "boolean", "const": true },
    "Mode": { "type": "string", "enum": ["ready", "legacy"] },
  })
  let next = openapi_with_components(batch, {
    "Header": { "type": "boolean", "const": true },
    "Mode": { "type": "string", "const": "ready" },
  })
  assert_eq(
    compare_openapi(old, next, "/orders", "post", Request).to_json(),
    ({ "status": "incompatible", "witness": [true, "legacy"] } : Json),
  )
}
