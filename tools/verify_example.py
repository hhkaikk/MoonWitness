"""Verify the request example with a separate Draft 2020-12 validator."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile

from jsonschema import Draft202012Validator
from referencing import Registry
from referencing.jsonschema import DRAFT202012


ROOT = Path(__file__).resolve().parents[1]
OLD = ROOT / "examples" / "orders-old.json"
NEW = ROOT / "examples" / "orders-new.json"


def order_schema(document):
    return document["paths"]["/orders"]["post"]["requestBody"]["content"][
        "application/json"
    ]["schema"]


def check_request(entry, source, target, expected_exit):
    result = subprocess.run(
        ["node", str(entry), "request", str(source), str(target), "/orders", "post"],
        capture_output=True,
        text=True,
        timeout=15,
    )
    if result.returncode != expected_exit:
        raise AssertionError((result.returncode, result.stdout, result.stderr))
    return json.loads(result.stdout)


def check_order_witness(entry, case, expected):
    old_path = ROOT / "examples" / f"orders-{case}-old.json"
    new_path = ROOT / "examples" / f"orders-{case}-new.json"
    validators = []
    for path in (old_path, new_path):
        document = json.loads(path.read_text(encoding="utf-8"))
        Draft202012Validator.check_schema(order_schema(document))
        uri = "urn:moonwitness:test:orders"
        registry = Registry().with_resource(uri, DRAFT202012.create_resource(document))
        request_pointer = "#/paths/~1orders/post/requestBody/content/application~1json/schema"
        validators.append(Draft202012Validator({"$ref": uri + request_pointer}, registry=registry))
    old, new = validators

    result = check_request(entry, old_path, new_path, 1)
    assert result == {"status": "incompatible", "witness": expected}, result
    assert old.is_valid(result["witness"])
    assert not new.is_valid(result["witness"])
    assert check_request(entry, new_path, old_path, 0) == {"status": "compatible"}


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python tools/verify_example.py PATH_TO_CLI")
    entry = Path(sys.argv[1]).resolve()
    if not entry.is_file():
        raise SystemExit(f"Build the MoonWitness JavaScript CLI first: {entry}")
    old_document = json.loads(OLD.read_text(encoding="utf-8"))
    new_document = json.loads(NEW.read_text(encoding="utf-8"))
    old_schema = order_schema(old_document)
    new_schema = order_schema(new_document)
    Draft202012Validator.check_schema(old_schema)
    Draft202012Validator.check_schema(new_schema)
    old = Draft202012Validator(old_schema)
    new = Draft202012Validator(new_schema)

    result = check_request(entry, OLD, NEW, 1)
    assert result == {"status": "incompatible", "witness": {"quantity": 51}}, result
    witness = result["witness"]
    assert old.is_valid(witness)
    assert not new.is_valid(witness)
    gaps = [
        number
        for number in range(1, 101)
        if not new.is_valid({"quantity": number})
    ]
    assert gaps == [51], gaps

    new_schema["properties"]["quantity"]["anyOf"][1]["minimum"] = 51
    repaired = Draft202012Validator(new_schema)
    assert all(repaired.is_valid({"quantity": number}) for number in range(1, 101))
    with tempfile.TemporaryDirectory() as directory:
        repaired_path = Path(directory) / "orders-repaired.json"
        repaired_path.write_text(json.dumps(new_document), encoding="utf-8")
        result = check_request(entry, OLD, repaired_path, 0)
        assert result == {"status": "compatible"}, result

        invalid_path = Path(directory) / "bad-utf8.json"
        invalid_path.write_bytes(b'{"type":"string","const":"\xff"}')
        deep_path = Path(directory) / "deep.json"
        depth = 1800
        deep_path.write_text(
            '{"type":"integer","allOf":['
            + '{"allOf":[' * depth
            + '{"const":1}'
            + ']}' * (depth + 1),
            encoding="utf-8",
        )
        for args in (
            ["schema", str(invalid_path), str(invalid_path)],
            ["schema", str(deep_path), str(deep_path)],
            ["schema"],
        ):
            result = subprocess.run(
                ["node", str(entry), *args],
                capture_output=True,
                text=True,
                encoding="utf-8",
                timeout=15,
            )
            assert result.returncode == 2, (result.returncode, result.stdout, result.stderr)
            assert json.loads(result.stdout)["status"] == "unknown", result.stdout

    check_order_witness(entry, "shipping", {"sku": "A17", "quantity": 1, "shipping": {"method": "pickup"}})
    check_order_witness(entry, "note", {"notify": False, "note": None})
    check_order_witness(
        entry,
        "components",
        {"shipping": {"method": "pickup"}, "backupShipping": {"method": "courier"}},
    )
    check_order_witness(
        entry,
        "batch",
        {"lines": [{"sku": "A17", "quantity": 2}, {"sku": "A17", "quantity": 1}]},
    )
    print("Verified five request witnesses, all 100 quantities, the repair, and malformed input handling.")


if __name__ == "__main__":
    main()
