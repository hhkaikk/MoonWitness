///|
fn compile_string(fields : Map[String, Json]) -> Domain raise SchemaIssue {
  check_literal_keywords(fields)
  match literal_candidates(fields) {
    None => Strings(AnyString)
    Some(values) => {
      let strings = []
      for candidate in values {
        if candidate is String(text) {
          strings.push(text)
        }
      }
      Strings(StringValues(strings))
    }
  }
}

///|
fn missing_string(source : StringDomain, target : StringDomain?) -> Json? {
  let accepted : Map[String, Unit] = Map([])
  match target {
    Some(AnyString) => return None
    Some(StringValues(values)) =>
      for value in values {
        accepted[value] = ()
      }
    None => ()
  }
  match source {
    StringValues(values) => {
      for value in values {
        if !accepted.contains(value) {
          return Some(Json::string(value))
        }
      }
      None
    }
    AnyString => {
      let mut value = ""
      let mut index = 1
      while accepted.contains(value) {
        value = "value-\{index}"
        index += 1
      }
      Some(Json::string(value))
    }
  }
}
