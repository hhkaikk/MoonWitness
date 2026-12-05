///|
test "can explain an enum change in an OpenAPI response" {
  let old_schema =
    #|{"type":"object","required":["status"],"properties":{"status":{"type":"string","enum":["paid","cancelled"]}}}
  let new_schema =
    #|{"type":"object","required":["status"],"properties":{"status":{"type":"string","enum":["paid","cancelled","pending"]}}}
  let old = make_openapi(@json.parse(old_schema))
  let next = make_openapi(@json.parse(new_schema))
  assert_eq(
    compare_openapi(old, next, "/orders", "post", Response("201")).to_json(),
    ({ "status": "incompatible", "witness": { "status": "pending" } } : Json),
  )
}

///|
test "intersects string const and enum and handles disjoint types" {
  let scalar = "{\"type\":\"string\",\"enum\":[\"ready\",1,\"later\"]}"
  let frozen = "{\"type\":\"string\",\"enum\":[\"ready\",\"later\"],\"const\":\"ready\"}"
  let empty = "{\"type\":\"string\",\"const\":1}"
  let integer = "{\"type\":\"integer\",\"minimum\":1,\"maximum\":1}"
  assert_eq(
    compare_schemas(scalar, frozen).to_json(),
    ({ "status": "incompatible", "witness": "later" } : Json),
  )
  assert_eq(
    compare_schemas(frozen, integer).to_json(),
    ({ "status": "incompatible", "witness": "ready" } : Json),
  )
  assert_eq(
    compare_schemas(empty, frozen).to_json(),
    ({ "status": "compatible" } : Json),
  )
}
