///|
test "produces witnesses for shortened maxima and raised minimum lengths" {
  let old = "{\"type\":\"string\",\"maxLength\":5}"
  let short = "{\"type\":\"string\",\"maxLength\":3}"
  let nonempty = "{\"type\":\"string\",\"minLength\":1,\"maxLength\":5}"
  assert_eq(
    compare_schemas(old, short).to_json(),
    ({ "status": "incompatible", "witness": "aaaa" } : Json),
  )
  assert_eq(
    compare_schemas(short, old).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas(old, nonempty).to_json(),
    ({ "status": "incompatible", "witness": "" } : Json),
  )
}

///|
test "counts Unicode code points in enums and keeps null separate from string lengths" {
  let old =
    #|{"type":["string","null"],"enum":[null,"😀","中","e\u0301"]}
  let next =
    #|{"type":["string","null"],"minLength":1,"maxLength":1}
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": "e\u{301}" } : Json),
  )
  let only_short =
    #|{"type":["string","null"],"enum":[null,"😀","中","e\u0301"],"maxLength":1}
  assert_eq(
    compare_schemas(only_short, next).to_json(),
    ({ "status": "compatible" } : Json),
  )
  let impossible = "{\"type\":\"string\",\"minLength\":2,\"const\":\"😀\"}"
  assert_eq(
    compare_schemas(impossible, "false").to_json(),
    ({ "status": "compatible" } : Json),
  )
}

///|
test "finds a fixed-length string beyond a finite ASCII enum" {
  let source = "{\"type\":\"string\",\"minLength\":2,\"maxLength\":2}"
  let list : Array[Json] = []
  for code in 'a'.to_int()..<='z'.to_int() {
    list.push(Json::string(code.unsafe_to_char().to_string() + "a"))
  }
  let schema : Json = { "type": "string", "enum": Json::array(list) }
  assert_eq(
    compare_schemas(source, schema.stringify()).to_json(),
    ({ "status": "incompatible", "witness": "Āa" } : Json),
  )
}

///|
test "uses a remaining single-unit scalar before an astral scalar" {
  let accepted : Array[String] = []
  for
    (start, end) in [
      ('a'.to_int(), 'z'.to_int()),
      (0x100, 0xd7ff),
      (0xe000, 0xffff),
    ] {
    for code in start..<=end {
      accepted.push(code.unsafe_to_char().to_string())
    }
  }
  let witness = unlisted_string_of_length(1L, accepted)
  assert_eq(render_witness(witness, Ref(2)), Json::string("0"))
}

///|
test "zero length admits only the empty string and longer strings remain reachable" {
  let zero = "{\"type\":\"string\",\"maxLength\":0}"
  let empty_string = "{\"type\":\"string\",\"const\":\"\"}"
  assert_eq(
    compare_schemas(zero, empty_string).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas("{\"type\":\"string\",\"maxLength\":1}", empty_string).to_json(),
    ({ "status": "incompatible", "witness": "a" } : Json),
  )
  assert_eq(
    compare_schemas(zero, "{\"type\":\"string\",\"const\":\"a\"}").to_json(),
    ({ "status": "incompatible", "witness": "" } : Json),
  )
}

///|
test "checks huge length bounds without allocating an enormous string" {
  let source = "{\"type\":\"string\",\"minLength\":9007199254740991}"
  assert_eq(
    compare_schemas(source, source).to_json(),
    ({ "status": "compatible" } : Json),
  )
  match compare_schemas(source, "false") {
    Unknown(reason) => assert_true(reason.contains("output size"))
    _ => fail("expected the oversized string witness to be withheld")
  }
}

///|
test "counts a potentially huge nested string against the array witness budget" {
  let old =
    #|{"type":"array","prefixItems":[{"type":["string","null"],"minLength":65536},{"type":"boolean"}]}
  let next =
    #|{"type":"array","prefixItems":[{"type":"null"},{"type":"boolean","const":true}]}
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": [null, false] } : Json),
  )
}

///|
test "declines invalid lengths and string keywords outside the supported fragment" {
  for
    invalid in [
      "{\"type\":\"string\",\"minLength\":-1}", "{\"type\":\"string\",\"maxLength\":0.5}",
      "{\"type\":\"string\",\"minLength\":1.000000000000001}", "{\"type\":\"string\",\"pattern\":\"^a\"}",
    ] {
    match compare_schemas(invalid, "true") {
      Unknown(_) => ()
      _ => fail("expected unknown for \{invalid}")
    }
  }
}

///|
test "uses a shorter excluded enum member when the first exceeds the output budget" {
  let values : Array[Json] = [
    Json::string(String::make(65536, 'a')),
    Json::string("bb"),
  ]
  let source : Json = { "type": "string", "enum": Json::array(values) }
  for
    target in [
      "{\"type\":\"string\",\"maxLength\":1}", "{\"type\":\"string\",\"const\":\"a\"}",
      "false",
    ] {
    assert_eq(
      compare_schemas(source.stringify(), target).to_json(),
      ({ "status": "incompatible", "witness": "bb" } : Json),
    )
  }
}

///|
test "checks other object properties after an oversized string witness" {
  let old =
    #|{"type":"object","properties":{"a":{"type":"string","minLength":65536},"b":{"type":"boolean"}}}
  let next =
    #|{"type":"object","properties":{"a":{"type":"null"},"b":{"type":"boolean","const":true}}}
  assert_eq(
    compare_schemas(old, next).to_json(),
    ({ "status": "incompatible", "witness": { "b": false } } : Json),
  )
}
