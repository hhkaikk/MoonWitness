"""Compare MoonWitness with exhaustively evaluated Draft 2020-12 examples."""

from copy import deepcopy
from itertools import chain, product
import json
from pathlib import Path
from random import Random
import subprocess
import sys
import tempfile

from jsonschema import Draft202012Validator


BOUND = 6
LIMIT = 2**53 - 1
STRINGS = ("", "ready", "pending", "cancelled", "待处理", 'contains"quote')
OBJECT_VALUES = (None, 0, 1, 2, "ready", "pending")


def integer_rules(random, depth=2):
    shape = random.randrange(4)
    if shape == 0:
        rules = {
            random.choice(("minimum", "exclusiveMinimum")): random.randint(-BOUND, BOUND),
            random.choice(("maximum", "exclusiveMaximum")): random.randint(-BOUND, BOUND),
        }
    elif shape == 1:
        rules = {"enum": random.sample(range(-BOUND, BOUND + 1), random.randint(1, 5))}
    elif shape == 2:
        rules = {"const": random.randint(-BOUND, BOUND)}
    else:
        rules = {}

    if depth:
        for keyword in ("anyOf", "allOf"):
            if random.random() < 0.40:
                rules[keyword] = [
                    random.choice((True, False))
                    if random.random() < 0.16
                    else integer_rules(random, depth - 1)
                    for _ in range(random.randint(1, 3))
                ]
    return rules


def integer_schema(random):
    return {"type": "integer", **integer_rules(random)}


def string_schema(random):
    schema = {"type": "string", "enum": random.sample(STRINGS, random.randint(1, len(STRINGS)))}
    if random.random() < 0.3:
        schema["const"] = random.choice(STRINGS)
    return schema


def object_schema(random, field, value):
    return {
        "type": "object",
        "required": [field],
        "properties": {field: value},
        "additionalProperties": random.choice((True, False)),
    }


def scenarios():
    # Open tails use one representative beyond each extreme threshold.
    yield (
        {"type": "integer", "exclusiveMinimum": LIMIT},
        {"type": "integer", "maximum": LIMIT},
    )
    yield (
        {"type": "integer", "exclusiveMaximum": -LIMIT},
        {"type": "integer", "minimum": -LIMIT},
    )
    random = Random(8782)
    for _ in range(128):
        yield integer_schema(random), integer_schema(random)
    for _ in range(64):
        source = object_schema(random, "value", integer_schema(random))
        field = random.choice(("value", "value", "renamed"))
        yield source, object_schema(random, field, integer_schema(random))
    for _ in range(48):
        source, target = string_schema(random), string_schema(random)
        if random.random() < 0.5:
            source = object_schema(random, "status", source)
            target = object_schema(random, "status", target)
        yield source, target
    for _ in range(16):
        yield integer_schema(random), string_schema(random)
        yield string_schema(random), integer_schema(random)


def scalar_and_single_field_instances(source):
    # Generated integer predicates are constant outside this finite window.
    # The extra endpoints cover the two explicit precision-boundary cases.
    numbers = [*range(-BOUND - 1, BOUND + 2), -LIMIT - 1, -LIMIT, LIMIT, LIMIT + 1]
    if source["type"] != "object":
        return [*numbers, *STRINGS]

    # The cases in scenarios() only need one required value and an extra key.
    field = source["required"][0]
    return [
        payload
        for value in [*numbers, *STRINGS]
        for payload in ({field: value}, {field: value, "unrelated": None})
    ]


def object_instances(fields, options):
    absent = object()
    for selected in product(*((absent, *options[field]) for field in fields)):
        yield {
            field: value
            for field, value in zip(fields, selected, strict=True)
            if value is not absent
        }


def small_object(random, names):
    rules = (
        True,
        False,
        {"type": "integer", "const": 0},
        {"type": "integer", "enum": [1, 2]},
        {"type": "string", "const": "ready"},
        {"type": "string", "enum": ["ready", "pending"]},
    )
    return {
        "type": "object",
        "properties": {
            name: random.choice(rules)
            for name in random.sample(names, random.randrange(len(names) + 1))
        },
        "required": [name for name in names if random.random() < 0.35],
        "additionalProperties": random.choice(rules),
    }


def multi_field_scenarios():
    # The only typed values that can pass these rules are listed above. Null
    # stands for everything outside the typed sets. "unrelated" represents
    # every name that neither schema mentions.
    random = Random(1029)
    keys = ("sku", "quantity", "status")
    fields = (*keys, "unrelated")
    flat_options = dict.fromkeys(fields, OBJECT_VALUES)
    for index in range(96):
        source = small_object(random, keys)
        if index % 2 == 0:
            target = small_object(random, keys)
        else:
            target = deepcopy(source)
            field = random.choice(keys)
            if field in target["required"]:
                target["required"].remove(field)
            else:
                target["required"].append(field)
        yield source, target, object_instances(fields, flat_options)

    nested_keys = ("method", "zone")
    nested_fields = (*nested_keys, "unrelated")
    nested_options = dict.fromkeys(nested_fields, OBJECT_VALUES)
    shipping_values = tuple(object_instances(nested_fields, nested_options))
    for index in range(24):
        source_shipping = small_object(random, nested_keys)
        target_shipping = small_object(random, nested_keys) if index % 3 else source_shipping
        source = {
            "type": "object",
            "properties": {"orderId": {"type": "integer", "const": 1}, "shipping": source_shipping},
            "required": ["orderId"],
            "additionalProperties": False,
        }
        target = deepcopy(source)
        target["properties"]["shipping"] = target_shipping
        if index % 4 == 0:
            target["required"].append("shipping")
        yield source, target, chain(
            ({"orderId": 1},),
            ({"orderId": 1, "shipping": value} for value in shipping_values),
        )


