///|
/// The direction is inferred from whether a request or response is checked.
pub(all) enum Payload {
  Request
  Response(String)
}

///|
fn openapi_member(value : Json, key : String) -> Json raise SchemaIssue {
  match value {
    Object(fields) => {
      if fields.contains("$ref") {
        raise Unsupported("OpenAPI references are not resolved")
      }
      match fields.get(key) {
        Some(child) => child
        None => raise Unsupported("missing OpenAPI entry: \{key}")
      }
    }
    _ => raise Unsupported("expected an OpenAPI object before \{key}")
  }
}

///|
fn extract_payload(
  document : String,
  path : String,
  http_method : String,
  payload : Payload,
  label : String,
) -> Json raise SchemaIssue {
  try {
    let root = parse_document(document, "document")
    match openapi_member(root, "openapi") {
      String(version) if version.has_prefix("3.1.") => ()
      _ => raise Unsupported("expected an OpenAPI 3.1 document")
    }
    if root is Object(fields) {
      match fields.get("jsonSchemaDialect") {
        None
        | Some(String("https://spec.openapis.org/oas/3.1/dialect/base"))
        | Some(String("https://json-schema.org/draft/2020-12/schema")) => ()
        _ => raise Unsupported("unsupported OpenAPI jsonSchemaDialect")
      }
    }
    let path_item = openapi_member(openapi_member(root, "paths"), path)
    let operation = openapi_member(path_item, http_method)
    let body = match payload {
      Request => openapi_member(operation, "requestBody")
      Response(code) =>
        openapi_member(openapi_member(operation, "responses"), code)
    }
    let content = openapi_member(body, "content")
    openapi_member(openapi_member(content, "application/json"), "schema")
  } catch {
    Unsupported(reason) => raise Unsupported("\{label}: \{reason}")
  }
}

///|
/// Compare one inline application/json payload schema in two OpenAPI 3.1
/// documents. Request inclusion is old-to-new, and response inclusion is
/// new-to-old for the selected status code.
pub fn compare_openapi(
  old_document : String,
  new_document : String,
  path : String,
  http_method : String,
  payload : Payload,
) -> Verdict {
  try {
    let old = extract_payload(
      old_document, path, http_method, payload, "old document",
    )
    let next = extract_payload(
      new_document, path, http_method, payload, "new document",
    )
    match payload {
      Request => compare_values(old, next)
      Response(_) => compare_values(next, old)
    }
  } catch {
    Unsupported(reason) => Unknown(reason)
  }
}
