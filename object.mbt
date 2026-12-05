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
  let property = schema_fields(property)
  if property.get("type") != Some(Json::string("integer")) {
    raise Unsupported("the required property must have explicit type integer")
  }
  {
    field: Some(field),
    intervals: compile_integer(property, { lower: None, upper: None, }),
    allow_extra,
  }
}

///|
fn wrap_witness(
  value : Int64,
  field : String?,
  add_extra~ : Bool = false,
) -> Json {
  let integer = Json::number(value.to_double())
  match field {
    None => integer
    Some(field) => {
      let obj : Map[String, Json] = Map([])
      obj[field] = integer
      if add_extra {
        let extra = if field == "extra" { "extra2" } else { "extra" }
        obj[extra] = Json::null()
      }
      Json::object(obj)
    }
  }
}