def primitive_type_scenarios():
    # These constants and endpoints represent each class distinguished by
    # the selected schemas, including values outside all their scalar types.
    instances = (None, False, True, -2, -1, 0, 1, 2, "", "ready", "pending", "other", {}, [])
    kinds = ("boolean", "string", "integer", "null")
    members = (None, False, True, -1, 0, 1, "", "ready", "pending")
    random = Random(9271)
    rules = [{}]
    for kind in kinds:
        rules.append({"type": kind})
        if kind != "null":
            rules.append({"type": [kind, "null"]})
    rules.extend(({"type": ["null"]}, {"type": ["integer"]}, True, False))
    for _ in range(32):
        kind = random.choice(kinds)
        included = [kind, "null"] if kind != "null" and random.random() < 0.6 else kind
        schema = {"type": included}
        if random.random() < 0.7:
            schema["enum"] = random.sample(members, random.randint(1, len(members)))
        if random.random() < 0.4:
            schema["const"] = random.choice(members)
        if kind == "integer":
            schema["minimum"] = random.randint(-1, 1)
            schema["maximum"] = random.randint(-1, 1)
        rules.append(schema)

    for _ in range(96):
        yield random.choice(rules), random.choice(rules), instances

    # Each pair changes the rule for an OpenAPI-like property while leaving a
    # separate boolean property required; every combination fits in this set.
    object_values = {"notify": (False, True), "note": instances}
    for index in range(24):
        source = {
            "type": "object",
            "properties": {"notify": {"type": "boolean"}, "note": random.choice(rules)},
            "required": ["notify", "note"],
            "additionalProperties": False,
        }
        target = deepcopy(source)
        target["properties"]["note"] = random.choice(rules)
        if index % 3 == 0:
            source["required"].pop()
        yield source, target, object_instances(tuple(object_values), object_values)


def array_scenarios():
    items = (
        True,
        False,
        {"type": "boolean"},
        {"type": "boolean", "const": True},
        {"type": "integer", "enum": [0, 1]},
        {"type": "integer", "const": 1},
        {"type": "string"},
        {"type": ["string", "null"], "enum": [None, "ready"]},
    )
    values = (None, False, True, 0, 1, "ready", "other")
    # Every item's typed set is represented above. Length 4 is beyond all
    # generated bounds and prefixes, so larger lengths introduce no new rule.
    instances = (
        None,
        *(list(row) for length in range(5) for row in product(values, repeat=length)),
    )

    def make_array(random):
        schema = {"type": ["array", "null"] if random.random() < 0.2 else "array"}
        if random.random() < 0.7:
            schema["items"] = random.choice(items)
        if random.random() < 0.6:
            schema["prefixItems"] = random.choices(items, k=random.randint(1, 2))
        if random.random() < 0.6:
            schema["minItems"] = random.randrange(4)
        if random.random() < 0.6:
            schema["maxItems"] = random.randrange(4)
        return schema

    random = Random(3735)
    for index in range(72):
        source = make_array(random)
        target = make_array(random)
        if index % 3 == 0:
            target = {**source, "items": random.choice(items)}
        elif index % 3 == 1:
            target = {**source, "maxItems": random.randrange(4)}
        yield source, target, instances

    source = {
        "type": "array",
        "minItems": 1,
        "maxItems": 2,
        "items": {
            "type": "array",
            "minItems": 1,
            "maxItems": 2,
            "items": {"type": "integer", "enum": [1, 2]},
        },
    }
    target = deepcopy(source)
    target["items"]["items"] = {"type": "integer", "const": 1}
    inner = ([1], [2], [1, 1], [1, 2], [2, 1], [2, 2])
    yield source, target, (list(row) for size in (1, 2) for row in product(inner, repeat=size))


def string_length_scenarios():
    literals = (None, "", "a", "\u4e2d", "\U0001f600", "\U0001f600a", "e\u0301")
    alphabet = ("a", "\u4e2d", "\U0001f600", "e", "\u0301", "z")
    # Include every literal and a fresh character for strings outside finite
    # enums. Length 3 is above all generated bounds and nonempty literals.
    instances = (
        None,
        *("".join(row) for length in range(4) for row in product(alphabet, repeat=length)),
    )

    def make_string(random):
        schema = {"type": ["string", "null"] if random.random() < 0.35 else "string"}
        if random.random() < 0.65:
            schema["minLength"] = random.randrange(3)
        if random.random() < 0.65:
            schema["maxLength"] = random.randrange(3)
        literal_rule = random.randrange(3)
        if literal_rule == 0:
            schema["const"] = random.choice(literals)
        elif literal_rule == 1:
            schema["enum"] = random.sample(literals, random.randint(1, len(literals)))
        return schema

    random = Random(202012)
    for _ in range(32):
        source, target = make_string(random), make_string(random)
        yield source, target, instances
        yield target, source, instances


