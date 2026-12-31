import { readFileSync, writeFileSync } from "node:fs";

const [directory, mode] = process.argv.slice(2);
if (!directory || !mode) throw new Error("usage: mutate_composition.mjs DIRECTORY sha|type|tag");
const manifest = JSON.parse(readFileSync(directory + "/link-manifest.json", "utf8"));
if (mode === "sha") {
  manifest.artifacts[0].cmw_sha256 = "0".repeat(64);
} else if (mode === "type") {
  manifest.import_edges.find(edge => edge.consumer === "A_wasm_main" && edge.import_name === "read_clock").provider_export = "mistyped_clock";
} else if (mode === "tag") {
  manifest.import_edges.find(edge => edge.consumer === "A_wasm_main" && edge.kind === "tag").provider_export = "wrong_ocaml_exception";
} else {
  throw new Error("unknown mutation " + mode);
}
writeFileSync(directory + "/link-manifest.json", JSON.stringify(manifest, null, 2) + "\n");
console.log("targeted negative mutation: " + mode);
