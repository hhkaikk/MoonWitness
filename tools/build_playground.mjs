import { execFileSync } from "node:child_process";
import { copyFile, mkdir, readFile, writeFile } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const destination = join(root, "_build", "playground-site");
const core = join(process.env.MOON_HOME ?? join(homedir(), ".moon"), "lib", "core");
execFileSync("moon", ["build", "--target", "js", "--release", "playground"], {
  cwd: root,
  stdio: "inherit",
});

const filenames = [
  "orders-old.json",
  "orders-new.json",
  "orders-repaired.json",
  "orders-sdk-old.json",
  "orders-sdk-new.json",
];
const [ordersOld, ordersNew, ordersFixed, sdkOld, sdkNew] = await Promise.all(
  filenames.map(async (filename) => JSON.parse(await readFile(join(root, "examples", filename), "utf8"))),
);
const sdkPath = "/orders/{id}";
const sdkFixed = structuredClone(sdkNew);
sdkFixed.paths[sdkPath].get.responses["200"] = sdkOld.paths[sdkPath].get.responses["200"];
const cases = {
  orders: {
    path: "/orders",
    method: "post",
    responseStatus: "",
    property: "quantity",
    oldSpec: ordersOld,
    newSpec: ordersNew,
    fixedSpec: ordersFixed,
  },
  sdk: {
    path: sdkPath,
    method: "get",
    responseStatus: "200",
    property: "status",
    oldSpec: sdkOld,
    newSpec: sdkNew,
    fixedSpec: sdkFixed,
  },
};

await mkdir(destination, { recursive: true });
await Promise.all([
  ...["index.html", "styles.css", "app.mjs", "custom-check.mjs", "solver.worker.mjs"].map((filename) => (
    copyFile(join(root, "playground", filename), join(destination, filename))
  )),
  copyFile(
    join(root, "_build", "js", "release", "build", "playground", "playground.js"),
    join(destination, "moonwitness.mjs"),
  ),
  copyFile(join(root, "LICENSE"), join(destination, "LICENSE.txt")),
  copyFile(join(core, "LICENSE"), join(destination, "MoonBit-core-LICENSE.txt")),
  copyFile(join(core, "NOTICE"), join(destination, "MoonBit-core-NOTICE.txt")),
  writeFile(join(destination, "cases.json"), JSON.stringify(cases)),
]);
console.log(`Built the playground at ${destination}`);
