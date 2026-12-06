///|
test "finds and repairs a hole in a bounded integer schema" {
  let source = "{\"type\":\"integer\",\"minimum\":1,\"maximum\":100}"
  let with_gap =
    #|{"type":"integer","anyOf":[{"minimum":1,"maximum":50},{"minimum":52,"maximum":100}]}
  let repaired =
    #|{"type":"integer","anyOf":[{"minimum":1,"maximum":50},{"minimum":51,"maximum":100}]}
  match compare_schemas(source, with_gap) {
    Incompatible(value) => assert_eq(value, (51 : Json))
    _ => fail("expected a counterexample")
  }
  match compare_schemas(source, repaired) {
    Compatible => ()
    _ => fail("expected inclusion")
  }
}

///|
test "unknown assertions and rounded bounds cannot produce compatibility" {
  let cases = [
    "{\"type\":\"integer\",\"minimum\":1,\"maximum\":100,\"multipleOf\":2}", "{\"type\":\"integer\",\"minimum\":1.00000000000000001,\"maximum\":100}",
    "{\"type\":\"integer\",\"minimum\":1,\"maximum\":100,\"maximum\":200}", "{\"type\":\"number\",\"minimum\":1}",
    "{\"type\":\"integer\",\"minimum\":1,\"maximum\":9007199254740992}", "{\"type\":\"integer\",\"minimum\":1,\"maximum\":100,\"anyOf\":[]}",
  ]
  let source = "{\"type\":\"integer\",\"minimum\":1,\"maximum\":100}"
  for target in cases {
    match compare_schemas(source, target) {
      Unknown(_) => ()
      _ => fail("expected unknown for \{target}")
    }
  }
}

///|
test "applies parent bounds to each branch and discards empty branches" {
  let source = "{\"type\":\"integer\",\"minimum\":-2,\"maximum\":2}"
  let target =
    #|{"type":"integer","minimum":-2,"maximum":2,"anyOf":[{"maximum":-1},{"minimum":0},{"minimum":3}]}
  match compare_schemas(source, target) {
    Compatible => ()
    _ => fail("expected inclusion through the inherited bounds")
  }
}

///|
test "format and examples in array items do not change containment" {
  let old =
    #|{"type":"array","items":{"type":"string","format":"date","examples":["2021-01-01",{"$ref":"example data"}]}}
  let next =
    #|{"type":"array","items":{"type":"string","format":"date-time","examples":["2026-03-10T00:00:00Z"]}}
  for (source, target) in [(old, next), (next, old)] {
    assert_eq(
      compare_schemas(source, target).to_json(),
      ({ "status": "compatible" } : Json),
    )
  }
}

///|
test "format annotations preserve a witness for a length change" {
  let old =
    #|{"type":"string","format":"date","examples":["2021-01-01"],"maxLength":10}
  let next =
    #|{"type":"string","format":"date","examples":["2026-03-10"],"maxLength":9}
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": "aaaaaaaaaa" } : Json),
  )
}

///|
test "schema metadata does not restrict accepted strings" {
  let annotated =
    #|{"type":"string","example":{"$ref":"example data"},"readOnly":true,"writeOnly":false,"contentEncoding":"base64","contentMediaType":"image/png"}
  let plain = "{\"type\":\"string\"}"
  for (source, target) in [(annotated, plain), (plain, annotated)] {
    assert_eq(
      compare_schemas(source, target).to_json(),
      ({ "status": "compatible" } : Json),
    )
  }
}

///|
test "declines malformed annotations and an unsupported format-assertion dialect" {
  for
    (schema, keyword) in [
      ("{\"type\":\"string\",\"format\":true}", "format"),
      ("{\"type\":\"string\",\"examples\":\"sample\"}", "examples"),
      ("{\"type\":\"string\",\"readOnly\":\"yes\"}", "readOnly"),
      ("{\"type\":\"string\",\"writeOnly\":0}", "writeOnly"),
      ("{\"type\":\"string\",\"contentEncoding\":true}", "contentEncoding"),
      ("{\"type\":\"string\",\"contentMediaType\":[]}", "contentMediaType"),
      (
        "{\"$schema\":\"https://example.com/assert-format\",\"type\":\"string\",\"format\":\"date\"}",
        "$schema",
      ),
    ] {
    match compare_schemas(schema, "true") {
      Unknown(reason) => assert_true(reason.contains(keyword))
      _ => fail("expected unknown for \{keyword}")
    }
  }
}
