"""Verify the request example with a separate Draft 2020-12 validator."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile

from jsonschema import Draft202012Validator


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

    print("Verified the JSON witness, all 100 quantities, and the repaired schema.")


if __name__ == "__main__":
    main()
