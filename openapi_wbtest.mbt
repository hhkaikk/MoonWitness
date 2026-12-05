///|
fn make_openapi(schema : Json) -> String {
  let content : Json = { "application/json": { "schema": schema } }
  let document : Json = {
    "openapi": "3.1.0",
    "paths": {
      "/orders": {
        "post": {
          "requestBody": { "content": content },
          "responses": { "201": { "content": content } },
        },
      },
    },
  }
  document.stringify()
}

///|
test "OpenAPI checks requests old to new and responses new to old" {
  let old = make_openapi({ "type": "integer", "minimum": 1, "maximum": 100 })
  let next = make_openapi({ "type": "integer", "minimum": 1, "maximum": 50 })
  assert_eq(
    compare_openapi(old, next, "/orders", "post", Request).to_json(),
    ({ "status": "incompatible", "witness": 51 } : Json),
  )
  assert_eq(
    compare_openapi(old, next, "/orders", "post", Response("201")).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_openapi(next, old, "/orders", "post", Response("201")).to_json(),
    ({ "status": "incompatible", "witness": 51 } : Json),
  )
}

///|
test "OpenAPI refuses missing and referenced payload schemas" {
  let old = make_openapi({ "type": "integer", "minimum": 1, "maximum": 100 })
  let next = make_openapi({ "$ref": "#/components/schemas/Quantity" })
  for
    verdict in [
      compare_openapi(old, old, "/missing", "post", Request),
      compare_openapi(old, old, "/orders", "post", Response("404")),
      compare_openapi(old, next, "/orders", "post", Request),
    ] {
    match verdict {
      Unknown(_) => ()
      _ => fail("expected unknown for missing or referenced payloads")
    }
  }
}

///|
test "OpenAPI declines unsupported default dialects" {
  let next =
    #|{"openapi":"3.1.0","jsonSchemaDialect":"https://example.com/custom","paths":{"/orders":{"post":{"requestBody":{"content":{"application/json":{"schema":{"type":"integer","minimum":1,"maximum":100}}}}}}}}
  let old = make_openapi({ "type": "integer", "minimum": 1, "maximum": 100 })
  match compare_openapi(old, next, "/orders", "post", Request) {
    Unknown(reason) => assert_true(reason.contains("jsonSchemaDialect"))
    _ => fail("expected unknown for unsupported dialect")
  }
}
