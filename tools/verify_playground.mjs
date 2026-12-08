import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import * as solver from "../_build/playground-site/moonwitness.mjs";

const fixtures = new URL("../_build/playground-site/cases.json", import.meta.url);
const cases = JSON.parse(await readFile(fixtures, "utf8"));
for (const [name, witness, instancePath, keyword] of [
  ["orders", { quantity: 51 }, "/quantity", "anyOf"],
  ["sdk", { status: "pending" }, "/status", "enum"],
]) {
  const { oldSpec, newSpec, fixedSpec, path, method, responseStatus } = cases[name];
  const compare = (target) => JSON.parse(solver.comparePayload(
    JSON.stringify(oldSpec), JSON.stringify(target), path, method, responseStatus,
  ));
  assert.deepEqual(compare(newSpec), {
    status: "incompatible",
    witness,
    diagnostic: { instancePath, keyword },
  });
  assert.deepEqual(compare(fixedSpec), { status: "compatible" });
}
console.log("Verified the browser solver for both cases and both repairs.");

assert.equal(
  typeof solver.discoverPayloads,
  "function",
  "The browser build must discover JSON payloads in user-provided OpenAPI documents.",
);
const { discoverPayloads } = solver;
const oldCombined = JSON.stringify({
  ...cases.orders.oldSpec,
  paths: { ...cases.orders.oldSpec.paths, ...cases.sdk.oldSpec.paths },
});
const newCombined = JSON.stringify({
  ...cases.orders.newSpec,
  paths: { ...cases.orders.newSpec.paths, ...cases.sdk.newSpec.paths },
});
assert.deepEqual(JSON.parse(discoverPayloads(oldCombined, newCombined)), {
  checks: [
    { path: "/orders", method: "post", kind: "request" },
    { path: "/orders/{id}", method: "get", kind: "response", status: "200" },
  ],
});
assert.deepEqual(JSON.parse(discoverPayloads(
  oldCombined, JSON.stringify({ openapi: "3.1.0", paths: {} }),
)), { checks: [] });
assert.match(JSON.parse(discoverPayloads("{", newCombined)).error, /^old document:.*invalid JSON/);
assert.match(JSON.parse(discoverPayloads(oldCombined, "{")).error, /^new document:.*invalid JSON/);
assert.match(JSON.parse(discoverPayloads(
  oldCombined, '{"openapi":"3.1.0","paths":{},"paths":{}}',
)).error, /^new document:.*invalid JSON/);
console.log("Verified browser discovery for requests, responses, and invalid input.");
