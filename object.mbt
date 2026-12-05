///|
fn compile_object(
  fields : Map[String, Json],
) -> CompiledSchema raise SchemaIssue {
  let mut allow_extra = true
  for key, value in fields {
    match key {
      "type" | "properties" | "required" => ()
      "additionalProperties" =>
        match value {
          True => ()
          False => allow_extra = false
          _ => raise Unsupported("additionalProperties must be boolean")
        }
      _ => check_annotation(key, value)
    }
  }
  let field = match fields.get("required") {
    Some(Array([String(name)])) => name
    _ => raise Unsupported("object schemas must require exactly one property")
  }
  let property = match fields.get("properties") {
    Some(Object(properties)) if properties.length() == 1 =>
      match properties.get(field) {
        Some(property) => property
        None => raise Unsupported("the required property must be declared")
      }
    _ => raise Unsupported("object schemas must declare exactly one property")
  }
  {
    field: Some(field),
    domain: compile_scalar(schema_fields(property)),
    allow_extra,
  }
}

///|
fn wrap_witness(
  value : Json,
  field : String?,
  add_extra~ : Bool = false,
) -> Json {
  match field {
    None => value
    Some(field) => {
      let obj : Map[String, Json] = Map([])
      obj[field] = value
      if add_extra {
        let extra = if field == "extra" { "extra2" } else { "extra" }
        obj[extra] = Json::null()
      }
      Json::object(obj)
    }
  }
}
