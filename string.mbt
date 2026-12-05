///|
fn compile_string(fields : Map[String, Json]) -> Domain raise SchemaIssue {
  let mut values = None
  let mut constant = None
  for key, value in fields {
    match key {
      "type" => ()
      "enum" => values = Some(nonempty_array(value, key))
      "const" => constant = Some(value)
      _ => check_annotation(key, value)
    }
  }
  let candidates = match (values, constant) {
    (Some(items), _) => items
    (None, Some(value)) => [value]
    (None, None) => raise Unsupported("string schemas require enum or const")
  }
  let result = []
  for candidate in candidates {
    if candidate is String(text) && constant.unwrap_or(candidate) == candidate {
      result.push(text)
    }
  }
  Strings(result)
}
