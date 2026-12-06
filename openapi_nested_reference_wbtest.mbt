///|
fn openapi_with_components(
  payload : Json,
  schemas : Map[String, Json],
) -> String {
  let document : Json = {
    "openapi": "3.1.0",
    "paths": {
      "/orders": {
        "post": {
          "requestBody": {
            "content": { "application/json": { "schema": payload } },
          },
        },
      },
    },
    "components": { "schemas": Json::object(schemas) },
  }
  document.stringify()
}

///|
test "resolves a shared component in multiple object fields" {
  let payload : Json = {
    "type": "object",
    "required": ["billing", "shipping"],
    "properties": {
      "billing": { "$ref": "#/components/schemas/Address" },
      "shipping": { "$ref": "#%2fcomponents/schemas/%41ddress" },
    },
  }
  let address : Json = {
    "type": "object",
    "required": ["zone"],
    "properties": { "zone": { "$ref": "#/components/schemas/Zone" } },
  }
  let old = openapi_with_components(payload, {
    "Address": address,
    "Zone": { "type": "string", "enum": ["north", "south"] },
  })
  let next = openapi_with_components(payload, {
    "Address": address,
    "Zone": { "type": "string", "const": "north" },
  })
  assert_eq(
    compare_openapi(old, next, "/orders", "post", Request).to_json(),
    (
      {
        "status": "incompatible",
        "witness": {
          "billing": { "zone": "south" },
          "shipping": { "zone": "north" },
        },
      } : Json),
  )
  assert_eq(
    compare_openapi(next, old, "/orders", "post", Request).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "resolves annotated schema references and checks their target rules" {
  let payload : Json = {
    "type": "object",
    "required": ["status"],
    "properties": {
      "status": {
        "$ref": "#/components/schemas/Status",
        "description": "Order status",
      },
    },
  }
  let old = openapi_with_components(payload, {
    "Status": { "type": "string", "enum": ["paid", "pending"] },
  })
  let next = openapi_with_components(payload, {
    "Status": { "type": "string", "enum": ["paid"] },
  })
  assert_eq(
    compare_openapi_detailed(old, next, "/orders", "post", Request).to_json(),
    (
      {
        "status": "incompatible",
        "witness": { "status": "pending" },
        "diagnostic": { "instancePath": "/status", "keyword": "enum" },
      } : Json),
  )
  assert_eq(
    compare_openapi(next, old, "/orders", "post", Request).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "resolves local references in integer composition and additional property schemas" {
  let payload : Json = {
    "type": "object",
    "required": ["quantity"],
    "properties": {
      "quantity": {
        "type": "integer",
        "anyOf": [
          { "$ref": "#/components/schemas/Quantity" },
          {
            "allOf": [
              { "$ref": "#/components/schemas/Other" },
              { "minimum": 8 },
            ],
          },
        ],
      },
    },
    "additionalProperties": { "$ref": "#/components/schemas/Other" },
  }
  let old = openapi_with_components(payload, {
    "Quantity": { "type": "integer", "minimum": 1, "maximum": 2 },
    "Other": { "type": "integer", "const": 9 },
  })
  let next = openapi_with_components(payload, {
    "Quantity": { "type": "integer", "minimum": 1, "maximum": 2 },
    "Other": { "type": "integer", "const": 8 },
  })
  assert_eq(
    compare_openapi(old, next, "/orders", "post", Request).to_json(),
    ({ "status": "incompatible", "witness": { "quantity": 9 } } : Json),
  )
  let only_extras : Json = {
    "type": "object",
    "additionalProperties": { "$ref": "#/components/schemas/Other" },
  }
  assert_eq(
    compare_openapi(
      openapi_with_components(only_extras, {
        "Other": { "type": "integer", "const": 9 },
      }),
      openapi_with_components(only_extras, {
        "Other": { "type": "integer", "const": 8 },
      }),
      "/orders",
      "post",
      Request,
    ).to_json(),
    ({ "status": "incompatible", "witness": { "extra": 9 } } : Json),
  )
}

///|
test "does not interpret reference-shaped enum data as a schema" {
  let old : Json = {
    "type": "object",
    "required": ["$ref"],
    "properties": {
      "$ref": {
        "type": "string",
        "enum": ["ok", { "$ref": "https://example.com/value" }],
      },
    },
  }
  let next : Json = {
    "type": "object",
    "required": ["$ref"],
    "properties": { "$ref": { "type": "string", "const": "ok" } },
  }
  assert_eq(
    compare_openapi(
      make_openapi(old),
      make_openapi(next),
      "/orders",
      "post",
      Request,
    ).to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "declines cycles through object fields and reports the component" {
  let node : Json = {
    "type": "object",
    "properties": { "child": { "$ref": "#%2fcomponents/schemas/%4eode" } },
  }
  let document = openapi_with_components(
    { "$ref": "#/components/schemas/Node" },
    { "Node": node },
  )
  match compare_openapi(document, document, "/orders", "post", Request) {
    Unknown(reason) => {
      assert_true(reason.contains("cyclic"))
      assert_true(reason.contains("Node"))
    }
    _ => fail("expected a cycle diagnostic")
  }
}

///|
test "declines nested references with an external target, a sibling or a changed base" {
  let old = make_openapi({ "type": "object" })
  let invalid : Array[Json] = [
    { "$ref": "https://example.com/quantity" },
    { "$ref": "#/components/schemas/Missing" },
    { "$ref": "#/components/schemas/Quantity", "minimum": 3 },
    { "$ref": "#/components/schemas/Quantity", "description": false },
    {
      "$ref": "#/components/schemas/Quantity",
      "$schema": "https://json-schema.org/draft/2020-12/schema",
    },
    {
      "type": "object",
      "$id": "https://example.com/new-base",
      "properties": { "quantity": { "$ref": "#/components/schemas/Quantity" } },
    },
  ]
  for field in invalid {
    let next = openapi_with_components(
      { "type": "object", "properties": { "value": field } },
      { "Quantity": { "type": "integer" } },
    )
    match compare_openapi(old, next, "/orders", "post", Request) {
      Unknown(_) => ()
      _ => fail("expected an unsupported nested reference")
    }
  }
}

///|
test "bounds repeated reference expansion even without a cycle" {
  let schemas : Map[String, Json] = {
    "Level0": { "type": "integer", "const": 1 },
  }
  for level in 1..<=16 {
    let child : Json = {
      "$ref": Json::string("#/components/schemas/Level\{level - 1}"),
    }
    schemas["Level\{level}"] = {
      "type": "object",
      "properties": { "a": child, "b": child },
    }
  }
  let document = openapi_with_components(
    { "$ref": "#/components/schemas/Level16" },
    schemas,
  )
  match compare_openapi(document, document, "/orders", "post", Request) {
    Unknown(reason) => assert_true(reason.contains("expansion limit"))
    _ => fail("expected the reference expansion limit")
  }
}

///|
test "counts large repeated enum lists against the expansion limit" {
  let entries : Array[Json] = []
  for index in 0..<2048 {
    entries.push(Json::number(index.to_double()))
  }
  let fields : Map[String, Json] = Map([])
  for index in 0..<17 {
    fields["choice\{index}"] = { "$ref": "#/components/schemas/Allowed" }
  }
  let document = openapi_with_components(
    { "type": "object", "properties": Json::object(fields) },
    { "Allowed": { "type": "integer", "enum": Json::array(entries) } },
  )
  match compare_openapi(document, document, "/orders", "post", Request) {
    Unknown(reason) => assert_true(reason.contains("expansion limit"))
    _ => fail("expected repeated enum values to consume the expansion budget")
  }
}

///|
test "bounds interval expansion after a reference has been resolved" {
  let entries : Array[Json] = []
  for index in 0..<512 {
    entries.push(Json::number(index.to_double()))
  }
  let branches : Array[Json] = []
  for _ in 0..<130 {
    branches.push(Json::boolean(true))
  }
  let document = openapi_with_components(
    { "$ref": "#/components/schemas/Counts" },
    {
      "Counts": {
        "type": "integer",
        "enum": Json::array(entries),
        "anyOf": Json::array(branches),
      },
    },
  )
  let target = make_openapi({ "type": "integer" })
  match compare_openapi(document, target, "/orders", "post", Request) {
    Unknown(reason) => assert_true(reason.contains("integer solver work limit"))
    _ => fail("expected the integer solver work limit")
  }
}

///|
test "counts strings reused through references against the expansion limit" {
  let fields : Map[String, Json] = Map([])
  for index in 0..<17 {
    fields["value\{index}"] = { "$ref": "#/components/schemas/Name" }
  }
  let text = String::make(32768, 'x')
  let document = openapi_with_components(
    { "type": "object", "properties": Json::object(fields) },
    { "Name": { "type": "string", "const": Json::string(text) } },
  )
  match compare_openapi(document, document, "/orders", "post", Request) {
    Unknown(reason) => assert_true(reason.contains("expansion limit"))
    _ => fail("expected repeated strings to consume the expansion budget")
  }
}

///|
test "bounds repeated comparisons with a shared additional property schema" {
  let properties : Map[String, Json] = Map([])
  let shared_properties : Map[String, Json] = Map([])
  for index in 0..<600 {
    properties["item\{index}"] = { "type": "object" }
    shared_properties["field\{index}"] = Json::boolean(true)
  }
  let source = make_openapi({
    "type": "object",
    "properties": Json::object(properties),
    "additionalProperties": false,
  })
  let target = openapi_with_components(
    {
      "type": "object",
      "additionalProperties": { "$ref": "#/components/schemas/Shared" },
    },
    {
      "Shared": {
        "type": "object",
        "properties": Json::object(shared_properties),
      },
    },
  )
  match compare_openapi(source, target, "/orders", "post", Request) {
    Unknown(reason) => assert_true(reason.contains("comparison work limit"))
    _ => fail("expected the comparison work limit")
  }
}

///|
test "counts long property names reused during comparison" {
  let long_names : Map[String, Json] = Map([])
  long_names[String::make(32768, 'x')] = Json::boolean(true)
  let source = make_openapi({
    "type": "object",
    "additionalProperties": {
      "type": "object",
      "properties": Json::object(long_names),
    },
  })
  let target_properties : Map[String, Json] = Map([])
  for index in 0..<130 {
    target_properties["value\{index}"] = {
      "$ref": "#/components/schemas/AnyObject",
    }
  }
  let target = openapi_with_components(
    { "type": "object", "properties": Json::object(target_properties) },
    { "AnyObject": { "type": "object" } },
  )
  match compare_openapi(source, target, "/orders", "post", Request) {
    Unknown(reason) => assert_true(reason.contains("comparison work limit"))
    _ =>
      fail(
        "expected repeated long property names to consume the comparison budget",
      )
  }
}
