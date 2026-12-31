import { readFileSync, writeFileSync } from "node:fs";

const [kind, input, output] = process.argv.slice(2);
if (!kind || !input || !output) throw new Error("usage: mutate_source_artifact.mjs compiler|cmi_digest|result_type INPUT OUTPUT");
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
} else {
  throw new Error("unknown mutation " + kind);
}
writeFileSync(output, bytes);
console.log("actual-source negative: " + mutation);
