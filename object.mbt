///|
priv struct ObjectShape {
  required : Map[String, Unit]
  properties : Map[String, CompiledSchema]
  additional : CompiledSchema
}

///|
fn compile_object(
  fields : Map[String, Json],
  depth : Int32,
) -> ObjectShape raise SchemaIssue {
  let required : Map[String, Unit] = Map([])
  let properties : Map[String, CompiledSchema] = Map([])
  let mut additional = AnyValue
  for key, value in fields {
    match (key, value) {
      ("type", _) => ()
      ("required", Array(items)) =>
        for item in items {
          match item {
            String(name) if !required.contains(name) => required[name] = ()
            _ =>
              raise Unsupported("required must contain unique property names")
          }
        }
      ("required", _) => raise Unsupported("required must be an array")
      ("properties", Object(items)) =>
        for name, schema in items {
          properties[name] = compile_shape(schema, depth + 1) catch {
            Unsupported(reason) =>
              raise Unsupported("property \{name}: \{reason}")
          }
        }
      ("properties", _) => raise Unsupported("properties must be an object")
      ("additionalProperties", schema) =>
        additional = compile_shape(schema, depth + 1) catch {
          Unsupported(reason) =>
            raise Unsupported("additionalProperties: \{reason}")
        }
      _ => check_annotation(key, value)
    }
  }
  { required, properties, additional, }
}

///|
fn ObjectShape::property(self : ObjectShape, name : String) -> CompiledSchema {
  self.properties.get(name).unwrap_or(self.additional)
}

///|
fn object_example(shape : ObjectShape) -> Map[String, Json]? {
  let payload : Map[String, Json] = Map([])
  for name, _ in shape.required {
    match find_witness(shape.property(name), NoValue) {
      Some(value) => payload[name] = value
      None => return None
    }
  }
  Some(payload)
}

///|
fn object_witness(source : ObjectShape, target : ObjectShape) -> Json? {
  guard object_example(source) is Some(payload) else { return None }

  // This payload contains only the required source properties. Each further
  // step changes one property, because the supported field rules are independent.
  for name, _ in target.required {
    if !payload.contains(name) {
      return Some(Json::object(payload))
    }
  }

  let names : Map[String, Unit] = Map([])
  for name, _ in source.properties {
    names[name] = ()
  }
  for name, _ in target.properties {
    names[name] = ()
  }
  for name, _ in source.required {
    names[name] = ()
  }
  for name, _ in names {
    if find_witness(source.property(name), target.property(name)) is Some(value) {
      payload[name] = value
      return Some(Json::object(payload))
    }
  }

  if find_witness(source.additional, target.additional) is Some(value) {
    let mut name = "extra"
    let mut suffix = 2
    while names.contains(name) {
      name = "extra\{suffix}"
      suffix += 1
    }
    payload[name] = value
    return Some(Json::object(payload))
  }
  None
}
