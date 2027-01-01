# Standalone Wasm semantic catalog (first corpus)

This directory is **not registered with Dune** and **not a production compiler
mode**. It collects reproducible evidence from the pinned compiler on real
source programs. Generated CMI/CMJ/JS/capture/Wasm/CMW, logs, native binaries
and reports are written only to a newly supplied directory **outside git**.
The captain will decide if and when the reviewed runner is registered.

## What the evidence means

- `--experimental-wasm-lambda-capture=DIR` invokes the real, existing compiler
  route `Translmod -> Lambda_simplif -> melange_wasm_capture`, writing its own
  complete `Lambda.program` as `Module.lambda-capture`.
- A separate ordinary `melc` compilation generates CJS/CMJ/CMI without
  selecting a Wasm target. These files are kept and individually hashed.
- A separate `--experimental-wasm-lowering=UNITS` attempt is never inferred
  from a JavaScript result, Lambda node presence, or a successful source
  compile. Success requires actual nonempty `.wasm` and `.cmw` output for the
  relevant unit. No layer counts this as execution/conformance acceptance.
- `passed-JS` means Node **and Bun** ran the ordinary generated CJS and the
  evaluated export or cross-unit mutable/initialization assertions matched the
  checked oracle. `host-unavailable` is not a pass. A missing oracle or trace
  difference is `semantic-failure`. The report's `passed_js_case_count` counts
  this JS plane independently; a case still carries the separate raw
  `valid-unsupported` outcome when the private lowerer cannot handle it.
- `valid-unsupported` applies only to a valid frontend program whose JS remains
  valid but the private lowerer rejects without leaking a Wasm/CMW artifact;
  it is **not** a failing product acceptance assertion nor proof the language
  can never compile. These gaps are counted separately.
- `frontend-rejected` is distinguished from a frontend-accepted Lambda gap.
  A scenario declared intentionally invalid is accepted as that negative only
  when the observed diagnostic, capture absence and Wasm/CMW absence agree.
  Unexpected failure of a supposedly valid handwritten case is a failure of
  the catalog, never converted to a successful invalid/unsupported case.
- Every attempted lowering checks that ordinary JS, CMJ and CMI are unchanged;
  capitalization distinguishes lowercase source-based CJS filenames from the
  compiler's capitalized capture/module names and preserves ordinary relative
  paths. A cross-unit consumer gets a recorded symlink to its provider's actual
  JS in the external staging directory, keeping one provider instance and
  ordinary relative `require` resolution. No driver, Wasm or CMW output is
  fabricated for negative cases.

No percentage “OCaml support” is printed. The corpus is non-exhaustive and has
no inference about arbitrary programs, other revisions, other engines or the
JavaScript test host. Skipped, unsupported and invalid cases never count as
passed. This lane makes **no browser or four-host Wasm acceptance claim**.

## Inventory: 22 type-level forms

The capture reader follows the `Printlambda` output produced by the exact
compiler, not a scan of the source for `switch`, `==`, function application or
module syntax. Its JSON always contains all these constructor rows, including
zero observations: `Lvar`, `Lmutvar`, `Lconst`, `Lapply`, `Lfunction`, `Llet`,
`Lmutlet`, `Lletrec`, `Lprim`, `Lswitch`, `Lstringswitch`, `Lstaticraise`,
`Lstaticcatch`, `Ltrywith`, `Lifthenelse`, `Lsequence`, `Lwhile`, `Lfor`,
`Lassign`, `Lsend`, `Levent`, `Lifused`. `Lstringswitch` and runtime `%perform`
are not renamed into an integer `Lswitch`; source `effect` rejection is not
reachable `Pperform`.

`raw-primitive-counts.json` includes the actual `Printlambda` primitive
spellings and the normalized Lambda primitive counts where spelling is
unambiguous. `Pfield`, `Pfield_computed`, `Pmakeblock`, `Pduparray`,
float/access, comparison/equality and named external primitives encountered in
the captured Lambda are retained. Because `Printlambda` uses `==` and `!=` for
both integer and physical comparison, those two rows explicitly retain the
ambiguity rather than guessing. Per-unit JSON includes raw block tags, tag
labels/shapes, field indices, raw apply attributes, `Lsend` sites, function-site
arity rendering (where printed) and global module references. Compiler-inserted
id/aliases, match helpers, `Printlambda`-specific layout annotations and
compiler deduplication remain visible: counts are **observed Lambda site
counts**, not a hand-written source construct census. Frontend statuses are
kept separately. Absence is not proof of impossibility.

The `Global of categories` panel spans atomic/integer/pointer/float/unboxed
variants globally, with checked cross-unit mutation. A 16-field block and
17-field block distinguish observed field `15` and `16`. The 17-argument case
exercises actual high-arity definitions and call sites. These record current
evidence/gaps, not an immutable universal field or multi-argument limit.

Direct effect syntax is rejected by this frontend parser; `%match` is rejected as
an unknown builtin; `%resume/%reperform` currently lacks the Effect interface.
There are therefore no established reachable `Pperform/Presume/Preperform`
successes in this corpus. It does not use Obj, Marshal, dynlink, CFFI, a broad
stdlib excursion or a new runtime/engine.

## Real programs and identity evidence

`fixtures/ast_evaluator.ml` is a typed expression/binding/with interpreter,
including generative closures, nested environment lookup, functions,
recursion, `let` expansion and application-with. `fixtures/ledger.ml` performs
checked immutable account creation before applying mutations through two
ledger stages, with nested lookup, branch guards/static exits and loops. Both
use deterministic direct exports rather than broad file/network I/O.

