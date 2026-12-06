///|
fn prepare_openapi_discovery(
  document : String,
  label : String,
) -> (Json, Map[String, Json]) raise SchemaIssue {
  let root = match prepare_openapi(document, label) {
    ParsedOpenApi(root) => root
    InvalidOpenApi(reason) => raise Unsupported(reason)
  }
  guard root is Object(fields) else {
    raise Unsupported("\{label}: expected an OpenAPI document object")
  }
  match fields.get("paths") {
    None => (root, Map([]))
    Some(Object(paths)) if !paths.contains("$ref") => (root, paths)
    _ => raise Unsupported("\{label}: expected an OpenAPI paths object")
  }
}

///|
fn has_json_payload_schema(
  root : Json,
  operation : Json,
  payload : Payload,
) -> Bool {
  try {
    match extract_json_payload_schema(root, operation, payload) {
      Object(_) | True | False => true
      _ => false
    }
  } catch {
    Unsupported(_) => false
  }
}

///|
fn shared_operation_payloads(
  old_root : Json,
  new_root : Json,
  old_operation : Json,
  new_operation : Json,
) -> Array[Payload] {
  let payloads = []
  if has_json_payload_schema(old_root, old_operation, Request) &&
    has_json_payload_schema(new_root, new_operation, Request) {
    payloads.push(Request)
  }
  if old_operation is Object(fields) &&
    fields.get("responses") is Some(Object(responses)) {
    let statuses = responses.keys().filter(is_response_status).to_array()
    statuses.sort_by(String::lexical_compare)
    for status in statuses {
      let payload = Response(status)
      if has_json_payload_schema(old_root, old_operation, payload) &&
        has_json_payload_schema(new_root, new_operation, payload) {
        payloads.push(payload)
      }
    }
  }
  payloads
}

///|
/// Discover shared application/json payload schemas in two OpenAPI 3.1
/// documents. Paths, methods, and response status keys are sorted, with
/// requests before responses for each operation. Schema references are
/// resolved during comparison.
pub fn discover_openapi_checks(
  old_document : String,
  new_document : String,
) -> Result[Array[OpenApiCheck], String] {
  try {
    let (old_root, old_paths) = prepare_openapi_discovery(
      old_document, "old document",
    )
    let (new_root, new_paths) = prepare_openapi_discovery(
      new_document, "new document",
    )
    let paths = old_paths
      .keys()
      .filter(path => path.has_prefix("/") && new_paths.contains(path))
      .to_array()
    paths.sort_by(String::lexical_compare)
    let checks = []
    for path in paths {
      guard old_paths.get(path) is Some(Object(old_methods)) &&
        new_paths.get(path) is Some(Object(new_methods)) &&
        !old_methods.contains("$ref") &&
        !new_methods.contains("$ref") else {
        continue
      }
      for http_method in openapi_methods {
        guard old_methods.get(http_method) is Some(old_operation) &&
          new_methods.get(http_method) is Some(new_operation) else {
          continue
        }
        for
          payload in shared_operation_payloads(
            old_root, new_root, old_operation, new_operation,
          ) {
          checks.push({ path, http_method, payload, })
        }
      }
    }
    Ok(checks)
  } catch {
    Unsupported(reason) => Err(reason)
  }
}
