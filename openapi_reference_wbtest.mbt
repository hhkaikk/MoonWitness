///|
fn referenced_openapi(
  schema : Json,
  schema_ref~ : String = "#/components/schemas/Payload",
  version~ : String = "3.1.0",
) -> String {
  let content : Json = {
    "application/json": { "schema": { "$ref": Json::string(schema_ref) } },
  }
  let document : Json = {
    "openapi": Json::string(version),
    "components": {
      "schemas": { "Payload": schema },
      "requestBodies": { "Order": { "content": content } },
      "responses": { "Order": { "content": content } },
    },
    "paths": {
      "/orders": {
        "post": {
          "requestBody": { "$ref": "#/components/requestBodies/Order" },
          "responses": { "201": { "$ref": "#/components/responses/Order" } },
        },
      },
    },
  }
  document.stringify()
}

///|
test "decodes a same-document fragment before resolving the component" {
  let schema : Json = { "type": "integer", "minimum": 1, "maximum": 3 }
  let old = referenced_openapi(schema)
  let next = referenced_openapi(
    schema,
    schema_ref="#%2fcomponents/schemas/%50ayload",
  )
  assert_eq(
    compare_openapi(old, next, "/orders", "post", Request).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "refuses malformed OpenAPI patch versions and fragment escapes" {
  let schema : Json = { "type": "integer", "minimum": 1, "maximum": 3 }
  let old = referenced_openapi(schema)
  for
    next in [
      referenced_openapi(schema, version="3.1.preview"),
      referenced_openapi(schema, schema_ref="#/components/schemas/%5"),
      referenced_openapi(schema, schema_ref="#/components/schemas/%+0ayload"),
    ] {
    match compare_openapi(old, next, "/orders", "post", Request) {
      Unknown(_) => ()
      _ => fail("expected unknown for malformed input")
    }
  }
}

///|
test "resolves local schema, request body and response components" {
  let old = referenced_openapi({ "type": "integer", "minimum": 1, "maximum": 5 })
  let next = referenced_openapi({
    "type": "integer",
    "minimum": 1,
    "maximum": 3,
  })
  let expected : Json = { "status": "incompatible", "witness": 4 }
  assert_eq(
    compare_openapi(old, next, "/orders", "post", Request).to_json(),
    expected,
  )
  assert_eq(
    compare_openapi(next, old, "/orders", "post", Response("201")).to_json(),
    expected,
  )
}

///|
test "declines cyclic and external references and schema reference siblings" {
  let old = referenced_openapi({ "type": "integer", "minimum": 1, "maximum": 5 })
  let options : Array[Json] = [
    { "$ref": "#/components/schemas/Payload" },
    { "$ref": "#/components/schemas/Missing" },
    { "$ref": "https://example.com/schema.json" },
    { "$ref": "#/components/responses/Order" },
    { "$ref": "#/components/schemas/Payload", "minimum": 3 },
  ]
  for option in options {
    match
      compare_openapi(
        old,
        referenced_openapi(option),
        "/orders",
        "post",
        Request,
      ) {
      Unknown(_) => ()
      _ => fail("expected unknown for an unsupported reference")
    }
  }
}