def annotation_scenarios():
    old = {"type": "string", "format": "date", "examples": ["2021-01-01"], "maxLength": 10}
    new = {**old, "format": "date-time", "examples": ["2026-03-10T00:00:00Z"]}
    instances = tuple("a" * length for length in range(12))
    yield old, new, instances
    yield old, {**new, "maxLength": 9}, instances


def object_cardinality_scenarios():
    declared = ("a", "b", "c")
    names = (*declared, "extra1", "extra2", "extra3")
    absent = object()
    # Three fresh names cover bounds up to 2 and expose an optional extra
    # property even when every declared name is required.
    instances = tuple(
        {name: value for name, value in zip(names, row, strict=True) if value is not absent}
        for row in product((absent, None, False, True), repeat=len(names))
    )
    rules = (True, False, {"type": "null"}, {"type": "boolean"}, {"type": "boolean", "const": True})

    def make_object(random):
        schema = {
            "type": "object",
            "properties": {name: random.choice(rules) for name in random.sample(declared, 2)},
            "required": random.sample(declared, random.randrange(3)),
            "additionalProperties": random.choice(rules),
        }
        if random.random() < 0.75:
            schema["minProperties"] = random.randrange(3)
        if random.random() < 0.75:
            schema["maxProperties"] = random.randrange(3)
        return schema

    random = Random(5229)
    for index in range(48):
        source = make_object(random)
        target = make_object(random) if index % 2 else {**source, "maxProperties": random.randrange(3)}
        yield source, target, instances


def composition_scenarios():
    short = {"type": "string", "maxLength": 1}
    integer = {"type": "integer"}
    number = {"type": "number"}
    null = {"type": "null"}
    boolean = {"type": "boolean"}
    cases = (
        ({"oneOf": [short, number]}, {"anyOf": [short, integer]}),
        ({"oneOf": [short, boolean, null]}, {"anyOf": [short, boolean]}),
        ({"type": ["integer", "null"], "oneOf": [number, short]}, integer),
        ({"type": ["boolean"], "allOf": [short]}, False),
        ({"oneOf": [{"anyOf": [short, null]}, null]}, short),
    )
    instances = (None, False, True, 0, 0.5, "", "a", "aa", [], {})
    for source, target in cases:
        yield source, target, instances
        yield target, source, instances


def check_case(entry, paths, source_schema, target_schema, instances):
    source, target = map(Draft202012Validator, (source_schema, target_schema))
    Draft202012Validator.check_schema(source_schema)
    Draft202012Validator.check_schema(target_schema)
    expected = any(source.is_valid(value) and not target.is_valid(value) for value in instances)
    for path, schema in zip(paths, (source_schema, target_schema), strict=True):
        path.write_text(json.dumps(schema), encoding="utf-8")
    result = subprocess.run(
        ["node", str(entry), "schema", *map(str, paths)],
        capture_output=True,
        text=True,
        encoding="utf-8",
        timeout=15,
    )
    try:
        response = json.loads(result.stdout)
    except ValueError as error:
        raise AssertionError((result.returncode, result.stdout, result.stderr)) from error

    if expected:
        assert (result.returncode, response["status"]) == (1, "incompatible"), response
        assert source.is_valid(response["witness"]), response
        assert not target.is_valid(response["witness"]), response
    else:
        assert (result.returncode, response["status"]) == (0, "compatible"), response
    return response["status"]


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python tools/verify_differential.py PATH_TO_CLI")
    entry = Path(sys.argv[1]).resolve()
    if not entry.is_file():
        raise SystemExit(f"Build the MoonWitness JavaScript CLI first: {entry}")

    counts = {"compatible": 0, "incompatible": 0}
    cases = chain(
        ((source, target, scalar_and_single_field_instances(source)) for source, target in scenarios()),
        multi_field_scenarios(),
        primitive_type_scenarios(),
        array_scenarios(),
        string_length_scenarios(),
        annotation_scenarios(),
        object_cardinality_scenarios(),
        composition_scenarios(),
    )
    with tempfile.TemporaryDirectory() as directory:
        paths = tuple(Path(directory) / name for name in ("source.json", "target.json"))
        for index, (source, target, instances) in enumerate(cases, start=1):
            try:
                counts[check_case(entry, paths, source, target, instances)] += 1
            except (AssertionError, KeyError) as error:
                raise AssertionError(f"Case {index}: {source!r} -> {target!r}") from error
    assert all(counts.values()), counts
    print(
        f"Verified {sum(counts.values())} comparisons "
        f"({counts['compatible']} compatible, {counts['incompatible']} incompatible)."
    )


if __name__ == "__main__":
    main()
