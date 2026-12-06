"""Verify shipped examples with an independent Draft 2020-12 validator."""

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
REPAIRED = ROOT / "examples" / "orders-repaired.json"


def order_schema(document):
    return document["paths"]["/orders"]["post"]["requestBody"]["content"][
        "application/json"
    ]["schema"]


def run_cli(entry, args, expected_exit, *, defer_stdout=False, cwd=None, timeout=15):
    launcher = ["node"]
    if defer_stdout:
        # Exercise an asynchronous stdout pipe even on synchronous hosts.
        launcher += ["-e", """
const write = process.stdout.write.bind(process.stdout);
process.stdout.write = chunk => {
  setImmediate(() => write(chunk));
  return true;
};
require(process.argv[1]);
"""]
    result = subprocess.run(
        [*launcher, str(entry), *args],
        capture_output=True,
        text=True,
        encoding="utf-8",
        cwd=cwd,
        timeout=timeout,
    )
    expected_codes = (expected_exit,) if isinstance(expected_exit, int) else expected_exit
    if result.returncode not in expected_codes:
        raise AssertionError((result.returncode, result.stdout, result.stderr))
    return json.loads(result.stdout)


def check_request(entry, source, target, expected_exit):
    return run_cli(
        entry, ["request", str(source), str(target), "/orders", "post"], expected_exit,
    )


def check_batch(entry, directory):
    files = []
    for source_path in (OLD, NEW):
        document = json.loads(source_path.read_text(encoding="utf-8"))
        document["paths"]["/orders"]["post"]["responses"]["201"]["content"] = {
            "application/json": {"schema": {"type": "integer", "minimum": 1}},
        }
        output = Path(directory) / f"batch-{source_path.name}"
        output.write_text(json.dumps(document), encoding="utf-8")
        files.append(str(output))

    manifest = Path(directory) / "checks.json"
    command = ["batch", *files, str(manifest)]
    request = {"path": "/orders", "method": "post", "kind": "request"}
    unknown = {**request, "path": "/missing"}
    response = {**request, "kind": "response", "status": "201"}
    discovered = run_cli(entry, ["discover", *files], 0)
    assert discovered == [request, response], discovered
    manifest.write_text(json.dumps(discovered), encoding="utf-8")
    report = run_cli(entry, command, 1)
    assert report["summary"] == {"compatible": 1, "incompatible": 1, "unknown": 0}, report

    for checks, expected_exit, expected_status, expected_outcomes in (
        ([unknown, request, response], 1, "incompatible", ["unknown", "incompatible", "compatible"]),
        ([response, unknown], 2, "unknown", ["compatible", "unknown"]),
        ([response], 0, "compatible", ["compatible"]),
    ):
        manifest.write_text(json.dumps(checks), encoding="utf-8")
        report = run_cli(entry, command, expected_exit)
        assert report["status"] == expected_status, report
        assert report["summary"] == {
            status: expected_outcomes.count(status)
            for status in ("compatible", "incompatible", "unknown")
        }, report
        assert len(report["checks"]) == len(checks), report
        for expected_check, expected_outcome, result in zip(
            checks, expected_outcomes, report["checks"], strict=True,
        ):
            assert {key: value for key, value in result.items() if key != "verdict"} == expected_check
            assert result["verdict"]["status"] == expected_outcome, result
            if expected_outcome == "incompatible":
                assert result["verdict"]["witness"] == {"quantity": 51}, result
                assert result["verdict"]["diagnostic"] == {
                    "instancePath": "/quantity", "keyword": "anyOf",
                }, result
            else:
                assert "diagnostic" not in result["verdict"], result

    for invalid in ("[]", '["not an object"]', json.dumps([{**response, "status": 201}])):
        manifest.write_text(invalid, encoding="utf-8")
        report = run_cli(entry, command, 2)
        assert report["status"] == "unknown" and "reason" in report, report

    manifest.write_text(json.dumps([request] * 400), encoding="utf-8")
    report = run_cli(entry, command, 1, defer_stdout=True)
    assert report["summary"] == {"compatible": 0, "incompatible": 400, "unknown": 0}
    assert len(report["checks"]) == 400


def check_order_witness(entry, case, expected, instance_path, keyword):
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
    assert result == {
        "status": "incompatible",
        "witness": expected,
        "diagnostic": {"instancePath": instance_path, "keyword": keyword},
    }, result
    assert old.is_valid(result["witness"])
    assert not new.is_valid(result["witness"])
    assert check_request(entry, new_path, old_path, 0) == {"status": "compatible"}


def check_sdk_response(entry):
    operation = "/orders/{id}"
    old_path = ROOT / "examples" / "orders-sdk-old.json"
    new_path = ROOT / "examples" / "orders-sdk-new.json"
    validators = []
    for path in (old_path, new_path):
        document = json.loads(path.read_text(encoding="utf-8"))
        response = document["paths"][operation]["get"]["responses"]["200"]
        schema = response["content"]["application/json"]["schema"]
        Draft202012Validator.check_schema(schema)
        validators.append(Draft202012Validator(schema))
    old, new = validators

    result = run_cli(entry, ["response", str(old_path), str(new_path), operation, "get", "200"], 1)
    assert result == {
        "status": "incompatible",
        "witness": {"status": "pending"},
        "diagnostic": {"instancePath": "/status", "keyword": "enum"},
    }, result
    assert new.is_valid(result["witness"])
    assert not old.is_valid(result["witness"])
    reverse = run_cli(entry, ["response", str(new_path), str(old_path), operation, "get", "200"], 0)
    assert reverse == {"status": "compatible"}, reverse


