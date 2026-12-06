"""Measure decidable OpenAPI payload checks and independently verify witnesses."""

import argparse
from collections import Counter
import json
from pathlib import Path
import tempfile

from verify_example import run_cli
from verify_public_examples import payload_validator, registry, selector


def unknown_cause(reason):
    for marker in (
        "unsupported schema keyword or value: ",
        "unsupported schema type: ",
        "OpenAPI schema reference has an unsupported sibling: ",
    ):
        if marker in reason:
            return marker + reason.rpartition(marker)[2]
    for category in ("cyclic OpenAPI schema reference", "object allOf applies multiple rules"):
        if category in reason:
            return category
    return reason.rsplit(": ", 1)[-1]


def measure(entry, old_spec, new_spec):
    pair = [str(old_spec), str(new_spec)]
    manifest = run_cli(entry, ["discover", *pair], 0, timeout=60)
    outcomes = Counter(compatible=0, incompatible=0, unknown=0)
    reasons = Counter()
    if manifest:
        with tempfile.TemporaryDirectory(prefix="moonwitness-coverage-") as scratch:
            checks = Path(scratch) / "checks.json"
            checks.write_text(json.dumps(manifest), encoding="utf-8")
            report = run_cli(entry, ["batch", *pair, str(checks)], (0, 1, 2), timeout=60)
        results = report["checks"]
        if list(map(selector, results)) != list(map(selector, manifest)):
            raise ValueError("Batch results do not match the discovered checks")

        uri = "urn:moonwitness:coverage"
        old, new = registry(uri, old_spec), registry(uri, new_spec)
        for check in results:
            verdict = check["verdict"]
            status = verdict["status"]
            if status not in outcomes:
                raise ValueError(f"Unexpected verdict: {status}")
            outcomes[status] += 1
            if status == "unknown":
                reasons[unknown_cause(verdict["reason"])] += 1
            elif status == "incompatible":
                source, target = (old, new) if check["kind"] == "request" else (new, old)
                witness = verdict["witness"]
                if (
                    not payload_validator(uri, source, check).is_valid(witness)
                    or payload_validator(uri, target, check).is_valid(witness)
                ):
                    raise ValueError(f"Witness failed independent validation for {selector(check)}")
        if outcomes != report["summary"]:
            raise ValueError("Batch summary does not match the individual verdicts")

    total = len(manifest)
    decidable = outcomes["compatible"] + outcomes["incompatible"]
    return {
        "candidates": total,
        **outcomes,
        "decidable": decidable,
        "decidablePercent": round(100 * decidable / total, 2) if total else None,
        "verifiedWitnesses": outcomes["incompatible"],
        "unknownReasons": [
            {"reason": reason, "count": count} for reason, count in reasons.most_common()
        ],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path)
    parser.add_argument("old_spec", type=Path)
    parser.add_argument("new_spec", type=Path)
    args = parser.parse_args()
    for path in (args.cli, args.old_spec, args.new_spec):
        if not path.is_file():
            parser.error(f"File does not exist: {path}")
    result = measure(args.cli.resolve(), args.old_spec, args.new_spec)
    print(json.dumps(result, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
