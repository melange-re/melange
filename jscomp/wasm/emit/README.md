# Scope and validation of the private typed core-Wasm writer

This directory is an additive, stdlib-only experimental emitter. It has no
Dune `public_name`, no compiler/Lambda dependency, no JS/runtime linkage, and
no integration into Melange's default targets.

## Deliberately bounded slice

The AST supports i32/i64/f64 arithmetic and conversions, typed locals/globals,
structured control flow, direct and typed-reference calls, direct and typed
qualified tail calls, Wasm-GC records/arrays/typed references (including
recursive and declared-subtype groups), optional standard `name` metadata,
and **final** exception handling (`try_table`, `catch`, `catch_ref`, `throw`,
`throw_ref`, and `exnref`). Standalone units can import/export functions,
mutable/immutable typed globals, bounded nullable typed tables, and native
tags with explicit result-free function signatures.

`Builder` assigns stable indices. It reserves and resolves recursive function
bodies, rejects unfinished definitions, and keeps imported-entity ordering.
`Encode.serialize` runs validation before deterministic emission. Malformed
index references, operand and result mismatches, label/catch arity errors,
invalid declared subtyping/mutable fields, non-defaultable GC defaults,
immutable global writes, bad names and configured entity/size overflows are
rejected. Public construction paths report `Validate.Invalid message` eagerly
or `Error message` from serialization. They never silently fall back to an
untyped binary string builder or to a supplied Wasm module.

The following are intentionally absent: linear memories/data, table mutation,
active/element expressions, SIMD/v128/threads, legacy EH (`try`, legacy `catch`,
`catch_all`, `delegate`, or legacy `rethrow`), algebraic effects,
JSPI/WasmFX, continuations, components/WIT/WASI adapters, start functions,
source maps, DWARF, ML semantic linking, or a claimed host operational floor.
There is no unchecked implementation of these features to enable in a future
target. Lowering-side exclusions still need tests when C lowers the ML slice.

`Debug` and entity labels preserve optional diagnostic/source annotations;
they are not a source-map contract. Declarative elements needed by `ref.func`
are synthesized in first-use order from globals and nested function bodies.
`array.len` has no type immediate. Final subtype prefix is `0x4f`, non-final
is `0x50`; both are golden-tested, as are final-EH opcodes and signed LEB128.

The AST intentionally exposes records for an independent writer implementation;
it is not a claim that every core-Wasm proposal or ML language feature is
supported. D/C integration must select this validated subset explicitly.

## Authoritative tests and exact host commands

`writer_acceptance.exe` builds **both acceptance modules from its own typed AST
via the writer**. It does not read the research probe, the rejected candidate
fixture, or any supplied Wasm module. It checks serialization twice for every
module before writing the two files.

From the workspace root:

```sh
nix --offline develop --no-write-lock-file '.?submodules=1#' --command \
  dune build @jscomp/wasm/emit/runtest
```

This runs the OCaml tests plus, exactly, with no feature fallback:

```sh
/Users/anmonteiro/.nix-profile/bin/node --no-warnings \
  jscomp/wasm/emit/writer_acceptance.mjs \
  _build/default/jscomp/wasm/emit/acceptance_b.wasm \
  _build/default/jscomp/wasm/emit/acceptance_a.wasm
/Users/anmonteiro/.nix-profile/bin/bun \
  jscomp/wasm/emit/writer_acceptance.mjs \
  _build/default/jscomp/wasm/emit/acceptance_b.wasm \
  _build/default/jscomp/wasm/emit/acceptance_a.wasm
```

Copies of the modules can instead be generated at chosen output paths:

```sh
nix --offline develop --no-write-lock-file '.?submodules=1#' --command \
  dune exec jscomp/wasm/emit/writer_acceptance.exe -- \
  /path/to/acceptance_b.wasm /path/to/acceptance_a.wasm
```

Use the same two module arguments, B then A, in the host commands above.
`--experimental-wasm-exnref` is rejected by this exact Node binary
(`v27.0.0-alpha.0.5.0`). It is not required on the tested versions and is not
used in the test alias. Bun `1.4.5` accepts that switch but does not require it;
its passing deterministic test command intentionally uses no switch.

The 30 checks on each of the named Node/V8 and Bun versions cover separate
compilation and instantiation of the two writer-generated units; typed
function/global/table imports and exports; a `ref.func`-initialized typed
function global; recursive mutable struct cycles; array defaults,
construction, mutation, reads and length; declared struct subtypes;
`ref.test`, `ref.cast` and i31 operations; numeric operations and
structured control; direct/reference/deep qualified-tail calls; and final EH
with both ordinary payload catch and identity-preserving `catch_ref`/`throw_ref`.
The host checks that native `WebAssembly.Exception` class, exact canonical tag
and exact JS structured payload identity survive a foreign-module rethrow.
Exceptions also propagate to an explicit JS catcher; there is no JS-cast,
WASI, legacy-EH, typed-function stub, or handwritten-Wasm fallback.

Standing result: 42 OCaml golden/negative assertions across two test programs
(35 in `test_emit`, 7 in `writer_contract`), one standalone two-module
acceptance generator, and 30 runtime checks per host. These numbers are
outputs, not a claim of feature coverage outside the test implementations.
See the implementation and runtime output for the authoritative list.

## Candidate fixture investigation

The earlier "unexpected fixture rewrite" was resolved from this thread's own
transcript. Its producing and subsequent edit commands, timestamps, hashes,
source versions and failed validator diagnostic are preserved in
[candidate-history/README.md](candidate-history/README.md). The rejected
prototype is retained as `.txt` evidence and is **not** compiled, used by any
test rule, or presented as host evidence. No process-generated delayed output
was found to have rewritten source. The currently passing two-unit acceptance
suite was freshly generated and validated after all encoder corrections.