`tools/cmi_reader.ml` is compiled with the actual vendored
`melange-compiler-libs` archives. It cross-checks `Cmi_format.read_cmi` with
`Env.read_signature`, not a guessed CMI parser or invented UID.
`cmi-identities.json` gives source CMI paths, the actual physical-file SHA-256
(`owner_file_sha256`), the vendor file digest (`Digest.file`, named `owner_crc`)
and the separate interface-signature CRC. `cmi-owner-map.json` lists real owner
artifacts and resolved imports. Import
CRCs are compared with an observed provider's own `signature_crc`, never with
its physical file digest. Declaration UIDs include repeated class/type/value
owners. `Owner_provider`, nested aliases and a shadowed local module exercise
actual cross-unit identity. `Owner_forge` is used only as the filename of a
temporary provider copy during the negative mismatch test.

The negative harness compiles both provider versions into separate temporary
directories, copies the resulting `Owner_forge.cmi`, compiles the valid consumer
once against the original interface, then uses the copied mismatched interface.
It requires rejected capture/lowering, no output Wasm/CMW, and byte-identical
ordinary JS/CMJ/CMI. It never overwrites a mutation victim in a real CMI
location. No `.mw` driver-alias support is assumed or invented. Artifact JSON
contains a content hash and physical paths for consumption by a later
reviewed validation pipeline.

## Portable reproduction

Pin/reuse the checked branch and submodule in a fresh checkout, build the
cached toolchain offline, then run the non-integrated tool:

```sh
nix --offline develop --no-write-lock-file '.?submodules=1#' --command \
  dune build bin/melc.exe @jscomp/stdlib/all
OUT=$(mktemp -d "$TMPDIR/wasm-semantic-catalog.XXXXXX")
python3 test/blackbox-tests/wasm-semantic-catalog/tools/catalog_driver.py \
  --root "$PWD" --output "$OUT" --no-build --generated 8
cat "$OUT/catalog-results.json"
cat "$OUT/cmi-identities.json"
cat "$OUT/raw-primitive-counts.json"
cat "$OUT/lambda-inventory.json"
cat "$OUT/lambda-primitives.json"
cat "$OUT/cmi-owner-map.json"

# Independent read-only capture reparse, invariant and report recomputation.
# It returns nonzero on a mismatch and does not rewrite the output directory.
python3 test/blackbox-tests/wasm-semantic-catalog/tools/catalog_driver.py \
  --root "$PWD" --output "$OUT" --check-existing-output
```

Inputs: this directory's `catalog.py`, `fixtures/*.ml`,
`oracles/*.jsonl`, the native assertion driver and the compiler at
`CHECKOUT/_build/default/bin/melc.exe`. The root must descend from
`dbdb2cbfdd72766e734a46c3bbdaaee9a3a6b912`, with MCL
`c5a808411bd933bf42c0c0a804563452f2c193ad`, and the offline `ocamlc`
must be `5.6.0~alpha1`. `--no-build` reuses only these exact cached tools; it
does not fall back to a PATH `melc`. Omitting it performs the pinned offline
build above. `--output` must be a new/empty external path; mixing output with
an older run is refused.

The runner sets `MELANGELIB` to `_build/default/jscomp/stdlib/.stdlib.objs/melange`
and `_build/default/jscomp/runtime/.js.objs/melange`, and `NODE_PATH` to the
checkout's `node_modules`. Experimental flags are passed `--flag=value`.
`tools/trace_runner.cjs` only executes available generated ordinary CJS:
`MELANGE_RUNTIME_ROOT=/absolute/checkout` is required by that adapter and
supplied by the runner. No unprivileged caller JS is evaluated outside the
generated artifacts. Node's optional experimental common-type flag is not
assumed; the installed node version does not accept it and generated CJS works
without it. Bun uses the same checked ordinary adapter, not a Wasm runtime.

Only the two full programs enter the tiny pinned `ocamlopt` / stdout
comparison; `tools/native_checks.ml` itself supplies the checked expectations.
Native binaries
and logs remain external. Integer overflow/div-zero, number representation,
byte/string behavior, lazy identity and evaluation order are explicitly **not
automatically native-conformant**. The ordinary Melange/JS oracle governs
unless a small native output is deliberately checked. This is not a Dune
runtime integration, native Wasmtime execution, or wide corpus runner.

`tools/random_fixture_generator.py --seed 20270101 --cases 8` emits typed-first
integer/string expressions with bounded let/if/comparison/list/record families
and a direct arithmetic expected value. No random byte stream is parsed as a
lambda or OCaml type. The full runner uses a fresh seed-derived source and
independent expectation for each case. `--seed N --generated K` changes the
small sample, not the valid handwritten corpus. The generated sources are in
the external output's `generated-sources/` and `random-source-list.jsonl`.

Raw report files: `catalog-results.json` (per-case stages/oracles/hashes/
owners' paths, catalog source SHA-256 snapshot, totals and remaining gaps),
per-unit and aggregate `lambda-inventory.json`, `lambda-primitives.json`,
`catalog-manifest.json`, `cmi-identities.json`, `cmi-owner-map.json`, `raw-primitive-counts.json`,
`commands.json`, `unaggregated-cases.json`, plus per-case invocation
logs. The read-only audit verifies the source snapshot against this directory;
run it from the same catalog revision. No generated report or capture is committed. Known gaps remain visible
as valid-unsupported, front-end rejections or unobserved rows, not silently
rewritten to pass or generalized into a long-term language whitelist.
