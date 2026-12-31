// Every input file is constructed solely by writer_acceptance.exe through
// the typed AST/validator/encoder. No research fixtures are read.
"use strict";
import fs from "node:fs";
import assert from "node:assert/strict";

const bun = typeof globalThis.Bun === "object" && globalThis.Bun !== null;
const version = bun ? Bun.version : process.version;
console.log(`HOST_VERSION engine=${bun ? "Bun" : "Node"} version=${version}${bun ? "" : ` v8=${process.versions.v8}`}`);
console.log("HOST_FLAGS none; required final-EH opcodes are mandatory");
console.log("REQUIRED_FEATURES WebAssembly.GC final-try_table/exnref typed-functions qualified-tails: no fallback");
assert.equal(process.argv.length, 4, "usage: writer_acceptance.mjs B.wasm A.wasm");
function moduleFromWriter(path) {
  const bytes = fs.readFileSync(path);
  assert.equal(bytes.subarray(0, 8).toString("hex"), "0061736d01000000");
  let module;
  try {
    // Synchronous validation proves that no pending Promise is left unchecked.
    module = new WebAssembly.Module(bytes);
  } catch (error) {
    throw new Error(`REQUIRED HOST FEATURE OR GENERATED BINARY FAILURE (${path}): ${error.message}`, { cause: error });
  }
  console.log(`WRITER_MODULE ${path} bytes=${bytes.length}`);
  return module;
}
const bModule = moduleFromWriter(process.argv[2]);
const aModule = moduleFromWriter(process.argv[3]);
let b, a;
try {
  const bi = new WebAssembly.Instance(bModule);
  b = bi.exports;
  const ai = new WebAssembly.Instance(aModule, {
    "acceptance.b": {
      identity: b.identity,
      throw: b.throw,
      cycle: b.cycle,
      functionAlias: b.functionAlias,
      callbacks: b.callbacks,
      Packet: b.Packet,
      even: b.even,
    },
  });
  a = ai.exports;
} catch (error) {
  throw new Error(`GENERATED UNIT LINK/FEATURE FAILURE: ${error.message}`, { cause: error });
}

let checks = 0;
function equal(actual, expected, label) {
  checks += 1;
  assert.strictEqual(actual, expected, label);
}
function same(actual, expected, label) { equal(actual, expected, label); }
function throwsNative(action, verify, label) {
  checks += 1;
  assert.throws(action, error => {
    assert.ok(error instanceof WebAssembly.Exception, "native exception, not JS Error");
    verify(error);
    return true;
  }, label);
}

function run() {
  // Mutation, cycles, recursive struct types/subtypes, arrays, casts/i31.
  equal(b.gcWork(5), 903, "recursive struct cycle + array defaults/mutation + subtype/cast/i31");
  equal(a.sharedCycle(0), 1, "same typed cyclic object visible through imported mutable global");
  equal(b.gcWork(0), 893, "GC value mutation is repeatable");
  equal(b.nodeValue(5), 5, "single-field struct roundtrip");
  equal(b.nodeValue(0), 0, "single-field zero roundtrip");
  equal(b.defaults(3), 45, "array defaults, set/get/len");
  equal(b.sumLoop(100), 5050, "blocks, loops, conditional and direct branches");
  equal(b.f64(6, 4), 34, "f64 arithmetic body");
  equal(b.i64(), 0n, "i64 minimum, clz and mask");

  // Typed ref.func identity plus direct / ref / qualified-tail call forms.
  equal(b.callRef(37), 37, "typed reference call through ref.func/local");
  equal(a.callRef(39), 39, "cross-unit imported typed reference call");
  equal(b.directTail(100000), 1, "deep direct qualified tail");
  equal(b.tailRef(b.directTail, 100000), 1, "qualified tail through typed ref");
  equal(b.even(100000), 1, "self-recursive qualified tail");
  equal(a.odd(100000), 1, "cross-unit odd/even mutual tail");

  // The canonical B-defined tag and structured global/table are imported by A.
  equal(a.PacketAlias, b.Packet, "tag export/import identity");
  equal(a.cycleAlias, b.cycle, "typed structured-global identity");
  equal(a.functionAlias, b.functionAlias, "typed ref.func global export/import identity");
  equal(a.callAlias(), 171, "in-Wasm call_ref through canonical function global");
  equal(a.callbacksAlias, b.callbacks, "typed table import/export identity");
  equal(a.PacketAlias instanceof WebAssembly.Tag, true, "native tag runtime object");

  // Final EH: catch/catch_ref inside try_table, then identity-preserving throw_ref.
  const token = { payload: "accepted" };
  equal(a.catch(token), 222, "native tag/payload catch across two modules");
  for (const callee of [b.throw, a.rethrow]) {
    throwsNative(() => callee(token), error => {
      equal(error.is(b.Packet), true, "canonical foreign tag on rethrow");
      equal(error.getArg(b.Packet, 0), 222, "native numeric payload");
      same(error.getArg(b.Packet, 1), token, "exact externref payload identity");
    }, "native throw / try_table catch_ref / throw_ref");
  }
  console.log(`HOST_ASSERTIONS ${checks} passed, 0 failed`);
}
run();
