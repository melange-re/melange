import { readFileSync, writeFileSync } from "node:fs";

const directory = process.argv[2];
const kind = process.argv[3] || "tag";
if (!directory || !["tag", "root-kind"].includes(kind)) {
  throw new Error("usage: mutate_source_composition.mjs DIRECTORY [tag|root-kind]");
}
if (kind === "root-kind") {
  const input = directory + "/A_wasm_main.cmw";
  const bytes = readFileSync(input);
  const text = value => Buffer.concat([Buffer.from([value.length, 0, 0, 0]), Buffer.from(value)]);
  const root = Buffer.concat([text("Z_wasm_shared"), text("unit_root"), Buffer.from([0])]);
  const offset = bytes.indexOf(root);
  if (offset < 0 || bytes.indexOf(root, offset + root.length) >= 0) {
    throw new Error("actual CMW canonical Module_root frame is absent or ambiguous");
  }
  bytes[offset + root.length - 1] = 1;
  writeFileSync(input, bytes);
  console.log("actual-source negative: canonical Module_root changed to Exception_symbol; trusted hashes regenerated");
} else {
  const path = directory + "/link-manifest.json";
  const manifest = JSON.parse(readFileSync(path, "utf8"));
  const edge = manifest.import_edges.find(edge => edge.consumer === "A_wasm_main" && edge.kind === "tag" &&
    edge.namespace === "melange.unit.Z_wasm_shared" && edge.provider_export === "ocaml_exception");
  if (!edge) throw new Error("actual C tag edge absent");
  edge.provider = "Other_tagged";
  writeFileSync(path, JSON.stringify(manifest, null, 2) + "\n");
  console.log("actual-source negative: redirect only A tag object to independent provider (same shape, wrong identity)");
}
