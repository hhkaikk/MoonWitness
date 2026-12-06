///|
priv struct SchemaResolution {
  document : Json
  active : Map[String, Unit]
  mut remaining : Int32
}

///|
fn SchemaResolution::spend(
  self : SchemaResolution,
  units~ : Int32 = 1,
) -> Unit raise SchemaIssue {
  if units > self.remaining {
    raise Unsupported("OpenAPI schema reference exceeds the expansion limit")
  }
  self.remaining -= units
}

///|
fn SchemaResolution::spend_text(
  self : SchemaResolution,
  text : String,
) -> Unit raise SchemaIssue {
  // One unit per sixteen string code units inside reused reference data.
  self.spend(units=text.length() / 16)
}

///|
fn SchemaResolution::spend_data(
  self : SchemaResolution,
  data : Json,
) -> Unit raise SchemaIssue {
  let pending = [data]
  while pending.pop() is Some(value) {
    match value {
      String(text) => self.spend_text(text)
      Array(items) => {
        self.spend(units=items.length())
        for item in items {
          pending.push(item)
        }
      }
      Object(fields) => {
        self.spend(units=fields.length())
        for name, item in fields {
          self.spend_text(name)
          pending.push(item)
        }
      }
      _ => ()
    }
  }
}

///|
fn SchemaResolution::resolve(
  self : SchemaResolution,
  schema : Json,
  depth : Int32,
) -> Json raise SchemaIssue {
  if depth > 128 {
    raise Unsupported("OpenAPI schema exceeds the nesting depth limit")
  }

  let mut current = schema
  let followed : Array[String] = []
  while current is Object(fields) && fields.get("$ref") is Some(reference) {
    self.spend()
    if reference is String(raw) {
      self.spend_text(raw)
    }
    for key, value in fields {
      if key != "$ref" && !is_schema_annotation(key, value) {
        raise Unsupported(
          "OpenAPI schema reference has an unsupported sibling: \{key}",
        )
      }
    }
    let name = reference_name(reference, "schemas")
    if self.active.contains(name) {
      raise Unsupported("cyclic OpenAPI schema reference: \{name}")
    }
    self.active[name] = ()
    followed.push(name)
    current = component_value(self.document, "schemas", name)
  }

  // Count repeated visits below references as well as reference hops.
  // An inline tree without references consumes no expansion budget.
  if !self.active.is_empty() {
    self.spend()
  }
  let result = self.resolve_children(current, depth + 1)
  for name in followed {
    self.active.remove(name)
  }
  result
}

///|
fn SchemaResolution::resolve_children(
  self : SchemaResolution,
  schema : Json,
  child_depth : Int32,
) -> Json raise SchemaIssue {
  guard schema is Object(fields) else { return schema }
  if fields.contains("$id") {
    raise Unsupported("OpenAPI schema $id changes the reference base")
  }

  let rewritten : Map[String, Json] = Map([])
  for key, value in fields {
    rewritten[key] = match (key, value) {
      ("properties", Object(properties)) => {
        let rewritten_properties : Map[String, Json] = Map([])
        for name, property in properties {
          if !self.active.is_empty() {
            self.spend_text(name)
          }
          rewritten_properties[name] = self.resolve(property, child_depth)
        }
        Json::object(rewritten_properties)
      }
      ("additionalProperties" | "items", schema) =>
        self.resolve(schema, child_depth)
      ("anyOf" | "allOf" | "oneOf" | "prefixItems", Array(branches)) => {
        let rewritten_branches = []
        for branch in branches {
          rewritten_branches.push(self.resolve(branch, child_depth))
        }
        Json::array(rewritten_branches)
      }
      ("enum" | "const" | "required", data) if !self.active.is_empty() => {
        self.spend_data(data)
        value
      }
      // In particular, do not visit reference-shaped data in enum or const.
      _ => value
    }
  }
  Json::object(rewritten)
}

///|
fn resolve_payload_schema(
  document : Json,
  schema : Json,
) -> Json raise SchemaIssue {
  let resolver : SchemaResolution = {
    document,
    active: Map([]),
    remaining: 32768,
  }
  resolver.resolve(schema, 0)
}
