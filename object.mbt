///|
priv struct ObjectShape {
  required : Map[String, Unit]
  properties : Map[String, CompiledSchema]
  additional : CompiledSchema
  inhabited : Bool
}

///|
fn compile_object(
  fields : Map[String, Json],
  depth : Int32,
) -> ObjectShape raise SchemaIssue {
  let required : Map[String, Unit] = Map([])
  let properties : Map[String, CompiledSchema] = Map([])
  let mut additional = all_values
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
  let mut inhabited = true
  for name, _ in required {
    if !has_value(properties.get(name).unwrap_or(additional)) {
      inhabited = false
      break
    }
  }
  { required, properties, additional, inhabited, }
}

///|
fn ObjectShape::property(self : ObjectShape, name : String) -> CompiledSchema {
  self.properties.get(name).unwrap_or(self.additional)
}

///|
fn render_object(
  shape : ObjectShape,
  replacement : (String, Witness)?,
  budget : Ref[Int32],
) -> Json raise SchemaIssue {
  let payload : Map[String, Json] = Map([])
  let replaced_name = replacement.map(pair => pair.0)
  for name, _ in shape.required {
    if replaced_name == Some(name) {
      continue
    }
    spend_output_budget(budget, name.length())
    match find_witness(shape.property(name), empty_value_set) {
      Some(value) => payload[name] = render_witness(value, budget)
      None =>
        raise Unsupported("cannot render a witness for an empty object schema")
    }
  }
  if replacement is Some((name, value)) {
    spend_output_budget(budget, name.length())
    payload[name] = render_witness(value, budget)
  }
  Json::object(payload)
}

///|
fn object_witness(source : ObjectShape, target : ObjectShape) -> Witness? {
  if !source.inhabited {
    return None
  }
  if !target.inhabited {
    return Some(ObjectWitness(source, None))
  }

  // A source object containing only its required names already misses this
  // target requirement. Further checks compare independent property rules.
  for name, _ in target.required {
    if !source.required.contains(name) {
      return Some(ObjectWitness(source, None))
    }
  }

  let names : Map[String, Unit] = Map([])
  for name, _ in source.properties {
    names[name] = ()
  }
  for name, _ in target.properties {
    names[name] = ()
  }
  for name, _ in names {
    if find_witness(source.property(name), target.property(name)) is Some(value) {
      return Some(ObjectWitness(source, Some((name, value))))
    }
  }

  if find_witness(source.additional, target.additional) is Some(value) {
    // Outside the declared names there is just one pair of rules to compare.
    for name, _ in source.required {
      if !names.contains(name) {
        return Some(ObjectWitness(source, Some((name, value))))
      }
    }
    let mut name = "extra"
    let mut suffix = 2
    while names.contains(name) {
      name = "extra\{suffix}"
      suffix += 1
    }
    return Some(ObjectWitness(source, Some((name, value))))
  }
  None
}
