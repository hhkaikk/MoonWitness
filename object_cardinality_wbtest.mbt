///|
test "object count gaps produce source-valid witnesses" {
  let source =
    #|{"type":"object","minProperties":1,"maxProperties":3,"required":["id"],"properties":{"id":{"type":"integer","const":7},"label":{"type":"string","const":"ok"}}}
  let minimum =
    #|{"type":"object","minProperties":2}
  let maximum =
    #|{"type":"object","maxProperties":2}
  assert_eq(
    compare_schemas(source, minimum).to_json(),
    ({ "status": "incompatible", "witness": { "id": 7 } } : Json),
  )
  assert_eq(
    compare_schemas(source, maximum).to_json(),
    (
      {
        "status": "incompatible",
        "witness": { "id": 7, "label": "ok", "extra": null },
      } : Json),
  )
}

///|
test "finite inhabited names imply bounds and required properties" {
  let source =
    #|{"type":"object","minProperties":2,"properties":{"id":true,"label":true,"disabled":false},"additionalProperties":{"type":"object","minProperties":1,"additionalProperties":false}}
  let target =
    #|{"type":"object","required":["id","label"],"maxProperties":2,"additionalProperties":true}
  assert_eq(
    compare_schemas(source, target).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas(source, "false").to_json(),
    (
      { "status": "incompatible", "witness": { "id": null, "label": null } } :
      Json),
  )
}

///|
test "object count contradictions empty only the object domain" {
  for
    source in [
      "{\"type\":\"object\",\"minProperties\":2,\"maxProperties\":1}", "{\"type\":\"object\",\"required\":[\"a\",\"b\"],\"maxProperties\":1}",
      "{\"type\":\"object\",\"minProperties\":2,\"properties\":{\"a\":true,\"b\":false},\"additionalProperties\":false}",
    ] {
    assert_eq(
      compare_schemas(source, "false").to_json(),
      ({ "status": "compatible" } : Json),
    )
  }
  let nullable =
    #|{"type":["object","null"],"minProperties":1,"maxProperties":0}
  assert_eq(
    compare_schemas(nullable, "false").to_json(),
    ({ "status": "incompatible", "witness": null } : Json),
  )
}

///|
test "fills the minimum while omitting a newly required name" {
  let finite =
    #|{"type":"object","minProperties":2,"maxProperties":2,"properties":{"extra":true,"left":true,"right":true},"additionalProperties":false}
  let open =
    #|{"type":"object","minProperties":2,"properties":{"extra2":false}}
  let target =
    #|{"type":"object","required":["extra"]}
  assert_eq(
    compare_schemas(finite, target).to_json(),
    (
      { "status": "incompatible", "witness": { "left": null, "right": null } } :
      Json),
  )
  assert_eq(
    compare_schemas(open, target).to_json(),
    (
      {
        "status": "incompatible",
        "witness": { "extra3": null, "extra4": null },
      } : Json),
  )
}

///|
test "inserts a property value gap and fills the required count" {
  let source =
    #|{"type":"object","minProperties":3,"maxProperties":3,"required":["id"],"properties":{"id":{"type":"integer","const":7},"title":{"type":"string","const":"ok"},"flag":true}}
  let target =
    #|{"type":"object","properties":{"flag":{"type":"string"}}}
  assert_eq(
    compare_schemas(source, target).to_json(),
    (
      {
        "status": "incompatible",
        "witness": { "id": 7, "title": "ok", "flag": null },
      } : Json),
  )
}

///|
test "a full object can change required values and forbids optional and fresh names" {
  let source =
    #|{"type":"object","maxProperties":1,"required":["id"],"properties":{"id":true,"optional":true}}
  let same_value =
    #|{"type":"object","properties":{"id":true},"additionalProperties":false}
  let changed_value =
    #|{"type":"object","properties":{"id":{"type":"integer"}},"additionalProperties":false}
  assert_eq(
    compare_schemas(source, same_value).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas(source, changed_value).to_json(),
    ({ "status": "incompatible", "witness": { "id": null } } : Json),
  )
  let required_extra =
    #|{"type":"object","maxProperties":1,"required":["id"]}
  let stricter_extras =
    #|{"type":"object","additionalProperties":{"type":"integer"}}
  assert_eq(
    compare_schemas(required_extra, stricter_extras).to_json(),
    ({ "status": "incompatible", "witness": { "id": null } } : Json),
  )
}

///|
test "large object bounds stay symbolic and respect the witness budget" {
  let wide =
    #|{"type":"object","maxProperties":9007199254740991}
  let narrow =
    #|{"type":"object","maxProperties":9007199254740990}
  let no_properties =
    #|{"type":"object","maxProperties":0}
  assert_eq(
    compare_schemas(narrow, wide).to_json(),
    ({ "status": "compatible" } : Json),
  )
  assert_eq(
    compare_schemas(wide, no_properties).to_json(),
    ({ "status": "incompatible", "witness": { "extra": null } } : Json),
  )
  match compare_schemas(wide, narrow) {
    Unknown(reason) => assert_true(reason.contains("output size"))
    _ => fail("expected the object witness to exceed the output budget")
  }
}

///|
test "invalid object bounds remain unknown" {
  for
    source in [
      "{\"type\":\"object\",\"minProperties\":-1}", "{\"type\":\"object\",\"maxProperties\":1.5}",
      "{\"type\":\"object\",\"maxProperties\":9007199254740992}",
    ] {
    match compare_schemas(source, "true") {
      Unknown(_) => ()
      _ => fail("expected an unsupported object bound for \{source}")
    }
  }
}

///|
test "uses another optional property when filling the minimum would exceed the output budget" {
  let source =
    #|{"type":"object","minProperties":1,"additionalProperties":false,"properties":{"huge":{"type":"string","minLength":65536},"fits":true}}
  assert_eq(
    compare_schemas(source, "false").to_json(),
    ({ "status": "incompatible", "witness": { "fits": Json::null() } } : Json),
  )
}
