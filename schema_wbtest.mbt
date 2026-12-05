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
    "{\"type\":\"integer\",\"minimum\":1,\"maximum\":100,\"maximum\":200}", "{\"type\":\"integer\",\"minimum\":1}",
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
