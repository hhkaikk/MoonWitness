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
        raise Unsupported("unsupported OpenAPI reference at this location")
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
fn component_name(
  reference : String,
  group : String,
) -> String raise SchemaIssue {
  let prefix = "#/components/\{group}/"
  match reference.strip_prefix(prefix) {
    Some(name) if !name.is_empty() &&
      name
      .iter()
      .all(ch => {
        ('A' <= ch && ch <= 'Z') ||
        ('a' <= ch && ch <= 'z') ||
        ('0' <= ch && ch <= '9') ||
        ch == '_' ||
        ch == '-' ||
        ch == '.'
      }) => name.to_owned()
    _ => raise Unsupported("expected a local OpenAPI reference under \{prefix}")
  }
}

///|
fn resolve_component(
  root : Json,
  value : Json,
  group : String,
) -> Json raise SchemaIssue {
  let mut current = value
  let seen : Map[String, Unit] = Map([])
  while current is Object(fields) && fields.get("$ref") is Some(reference) {
    if fields.length() != 1 {
      raise Unsupported(
        "OpenAPI references with sibling keywords are unsupported",
      )
    }
    let name = match reference {
      String(reference) => component_name(reference, group)
      _ => raise Unsupported("OpenAPI $ref must be a string")
    }
    if seen.contains(name) {
      raise Unsupported("cyclic OpenAPI reference: \{group}/\{name}")
    }
    seen[name] = ()
    let components = openapi_member(root, "components")
    current = openapi_member(openapi_member(components, group), name)
  }
  current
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
      Request =>
        resolve_component(
          root,
          openapi_member(operation, "requestBody"),
          "requestBodies",
        )
      Response(code) =>
        resolve_component(
          root,
          openapi_member(openapi_member(operation, "responses"), code),
          "responses",
        )
    }
    let content = openapi_member(body, "content")
    let schema = openapi_member(
      openapi_member(content, "application/json"),
      "schema",
    )
    resolve_component(root, schema, "schemas")
  } catch {
    Unsupported(reason) => raise Unsupported("\{label}: \{reason}")
  }
}

///|
/// Compare one application/json payload schema in two OpenAPI 3.1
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
