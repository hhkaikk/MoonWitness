"""Compare MoonWitness with exhaustively evaluated Draft 2020-12 examples."""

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


def representatives(source):
    # Generated integer predicates are constant outside this finite window.
    # The extra endpoints cover the two explicit precision-boundary cases.
    numbers = [*range(-BOUND - 1, BOUND + 2), -LIMIT - 1, -LIMIT, LIMIT, LIMIT + 1]
    if source["type"] != "object":
        return [*numbers, *STRINGS]

    # The supported object fragment depends on one required property and
    # whether any other property exists.
    field = source["required"][0]
    return [
        payload
        for value in [*numbers, *STRINGS]
        for payload in ({field: value}, {field: value, "unrelated": None})
    ]


def check_case(entry, paths, source_schema, target_schema):
    source, target = map(Draft202012Validator, (source_schema, target_schema))
    Draft202012Validator.check_schema(source_schema)
    Draft202012Validator.check_schema(target_schema)
    expected = [
        value
        for value in representatives(source_schema)
        if source.is_valid(value) and not target.is_valid(value)
    ]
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
    with tempfile.TemporaryDirectory() as directory:
        paths = tuple(Path(directory) / name for name in ("source.json", "target.json"))
        for index, (source, target) in enumerate(scenarios(), start=1):
            try:
                counts[check_case(entry, paths, source, target)] += 1
            except (AssertionError, KeyError) as error:
                raise AssertionError(f"Case {index}: {source!r} -> {target!r}") from error
    assert all(counts.values()), counts
    print(
        f"Verified {sum(counts.values())} comparisons "
        f"({counts['compatible']} compatible, {counts['incompatible']} incompatible)."
    )


if __name__ == "__main__":
    main()
