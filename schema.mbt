///|
/// Inclusion is directional: all values accepted by the source must be
/// accepted by the target.
pub(all) enum Verdict {
  Compatible
  Incompatible(Json)
  Unknown(String)
}

///|
pub fn Verdict::to_json(self : Verdict) -> Json {
  match self {
    Compatible => { "status": "compatible" }
    Incompatible(witness) => { "status": "incompatible", "witness": witness }
    Unknown(reason) => { "status": "unknown", "reason": Json::string(reason) }
  }
}

///|
priv suberror SchemaIssue {
  Unsupported(String)
}

///|
fn parse_document(text : String, label : String) -> Json raise SchemaIssue {
  @json.parse(text, reject_duplicate_keys=true, preserve_number_repr=true) catch {
    error => raise Unsupported("\{label}: invalid JSON: \{error}")
  }
}

///|
fn check_annotation(key : String, value : Json) -> Unit raise SchemaIssue {
  match (key, value) {
    ("title" | "description" | "$comment", String(_)) => ()
    ("$schema", String("https://json-schema.org/draft/2020-12/schema")) => ()
    ("$schema", String("https://spec.openapis.org/oas/3.1/dialect/base")) => ()
    _ => raise Unsupported("unsupported schema keyword or value: \{key}")
  }
}

///|
priv struct IntegerConstraints {
  lower : Int64?
  upper : Int64?
  values : Array[Interval]?
}

///|
priv enum CompiledSchema {
  AnyValue
  NoValue
  Scalar(Domain)
  Record(ObjectShape)
}

///|
priv enum Witness {
  Literal(Json)
  ObjectWitness(ObjectShape, (String, Witness)?)
}

///|
priv enum Domain {
  Integers(Array[Interval])
  Strings(Array[String])
}

///|
let integer_literal_limit : Int64 = 9007199254740991L

///|
fn integer_literal(value : Json, keyword : String) -> Int64 raise SchemaIssue {
  let raw = match value {
    Number(_, repr=Some(raw)) => raw
    _ => raise Unsupported("\{keyword} requires an integer literal")
  }
  let number = @string.parse_int64(raw) catch {
    _ => raise Unsupported("\{keyword} requires an integer literal")
  }
  if number < -integer_literal_limit || number > integer_literal_limit {
    raise Unsupported("\{keyword} exceeds the exact integer range")
  }
  number
}

///|
fn nonempty_array(
  value : Json,
  keyword : String,
) -> Array[Json] raise SchemaIssue {
  match value {
    Array(items) if !items.is_empty() => items
    _ => raise Unsupported("\{keyword} requires a nonempty array")
  }
}

///|
fn integer_intervals(constraints : IntegerConstraints) -> Array[Interval] {
  // Supported assertions treat each outer tail uniformly.
  let lower = constraints.lower.unwrap_or(-integer_literal_limit - 1L)
  let upper = constraints.upper.unwrap_or(integer_literal_limit + 1L)
  match constraints.values {
    Some(members) =>
      members.filter(interval => {
        lower <= interval.lower && interval.upper <= upper
      })
    None if lower <= upper => [{ lower, upper, }]
    None => []
  }
}

///|
fn compile_integer_branch(
  value : Json,
  constraints : IntegerConstraints,
  depth : Int32,
) -> Array[Interval] raise SchemaIssue {
  match value {
    False => []
    True => integer_intervals(constraints)
    Object(fields) => compile_integer(fields, constraints, depth)
    _ => raise Unsupported("expected an integer subschema or boolean")
  }
}

///|
fn restrict_integer_values(
  inherited : Array[Interval]?,
  items : Array[Json],
  keyword : String,
) -> Array[Interval] raise SchemaIssue {
  let singletons = []
  for item in items {
    if item is Number(_, repr=_) {
      let value = integer_literal(item, keyword)
      singletons.push({ lower: value, upper: value, })
    }
  }
  match inherited {
    Some(values) => intersect_intervals(values, singletons)
    None => singletons
  }
}

///|
fn compile_integer(
  fields : Map[String, Json],
  inherited : IntegerConstraints,
  depth : Int32,
) -> Array[Interval] raise SchemaIssue {
  if depth > 64 {
    raise Unsupported("integer schema exceeds the composition depth limit")
  }
  let mut lower = inherited.lower
  let mut upper = inherited.upper
  let mut values = inherited.values
  let mut branches = None
  let mut conjuncts = []
  for key, value in fields {
    match key {
      "type" =>
        if value != Json::string("integer") {
          raise Unsupported("integer branches must retain type integer")
        }
      "minimum" | "exclusiveMinimum" => {
        let bound = integer_literal(value, key)
        let point = if key == "exclusiveMinimum" { bound + 1L } else { bound }
        lower = Some(point.max(lower.unwrap_or(point)))
      }
      "maximum" | "exclusiveMaximum" => {
        let bound = integer_literal(value, key)
        let point = if key == "exclusiveMaximum" { bound - 1L } else { bound }
        upper = Some(point.min(upper.unwrap_or(point)))
      }
      "enum" =>
        values = Some(
          restrict_integer_values(values, nonempty_array(value, key), key),
        )
      "const" => values = Some(restrict_integer_values(values, [value], key))
      "anyOf" => branches = Some(nonempty_array(value, key))
      "allOf" => conjuncts = nonempty_array(value, key)
      _ => check_annotation(key, value)
    }
  }
  let constraints = { lower, upper, values, }
  let mut result = match branches {
    Some(items) => {
      let intervals = []
      for item in items {
        for interval in compile_integer_branch(item, constraints, depth + 1) {
          intervals.push(interval)
        }
      }
      intervals
    }
    None => integer_intervals(constraints)
  }
  for item in conjuncts {
    result = intersect_intervals(
      result,
      compile_integer_branch(item, constraints, depth + 1),
    )
  }
  result
}

