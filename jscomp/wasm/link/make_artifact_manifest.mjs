import { readFileSync, writeFileSync } from "node:fs";
import { createHash } from "node:crypto";

const [output, root, ...units] = process.argv.slice(2);
if (!output || !root || units.length === 0 || units.length % 3 !== 0) {
  throw new Error("usage: make_artifact_manifest.mjs OUTPUT ROOT UNIT CMW CMI [...]");
}
const hash = path => createHash("sha256").update(readFileSync(path)).digest("hex");
const lines = ["melange-wasm-link-v1"];
for (let index = 0; index < units.length; index += 3) {
  const cmw = units[index + 1];
  const cmi = units[index + 2];
  if (!cmw.endsWith(".cmw") || !cmi.endsWith(".cmi")) throw new Error("unexpected artifact suffix");
  const wasm = cmw.slice(0, -4) + ".wasm";
  lines.push(["u", hash(cmw), hash(wasm), hash(cmi), Buffer.from(cmw, "utf8").toString("hex")].join(" "));
}
lines.push("r " + root);
writeFileSync(output, lines.join("\n") + "\n");
console.log(`trusted-artifact-manifest units=${units.length / 3} root=${root}`);
