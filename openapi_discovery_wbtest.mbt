///|
fn discovery_payload(schema : Json) -> Json {
  { "content": { "application/json": { "schema": schema } } }
}

///|
fn discovery_fixture(paths : Json) -> String {
  ({ "openapi": "3.1.0", "paths": paths } : Json).stringify()
}

///|
fn check_selectors(checks : Array[OpenApiCheck]) -> Array[String] {
  checks.map(check => {
    let payload = match check.payload {
      Request => "request"
      Response(status) => status
    }
    "\{check.path} \{check.http_method} \{payload}"
  })
}

///|
test "discovers only shared JSON payloads in selector order" {
  let json = discovery_payload({ "type": "integer" })
  let boolean = discovery_payload(false)
  let other_media : Json = {
    "content": { "application/json; charset=utf-8": { "schema": true } },
  }
  let old = discovery_fixture({
    "/z": { "trace": { "responses": { "200": json } } },
    "/old-only": { "get": { "responses": { "200": json } } },
    "/orders": {
      "post": {
        "requestBody": json,
        "responses": {
          "default": json,
          "x-example": json,
          "400": json,
          "203": json,
          "2XX": boolean,
          "201": json,
          "200": json,
        },
      },
      "get": { "responses": { "200": json } },
      "head": { "responses": { "200": json } },
      "GET": { "responses": { "200": json } },
    },
    "invalid-path": { "get": { "responses": { "200": json } } },
  })
  let next = discovery_fixture({
    "/new-only": { "get": { "responses": { "200": json } } },
    "/z": { "trace": { "responses": { "200": json } } },
    "/orders": {
      "post": {
        "requestBody": boolean,
        "responses": {
          "default": json,
          "201": json,
          "2XX": json,
          "203": { "content": { "application/json": { "schema": null } } },
          "400": other_media,
          "204": json,
          "x-example": json,
        },
      },
      "get": { "responses": { "200": json } },
      "put": { "responses": { "200": json } },
      "GET": { "responses": { "200": json } },
    },
    "invalid-path": { "get": { "responses": { "200": json } } },
  })
  guard discover_openapi_checks(old, next) is Ok(checks) else {
    fail("expected discovery to accept both documents")
  }
  assert_eq(check_selectors(checks), [
    "/orders get 200", "/orders post request", "/orders post 201", "/orders post 2XX",
    "/orders post default", "/z trace 200",
  ])
}

///|
test "follows payload references and leaves schema references to comparison" {
  let json = discovery_payload(true)
  let old : Json = {
    "openapi": "3.1.0",
    "paths": {
      "/orders": {
        "post": {
          "requestBody": { "$ref": "#/components/requestBodies/Alias" },
          "responses": {
            "201": { "$ref": "#/components/responses/Created" },
            "202": { "$ref": "#/components/responses/Missing" },
          },
        },
      },
      "/ref": {
        "$ref": "#/components/pathItems/Elsewhere",
        "get": { "responses": { "200": json } },
      },
    },
    "components": {
      "requestBodies": {
        "Alias": { "$ref": "#/components/requestBodies/Order" },
        "Order": discovery_payload({ "$ref": "#/components/schemas/Missing" }),
      },
      "responses": { "Created": json },
      "schemas": {},
    },
  }
  let next = discovery_fixture({
    "/orders": {
      "post": { "requestBody": json, "responses": { "201": json, "202": json } },
    },
    "/ref": { "get": { "responses": { "200": json } } },
  })
  let old = old.stringify()
  guard discover_openapi_checks(old, next) is Ok(checks) else {
    fail("expected discovery to accept supported component references")
  }
  assert_eq(check_selectors(checks), [
    "/orders post request", "/orders post 201",
  ])
  match compare_openapi_batch(old, next, checks) {
    [Unknown(reason), Compatible] => assert_true(reason.contains("Missing"))
    _ => fail("expected comparison to diagnose the missing schema reference")
  }
}

///|
test "reports invalid documents while accepting omitted paths" {
  let no_paths =
    #|{"openapi":"3.1.0"}
  let invalid_paths =
    #|{"openapi":"3.1.0","paths":[]}
  match discover_openapi_checks(no_paths, no_paths) {
    Ok(checks) => assert_true(checks.is_empty())
    Err(reason) => fail(reason)
  }
  match discover_openapi_checks(no_paths, invalid_paths) {
    Err(reason) => {
      assert_true(reason.contains("new document"))
      assert_true(reason.contains("paths"))
    }
    Ok(_) => fail("expected a paths object error")
  }
  match discover_openapi_checks("{", no_paths) {
    Err(reason) => assert_true(reason.contains("old document"))
    Ok(_) => fail("expected a JSON parse error")
  }
}