def check_config_rewrite(entry):
    old_path = ROOT / "examples" / "config-range-old.json"
    new_path = ROOT / "examples" / "config-range-new.json"
    expected = set(range(1, 101))
    for path in (old_path, new_path):
        schema = json.loads(path.read_text(encoding="utf-8"))
        Draft202012Validator.check_schema(schema)
        validator = Draft202012Validator(schema)
        actual = {number for number in range(102) if validator.is_valid(number)}
        assert actual == expected, (path, actual)
        assert not validator.is_valid(50.5)
    for source, target in ((old_path, new_path), (new_path, old_path)):
        result = run_cli(entry, ["schema", str(source), str(target)], 0)
        assert result == {"status": "compatible"}, result


def check_coverage_report(entry, directory):
    old_path = Path(directory) / "coverage-old.json"
    new_path = Path(directory) / "coverage-new.json"
    schema = {
        "$schema": "https://json-schema.org/draft/2020-12/schema",
        "type": "object",
        "required": ["value"],
        "properties": {"value": {"$ref": "#%2Fcomponents%2Fschemas%2FField"}},
    }
    values = {"type": "integer", "enum": [1, 2]}
    document = {
        "openapi": "3.1.0",
        "info": {"title": "Coverage example", "version": "1.0.0"},
        "paths": {
            "/test": {
                "post": {
                    "requestBody": {"$ref": "#%2Fcomponents%2FrequestBodies%2FPayload"},
                    "responses": {"200": {"description": "Accepted"}},
                },
            },
        },
        "components": {
            "requestBodies": {"Payload": {"content": {"application/json": {"schema": schema}}}},
            "schemas": {
                "Field": {"$ref": "#%2Fcomponents%2Fschemas%2FChoices"},
                "Choices": values,
            },
        },
    }
    old_path.write_text(json.dumps(document), encoding="utf-8")
    values["enum"] = [1]
    new_path.write_text(json.dumps(document), encoding="utf-8")
    command = [
        sys.executable, str(ROOT / "tools" / "measure_openapi_coverage.py"), str(entry),
        str(old_path), str(new_path),
    ]
    report = json.loads(subprocess.check_output(command, timeout=15))
    assert (
        report["candidates"], report["incompatible"], report["verifiedWitnesses"]
    ) == (1, 1, 1), report

    document["paths"] = {}
    new_path.write_text(json.dumps(document), encoding="utf-8")
    report = json.loads(subprocess.check_output(command, timeout=15))
    assert (report["candidates"], report["decidable"], report["decidablePercent"]) == (0, 0, None), report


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
    assert result == {
        "status": "incompatible",
        "witness": {"quantity": 51},
        "diagnostic": {"instancePath": "/quantity", "keyword": "anyOf"},
    }, result
    witness = result["witness"]
    assert old.is_valid(witness)
    assert not new.is_valid(witness)
    gaps = [
        number
        for number in range(1, 101)
        if not new.is_valid({"quantity": number})
    ]
    assert gaps == [51], gaps

    repaired_document = json.loads(REPAIRED.read_text(encoding="utf-8"))
    repaired_schema = order_schema(repaired_document)
    Draft202012Validator.check_schema(repaired_schema)
    repaired = Draft202012Validator(repaired_schema)
    assert all(repaired.is_valid({"quantity": number}) for number in range(1, 101))
    demo = run_cli(entry, ["demo"], 0, cwd=ROOT)
    assert demo == {
        "status": "passed",
        "beforeRepair": result,
        "afterRepair": {"status": "compatible"},
    }, demo
    assert check_request(entry, OLD, REPAIRED, 0) == demo["afterRepair"]
    check_sdk_response(entry)
    check_config_rewrite(entry)

    with tempfile.TemporaryDirectory() as directory:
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
            ["discover", str(OLD), str(invalid_path)],
        ):
            result = run_cli(entry, args, 2)
            assert result["status"] == "unknown", result

        check_batch(entry, directory)
        check_coverage_report(entry, directory)

    check_order_witness(
        entry, "shipping", {"sku": "A17", "quantity": 1, "shipping": {"method": "pickup"}},
        "/shipping/method", "enum",
    )
    check_order_witness(entry, "note", {"notify": False, "note": None}, "/note", "type")
    check_order_witness(entry, "note-length", {"notify": False, "note": "a" * 101}, "/note", "maxLength")
    check_order_witness(
        entry,
        "components",
        {"shipping": {"method": "pickup"}, "backupShipping": {"method": "courier"}},
        "/shipping/method",
        "enum",
    )
    check_order_witness(
        entry,
        "batch",
        {"lines": [{"sku": "A17", "quantity": 2}, {"sku": "A17", "quantity": 1}]},
        "/lines/0/quantity",
        "const",
    )
    print(
        "Verified all three proposal scenarios, manifest discovery, batch outcomes, "
        "six request witnesses and diagnostics, coverage reporting, and malformed input."
    )


if __name__ == "__main__":
    main()
