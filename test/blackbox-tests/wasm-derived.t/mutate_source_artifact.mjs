import { readFileSync, writeFileSync } from "node:fs";

const [kind, input, output] = process.argv.slice(2);
if (!kind || !input || !output) {
  throw new Error("usage: mutate_source_artifact.mjs compiler|cmi_digest|result_type|root_export|foreign-revision-cmw INPUT OUTPUT");
}
const bytes = readFileSync(input);
let mutation;
if (kind === "compiler") {
  const from = Buffer.from("5.6.0~alpha1");
  const to = Buffer.from("6.6.0~alpha1");
  const offset = bytes.indexOf(from);
  if (offset < 0) throw new Error("compiler identity field absent");
  to.copy(bytes, offset);
  mutation = "wrong compiler with structurally valid CMW/rehashed digest";
} else if (kind === "cmi_digest") {
  const match = bytes.toString("latin1").match(/(?<![0-9a-f])[0-9a-f]{32}(?![0-9a-f])/);
  if (!match || match.index === undefined) throw new Error("own BLAKE128 field absent");
  bytes[match.index] = bytes[match.index] === 48 ? 49 : 48;
  mutation = "wrong own CMI identity with rehashed CMW";
} else if (kind === "result_type") {
  const frame = Buffer.concat([Buffer.from([5, 0, 0, 0]), Buffer.from("eqref")]);
  const offset = bytes.lastIndexOf(frame);
  if (offset < 4) throw new Error("typed result frame absent");
  Buffer.from("i31re").copy(bytes, offset + 4);
  mutation = "wrong typed function result with rehashed CMW";
} else if (kind === "root_export") {
  const from = Buffer.concat([Buffer.from([9, 0, 0, 0]), Buffer.from("unit_root")]);
  const to = Buffer.concat([Buffer.from([9, 0, 0, 0]), Buffer.from("use_cycle")]);
  const text = value => Buffer.concat([Buffer.from([value.length, 0, 0, 0]), Buffer.from(value)]);
  const requiredOffset = bytes.indexOf(Buffer.concat([text("Z_wasm_shared"), from]));
  const ownPrefix = Buffer.concat([text("A_wasm_main"), text("A_wasm_main")]);
  const ownOffset = bytes.indexOf(ownPrefix);
  // Keep the consumer's own registration row valid. CMW v1 lists it before
  // the provider row; match that row by its provider identity, not occurrence.
  const registrationPrefix = Buffer.concat([text("Z_wasm_shared"), text("Z_wasm_shared"), from]);
  const registrationOffset = bytes.indexOf(registrationPrefix);
  if (requiredOffset < 0 || ownOffset < 0 || registrationOffset < 0) {
    throw new Error("dependent required-root/registration frames absent");
  }
  if (bytes.subarray(ownOffset, ownOffset + ownPrefix.length + from.length).indexOf(from) !== ownPrefix.length) {
    throw new Error("own registration row was not preserved");
  }
  to.copy(bytes, requiredOffset + text("Z_wasm_shared").length);
  to.copy(bytes, registrationOffset + registrationPrefix.length - from.length);
  mutation = "dependent root points to unary shared export, with fresh trusted artifact hashes";
} else if (kind === "foreign-revision-cmw") {
  const revisions = [...bytes.toString("latin1").matchAll(/(?<![0-9a-f])[0-9a-f]{40}(?![0-9a-f])/g)];
  if (revisions.length !== 1) throw new Error("expected exactly one compiler source revision; found " + revisions.length);
  const revision = Buffer.from(revisions[0][0]);
  revision[0] = revision[0] === 48 ? 49 : 48;
  revision.copy(bytes, revisions[0].index);
  if (revision.toString() === revisions[0][0]) throw new Error("foreign compiler revision was not changed");
  mutation = "both real CMW units declare an independent producer revision; trusted artifact hashes regenerated";
} else {
  throw new Error("unknown mutation " + kind);
}
writeFileSync(output, bytes);
console.log("actual-source negative: " + mutation);
