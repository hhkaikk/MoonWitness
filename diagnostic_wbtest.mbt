///|
fn assert_rejection(
  schema : String,
  witness : String,
  expected : (String, String, String?)?,
) -> Unit raise {
  let actual = diagnose_rejection(
    parse_document(schema, "schema"),
    parse_document(witness, "witness"),
  ).map(rejection => {
    (rejection.instance_path, rejection.keyword, rejection.missing_property)
  })
  assert_eq(actual, expected)
}

///|
test "diagnostic escapes instance path tokens and reports a missing member" {
  let schema =
    #|{"type":"object","properties":{"a~/😀":{"type":"array","items":{"type":"object","properties":{"":{"type":"object","required":["a/b~"]}}}}}}
  let witness =
    #|{"a~/😀":[{"":{}}]}
  assert_rejection(
    schema,
    witness,
    Some(("/a~0~1😀/0/", "required", Some("a/b~"))),
  )
}

///|
test "diagnostic identifies scalar assertions with exact bounds and Unicode lengths" {
  for
    (schema, witness, keyword) in [
      (
        "{\"type\":\"integer\",\"exclusiveMinimum\":-9007199254740991}", "-9007199254740991",
        "exclusiveMinimum",
      ),
      (
        "{\"type\":\"integer\",\"maximum\":9007199254740991}", "9007199254740992",
        "maximum",
      ),
      ("{\"type\":\"integer\",\"enum\":[false,9007199254740991]}", "0", "enum"),
      ("{\"type\":[\"boolean\",\"null\"],\"const\":false}", "null", "const"),
      ("{\"type\":\"integer\",\"nullable\":true}", "null", "type"),
      ("{\"type\":\"integer\"}", "0.5", "type"),
      ("{\"type\":\"string\",\"minLength\":2}", "\"😀\"", "minLength"),
      ("{\"type\":\"string\",\"maxLength\":1}", "\"e\\u0301\"", "maxLength"),
    ] {
    assert_rejection(schema, witness, Some(("", keyword, None)))
  }
  let annotation =
    #|{"type":"string","format":"email","maxLength":1}
  assert_rejection(annotation, "\"😀\"", None)
}

///|
test "diagnostic evaluates anyOf and oneOf before choosing their keyword" {
  let either =
    #|{"type":"integer","anyOf":[{"minimum":10},{"allOf":[{"minimum":0},{"maximum":3}]}]}
  assert_rejection(either, "2", None)
  assert_rejection(either, "9", Some(("", "anyOf", None)))
  let exactly_one =
    #|{"oneOf":[{"type":"null"},{"type":["string","null"]}]}
  assert_rejection(exactly_one, "null", Some(("", "oneOf", None)))
  assert_rejection(exactly_one, "1", Some(("", "oneOf", None)))
  assert_rejection(exactly_one, "\"hi\"", None)
}

///|
test "diagnostic locates the failing allOf child assertion" {
  let schema =
    #|{"type":"array","prefixItems":[{"type":"integer","allOf":[{"minimum":0},{"exclusiveMaximum":4}]}]}
  assert_rejection(schema, "[4]", Some(("/0", "exclusiveMaximum", None)))
}

///|
test "diagnostic distinguishes container rules from nested values" {
  for
    (schema, witness, path, keyword) in [
      ("{\"type\":\"object\",\"minProperties\":1}", "{}", "", "minProperties"),
      (
        "{\"type\":\"object\",\"additionalProperties\":false}", "{\"xxx\":1}", "",
        "additionalProperties",
      ),
      (
        "{\"type\":\"object\",\"additionalProperties\":{\"type\":\"boolean\"}}",
        "{\"xxx\":1}", "/xxx", "type",
      ),
      ("{\"type\":\"array\",\"maxItems\":1}", "[1,2]", "", "maxItems"),
      (
        "{\"type\":\"array\",\"prefixItems\":[true],\"items\":false}", "[1,2]", "",
        "items",
      ),
      (
        "{\"type\":\"array\",\"prefixItems\":[true],\"items\":{\"type\":\"boolean\"}}",
        "[1,2]", "/1", "type",
      ),
      ("{\"type\":\"array\",\"prefixItems\":[false]}", "[1]", "/0", "false"),
      ("false", "null", "", "false"),
    ] {
    assert_rejection(schema, witness, Some((path, keyword, None)))
  }
}

///|
test "diagnostic omits unsupported schema details and numerically ambiguous evidence" {
  let unsupported =
    #|{"type":"string","minLength":2,"pattern":"^[A-Z]+$"}
  assert_rejection(unsupported, "\"a\"", None)
  let near_limit =
    #|{"type":"integer","minimum":9007199254740991}
  assert_rejection(near_limit, "9007199254740990.9999999", None)
}

///|
test "diagnostic omits a missing member name beyond the reported size limit" {
  let name = Json::string("x".repeat(output_size_limit + 1))
  let schema : Json = { "type": "object", "required": Json::array([name]) }
  assert_true(diagnose_rejection(schema, Json::empty_object()) is None)
}

///|
test "diagnostic stops validation at the work limit" {
  let choices : Array[Json] = []
  for index in 0..<4096 {
    choices.push(Json::string("choice\{index}"))
  }
  let accepted = Json::string("accepted")
  choices.push(accepted)
  let schema : Json = {
    "type": "array",
    "items": { "type": "string", "enum": Json::array(choices) },
  }
  let witness = Array::make(64, accepted)
  witness.push(Json::boolean(false))
  assert_true(diagnose_rejection(schema, Json::array(witness)) is None)
}
