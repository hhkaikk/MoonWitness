"""Verify the pinned GitHub REST checks against independent payload validators."""

import argparse
import json
from pathlib import Path

from jsonschema import Draft202012Validator
from referencing import Registry
from referencing.jsonschema import DRAFT202012

from verify_example import ROOT, run_cli


def registry(uri, path):
    document = json.loads(path.read_text(encoding="utf-8"))
    return Registry().with_resource(uri, DRAFT202012.create_resource(document))


def payload_pointer(check):
    path = check["path"].replace("~", "~0").replace("/", "~1")
    operation = f"#/paths/{path}/{check['method']}"
    if check["kind"] == "request":
        body = "requestBody"
    else:
        body = f"responses/{check['status']}"
    return f"{operation}/{body}/content/application~1json/schema"


def matches_diagnostic(error, diagnostic):
    path = "".join("/" + str(part).replace("~", "~0").replace("/", "~1") for part in error.absolute_path)
    if path != diagnostic["instancePath"] or error.validator != diagnostic["keyword"]:
        return False
    if error.validator == "required":
        missing = diagnostic.get("missingProperty")
        return missing in error.validator_value and missing not in error.instance
    return "missingProperty" not in diagnostic


def selector(check):
    return check["path"], check["method"], check["kind"], check.get("status")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path)
    parser.add_argument("old_spec", type=Path)
    parser.add_argument("new_spec", type=Path)
    args = parser.parse_args()
    entry = args.cli.resolve()
    if not entry.is_file():
        parser.error(f"Build the MoonWitness JavaScript CLI first: {entry}")

    uri = "urn:moonwitness:github-rest"
    old = registry(uri, args.old_spec)
    new = registry(uri, args.new_spec)
    command = ["batch", str(args.old_spec), str(args.new_spec)]
    simple = ROOT / "examples" / "github-rest-checks.json"
    expanded = ROOT / "examples" / "github-rest-expanded-checks.json"
    discovered = run_cli(entry, ["discover", *command[1:]], 0)
    selectors = {selector(check) for check in discovered}
    assert len(selectors) == len(discovered), "duplicate discovered checks"
    for manifest in (simple, expanded):
        expected_checks = json.loads(manifest.read_text(encoding="utf-8"))
        missing = {selector(check) for check in expected_checks} - selectors
        assert not missing, (manifest, missing)
    print(f"Discovered {len(selectors)} distinct GitHub REST checks, including both verification manifests.")

    report = run_cli(entry, [*command, str(simple)], 0)
    assert report["summary"] == {"compatible": 3, "incompatible": 0, "unknown": 0}

    expected = (
        "incompatible", "unknown", "incompatible", "compatible", "incompatible",
        "compatible", "compatible", "compatible", "compatible", "compatible",
    )
    report = run_cli(entry, [*command, str(expanded)], 1)
    assert report["summary"] == {"compatible": 6, "incompatible": 3, "unknown": 1}
    for check, status in zip(report["checks"], expected, strict=True):
        verdict = check["verdict"]
        assert verdict["status"] == status, check
        if status != "incompatible":
            continue
        source, target = (old, new) if check["kind"] == "request" else (new, old)
        schema = {"$ref": uri + payload_pointer(check)}
        witness = verdict["witness"]
        Draft202012Validator(schema, registry=source).validate(witness)
        diagnostic = verdict["diagnostic"]
        errors = Draft202012Validator(schema, registry=target).iter_errors(witness)
        assert any(matches_diagnostic(error, diagnostic) for error in errors), check
        print(f"{check['method'].upper()} {check['path']} {json.dumps(diagnostic, ensure_ascii=False)}")
    print("Verified both GitHub REST manifests and all three counterexamples and diagnostics.")


if __name__ == "__main__":
    main()
