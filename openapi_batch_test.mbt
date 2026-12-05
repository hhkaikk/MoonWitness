///|
fn order_document(maximum : Int32) -> String {
  let schema : Json = {
    "type": "integer",
    "minimum": 1,
    "maximum": Json::number(maximum.to_double()),
  }
  let content : Json = { "application/json": { "schema": schema } }
  let document : Json = {
    "openapi": "3.1.0",
    "paths": {
      "/orders": {
        "post": {
          "requestBody": { "content": content },
          "responses": {
            "201": { "content": content },
            "2XX": { "content": content },
            "default": { "content": content },
            "x-example": { "content": content },
          },
        },
      },
    },
  }
  document.stringify()
}

///|
test "does not select response extensions as valid status keys" {
  let document = order_document(50)
  let checks : Array[@moonwitness.OpenApiCheck] = [
    { path: "/orders", http_method: "post", payload: Response("x-example"), },
    { path: "/orders", http_method: "post", payload: Response("2XX"), },
    { path: "/orders", http_method: "post", payload: Response("default"), },
  ]
  let results = @moonwitness.compare_openapi_batch(document, document, checks)
  match (results[0], results[1], results[2]) {
    (Unknown(reason), Compatible, Compatible) =>
      assert_true(reason.contains("response status"))
    _ =>
      fail(
        "expected the extension to remain unknown and valid selectors to work",
      )
  }
}

///|
test "public batch API preserves order and isolates per-payload outcomes" {
  let old = order_document(100)
  let next = order_document(50)
  let checks : Array[@moonwitness.OpenApiCheck] = [
    { path: "/orders", http_method: "post", payload: Request, },
    { path: "/missing", http_method: "post", payload: Request, },
    { path: "/orders", http_method: "post", payload: Response("201"), },
    { path: "/orders", http_method: "post", payload: Response("404"), },
  ]
  let results = @moonwitness.compare_openapi_batch(old, next, checks)
  assert_eq(results.length(), checks.length())
  for index, check in checks {
    assert_eq(
      results[index].to_json(),
      @moonwitness.compare_openapi(
        old,
        next,
        check.path,
        check.http_method,
        check.payload,
      ).to_json(),
    )
  }
  assert_eq(
    results[0].to_json(),
    ({ "status": "incompatible", "witness": 51 } : Json),
  )
  assert_eq(results[2].to_json(), ({ "status": "compatible" } : Json))
}

///|
test "batch API preserves document error precedence and accepts no requested checks" {
  let checks : Array[@moonwitness.OpenApiCheck] = [
    { path: "/orders", http_method: "post", payload: Request, },
    { path: "/missing", http_method: "post", payload: Request, },
  ]
  let old = order_document(50)
  let results = @moonwitness.compare_openapi_batch(old, "{", checks)
  match (results[0], results[1]) {
    (Unknown(next), Unknown(old)) => {
      assert_true(next.contains("new document"))
      assert_true(old.contains("old document: missing OpenAPI entry"))
    }
    _ => fail("expected two check-specific errors")
  }
  assert_eq(@moonwitness.compare_openapi_batch("{", "{", []).length(), 0)
}
