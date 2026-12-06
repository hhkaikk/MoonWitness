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
  integer_work : Ref[Int32],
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
          properties[name] = compile_shape(schema, depth + 1, integer_work) catch {
            Unsupported(reason) =>
              raise Unsupported("property \{name}: \{reason}")
          }
        }
      ("properties", _) => raise Unsupported("properties must be an object")
      ("additionalProperties", schema) =>
        additional = compile_shape(schema, depth + 1, integer_work) catch {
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
    match example_witness(shape.property(name)) {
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
fn object_witness(
  source : ObjectShape,
  target : ObjectShape,
  work : Ref[Int32],
) -> Witness? raise SchemaIssue {
  if !source.inhabited {
    return None
  }
  if !target.inhabited {
    return Some(ObjectWitness(source, None))
  }

  // A source object containing only its required names already misses this
  // target requirement. Further checks compare independent property rules.
  spend_comparison_work(work, 1)
  spend_comparison_work(work, target.required.length())
  for name, _ in target.required {
    spend_comparison_work(work, name.length() / 16)
    if !source.required.contains(name) {
      return Some(ObjectWitness(source, None))
    }
  }

  spend_comparison_work(work, source.properties.length())
  spend_comparison_work(work, target.properties.length())
  let names : Map[String, Unit] = Map([])
  for name, _ in source.properties {
    spend_comparison_work(work, name.length() / 16)
    names[name] = ()
  }
  for name, _ in target.properties {
    spend_comparison_work(work, name.length() / 16)
    names[name] = ()
  }
  let mut oversized = None
  for name, _ in names {
    if find_witness(source.property(name), target.property(name), work)
      is Some(value) {
      let candidate = ObjectWitness(source, Some((name, value)))
      if witness_size_floor(candidate) <= output_size_limit.to_int64() {
        return Some(candidate)
      }
      oversized = Some(candidate)
    }
  }

  if find_witness(source.additional, target.additional, work) is Some(value) {
    spend_comparison_work(work, source.required.length())
    // Outside the declared names there is just one pair of rules to compare.
    for name, _ in source.required {
      spend_comparison_work(work, name.length() / 16)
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
  oversized
}
