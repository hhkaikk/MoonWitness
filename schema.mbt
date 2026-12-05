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
fn schema_fields(value : Json) -> Map[String, Json] raise SchemaIssue {
  match value {
    Object(fields) => fields
    _ => raise Unsupported("expected a schema object")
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
priv struct Bounds {
  lower : Int64?
  upper : Int64?
}

///|
priv struct CompiledSchema {
  field : String?
  intervals : Array[Interval]
  allow_extra : Bool
}

///|
fn integer_literal(value : Json, keyword : String) -> Int64 raise SchemaIssue {
  let raw = match value {
    Number(_, repr=Some(raw)) => raw
    _ => raise Unsupported("\{keyword} requires an integer literal")
  }
  let number = @string.parse_int64(raw) catch {
    _ => raise Unsupported("\{keyword} requires an integer literal")
  }
  if number < -9007199254740991L || number > 9007199254740991L {
    raise Unsupported("\{keyword} exceeds the exact integer range")
  }
  number
}

///|
fn compile_integer(
  fields : Map[String, Json],
  inherited : Bounds,
) -> Array[Interval] raise SchemaIssue {
  let mut lower = inherited.lower
  let mut upper = inherited.upper
  let mut branches = None
  for key, value in fields {
    match key {
      "type" =>
        if value != Json::string("integer") {
          raise Unsupported("integer branches must retain type integer")
        }
      "minimum" => {
        let value = integer_literal(value, key)
        lower = Some(value.max(lower.unwrap_or(value)))
      }
      "maximum" => {
        let value = integer_literal(value, key)
        upper = Some(value.min(upper.unwrap_or(value)))
      }
      "anyOf" =>
        match value {
          Array(items) if !items.is_empty() => branches = Some(items)
          _ => raise Unsupported("anyOf requires a nonempty array of schemas")
        }
      _ => check_annotation(key, value)
    }
  }
  match branches {
    Some(items) => {
      let intervals = []
      for item in items {
        let child = compile_integer(schema_fields(item), { lower, upper, })
        for interval in child {
          intervals.push(interval)
        }
      }
      intervals
    }
    None =>
      match (lower, upper) {
        (Some(lower), Some(upper)) =>
          if lower <= upper {
            [{ lower, upper, }]
          } else {
            []
          }
        _ => raise Unsupported("integer schemas must have finite bounds")
      }
  }
}

///|
fn compile_schema(
  value : Json,
  label : String,
) -> CompiledSchema raise SchemaIssue {
  try {
    let fields = schema_fields(value)
    match fields.get("type") {
      Some(String("integer")) =>
        {
          field: None,
          intervals: compile_integer(fields, { lower: None, upper: None, }),
          allow_extra: false,
        }
      Some(String("object")) => compile_object(fields)
      _ => raise Unsupported("expected explicit type integer or object")
    }
  } catch {
    Unsupported(reason) => raise Unsupported("\{label}: \{reason}")
  }
}

///|
fn compare_values(source : Json, target : Json) -> Verdict raise SchemaIssue {
  let source = compile_schema(source, "source")
  let target = compile_schema(target, "target")
  // A number or an object with just the source field fails a different shape.
  let target_intervals = if source.field == target.field {
    target.intervals
  } else {
    []
  }
  match first_uncovered(source.intervals, target_intervals) {
    Some(value) => Incompatible(wrap_witness(value, source.field))
    None =>
      if source.allow_extra && !target.allow_extra {
        match first_uncovered(source.intervals, []) {
          Some(value) =>
            Incompatible(wrap_witness(value, source.field, add_extra=true))
          None => Compatible
        }
      } else {
        Compatible
      }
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
