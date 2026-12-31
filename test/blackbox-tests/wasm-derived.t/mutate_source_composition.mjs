import { readFileSync, writeFileSync } from "node:fs";

const directory = process.argv[2];
if (!directory) throw new Error("usage: mutate_source_composition.mjs DIRECTORY");
const path = directory + "/link-manifest.json";
const manifest = JSON.parse(readFileSync(path, "utf8"));
const edge = manifest.import_edges.find(edge => edge.consumer === "A_wasm_main" && edge.kind === "tag" &&
  edge.namespace === "melange.unit.Z_wasm_shared" && edge.provider_export === "ocaml_exception");
if (!edge) throw new Error("actual C tag edge absent");
edge.provider = "Other_tagged";
writeFileSync(path, JSON.stringify(manifest, null, 2) + "\n");
console.log("actual-source negative: redirect only A tag object to independent provider (same shape, wrong identity)");