///|
fn compile_scalar(fields : Map[String, Json]) -> Domain raise SchemaIssue {
  match fields.get("type") {
    Some(String("integer")) =>
      Integers(
        compile_integer(fields, { lower: None, upper: None, values: None, }, 0),
      )
    Some(String("string")) => compile_string(fields)
    _ => raise Unsupported("expected explicit type integer or string")
  }
}

///|
fn compile_shape(
  value : Json,
  depth : Int32,
) -> CompiledSchema raise SchemaIssue {
  if depth > 64 {
    raise Unsupported("object schema exceeds the nesting depth limit")
  }
  match value {
    True => AnyValue
    False => NoValue
    Object(fields) =>
      match fields.get("type") {
        Some(String("object")) => Record(compile_object(fields, depth))
        Some(_) => Scalar(compile_scalar(fields))
        None => {
          for key, value in fields {
            check_annotation(key, value)
          }
          AnyValue
        }
      }
    _ => raise Unsupported("expected a schema object or boolean")
  }
}

///|
fn compile_schema(
  value : Json,
  label : String,
) -> CompiledSchema raise SchemaIssue {
  compile_shape(value, 0) catch {
    Unsupported(reason) => raise Unsupported("\{label}: \{reason}")
  }
}

///|
fn missing_scalar(source : Domain, target : Domain?) -> Json? {
  match source {
    Integers(source) => {
      let target = match target {
        Some(Integers(intervals)) => intervals
        _ => []
      }
      first_uncovered(source, target).map(value => {
        Json::number(value.to_double())
      })
    }
    Strings(source) => {
      let accepted : Map[String, Unit] = Map([])
      if target is Some(Strings(values)) {
        for value in values {
          accepted[value] = ()
        }
      }
      for value in source {
        if !accepted.contains(value) {
          return Some(Json::string(value))
        }
      }
      None
    }
  }
}

///|
fn has_value(schema : CompiledSchema) -> Bool {
  match schema {
    AnyValue => true
    NoValue => false
    Scalar(Integers(intervals)) => !intervals.is_empty()
    Scalar(Strings(strings)) => !strings.is_empty()
    Record(shape) => shape.inhabited
  }
}

///|
fn find_witness(source : CompiledSchema, target : CompiledSchema) -> Witness? {
  match (source, target) {
    (NoValue, _) | (_, AnyValue) => None
    // Every other supported domain rejects null.
    (AnyValue, _) => Some(Literal(Json::null()))
    (Scalar(source), Scalar(target)) =>
      missing_scalar(source, Some(target)).map(value => Literal(value))
    (Scalar(source), _) =>
      missing_scalar(source, None).map(value => Literal(value))
    (Record(source), Record(target)) => object_witness(source, target)
    (Record(source), _) if source.inhabited => Some(ObjectWitness(source, None))
    (Record(_), _) => None
  }
}

///|
fn spend_output_budget(
  budget : Ref[Int32],
  units : Int32,
) -> Unit raise SchemaIssue {
  if units > budget.val {
    raise Unsupported("counterexample exceeds the output size limit")
  }
  budget.val -= units
}

///|
fn render_witness(
  witness : Witness,
  budget : Ref[Int32],
) -> Json raise SchemaIssue {
  spend_output_budget(budget, 1)
  match witness {
    Literal(String(text)) => {
      spend_output_budget(budget, text.length())
      Json::string(text)
    }
    Literal(value) => value
    ObjectWitness(shape, replacement) =>
      render_object(shape, replacement, budget)
  }
}

///|
fn compare_values(source : Json, target : Json) -> Verdict raise SchemaIssue {
  let source = compile_schema(source, "source")
  let target = compile_schema(target, "target")
  match find_witness(source, target) {
    Some(value) => Incompatible(render_witness(value, Ref(65536)))
    None => Compatible
  }
}

///|
/// Check inclusion for two standalone JSON Schema documents.
pub fn compare_schemas(source : String, target : String) -> Verdict {
  compare_values(
    parse_document(source, "source"),
    parse_document(target, "target"),
  ) catch {
    Unsupported(reason) => Unknown(reason)
  }
}
