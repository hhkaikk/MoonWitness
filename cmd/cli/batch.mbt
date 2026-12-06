///|
fn parse_check(
  value : Json,
  check_number : Int32,
) -> @moonwitness.OpenApiCheck raise InputError {
  guard value is Object(fields) else {
    raise InvalidChecks("check \{check_number} must be an object")
  }
  guard fields.get("path") is Some(String(path)) && path.has_prefix("/") else {
    raise InvalidChecks(
      "check \{check_number} needs an OpenAPI path starting with /",
    )
  }
  guard fields.get("method") is Some(String(http_method)) &&
    !http_method.is_empty() else {
    raise InvalidChecks("check \{check_number} needs an HTTP method")
  }
  let payload = match (fields.get("kind"), fields.get("status")) {
    (Some(String("request")), None) if fields.length() == 3 =>
      @moonwitness.Request
    (Some(String("response")), Some(String(status))) if fields.length() == 4 &&
      !status.is_empty() => @moonwitness.Response(status)
    _ =>
      raise InvalidChecks(
        "check \{check_number} must use request or response with a string status",
      )
  }
  { path, http_method, payload, }
}

///|
fn parse_checks(
  text : String,
) -> Array[@moonwitness.OpenApiCheck] raise InputError {
  let document = @json.parse(text, reject_duplicate_keys=true) catch {
    error => raise InvalidChecks("invalid checks JSON: \{error}")
  }
  guard document is Array(items) && !items.is_empty() else {
    raise InvalidChecks("checks must be a nonempty JSON array")
  }
  let checks = []
  for index, value in items {
    checks.push(parse_check(value, index + 1))
  }
  checks
}

///|
fn check_fields(check : @moonwitness.OpenApiCheck) -> Map[String, Json] {
  let result : Map[String, Json] = {
    "path": Json::string(check.path),
    "method": Json::string(check.http_method),
  }
  match check.payload {
    Request => result["kind"] = Json::string("request")
    Response(status) => {
      result["kind"] = Json::string("response")
      result["status"] = Json::string(status)
    }
  }
  result
}

///|
fn check_result(
  check : @moonwitness.OpenApiCheck,
  report : @moonwitness.ComparisonReport,
) -> Json {
  let result = check_fields(check)
  result["verdict"] = report.to_json()
  Json::object(result)
}

///|
fn run_discover(old : String, next : String) -> CommandResult raise InputError {
  match @moonwitness.discover_openapi_checks(input(old), input(next)) {
    Ok(checks) =>
      {
        output: Json::array(
          checks.map(check => Json::object(check_fields(check))),
        ),
        exit_code: 0,
      }
    Err(reason) =>
      single_result({ verdict: Unknown(reason), diagnostic: None, })
  }
}

///|
fn run_batch(
  old : String,
  next : String,
  manifest : String,
) -> CommandResult raise InputError {
  let checks = parse_checks(input(manifest))
  let reports = @moonwitness.compare_openapi_batch_detailed(
    input(old),
    input(next),
    checks,
  )
  let mut compatible = 0
  let mut incompatible = 0
  let mut unknown = 0
  let results = []
  for index, report in reports {
    match report.verdict {
      Compatible => compatible += 1
      Incompatible(_) => incompatible += 1
      Unknown(_) => unknown += 1
    }
    results.push(check_result(checks[index], report))
  }
  let (status, exit_code) = if incompatible > 0 {
    ("incompatible", 1)
  } else if unknown > 0 {
    ("unknown", 2)
  } else {
    ("compatible", 0)
  }
  let output : Json = {
    "status": Json::string(status),
    "summary": {
      "compatible": Json::number(compatible.to_double()),
      "incompatible": Json::number(incompatible.to_double()),
      "unknown": Json::number(unknown.to_double()),
    },
    "checks": Json::array(results),
  }
  { output, exit_code, }
}
