import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { comparePayload } from "../_build/playground-site/moonwitness.mjs";

const fixtures = new URL("../_build/playground-site/cases.json", import.meta.url);
const cases = JSON.parse(await readFile(fixtures, "utf8"));
for (const [name, witness, instancePath, keyword] of [
  ["orders", { quantity: 51 }, "/quantity", "anyOf"],
  ["sdk", { status: "pending" }, "/status", "enum"],
]) {
  const { oldSpec, newSpec, fixedSpec, path, method, responseStatus } = cases[name];
  const compare = (target) => JSON.parse(comparePayload(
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
