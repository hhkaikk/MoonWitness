///|
fn referenced_openapi(schema : Json) -> String {
  let content : Json = {
    "application/json": { "schema": { "$ref": "#/components/schemas/Payload" } },
  }
  let document : Json = {
    "openapi": "3.1.0",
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
