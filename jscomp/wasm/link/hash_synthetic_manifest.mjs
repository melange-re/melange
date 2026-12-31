import { readFileSync, writeFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { join } from "node:path";

const directory = process.argv[2];
if (!directory) throw new Error("usage: hash_synthetic_manifest.mjs DIRECTORY");
const path = join(directory, "synthetic.mwlink");
const hash = path => createHash("sha256").update(readFileSync(path)).digest("hex");
const lines = readFileSync(path, "utf8").split("\n").map((line, index) => {
  if (!line.startsWith("u ")) return line;
  const fields = line.split(" ");
  if (fields.length !== 5) throw new Error(`malformed sidecar line ${index + 1}`);
  const name = Buffer.from(fields[4], "hex").toString("utf8");
  fields[1] = hash(join(directory, name));
  fields[2] = hash(join(directory, name.replace(/\.cmw$/, ".wasm")));
  return fields.join(" ");
});
writeFileSync(path, lines.join("\n"));
console.log("synthetic digests bound: CMW and Builder-generated Wasm only");
