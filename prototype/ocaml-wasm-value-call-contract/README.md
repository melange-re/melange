# Standalone OCaml value/call evidence probe

This directory is a **non-compiler integration feature**. It is a standalone
host model plus an executable compiler observer and native source oracles. It
does not change production lowering, vendor code, existing Dune targets, ABI
documents, plans, or acceptance records. Nothing here freezes an interface or
claims that a value/call contract has been accepted.

Audit base: `dbdb2cbfdd72766e734a46c3bbdaaee9a3a6b912`.
Pinned melange-compiler-libs revision:
`c5a808411bd933bf42c0c0a804563452f2c193ad`.

## What is executable

- `value_call_contract.mli` / `.ml`: a small host-only representation model.
  Opaque callable handles require prevalidated typed authority, not raw block
  tags, source names, CMI CRCs/UIDs, or host success alone. Unknown and
  unsupported layout versions refuse. The model does not compile OCaml or emit
  Wasm.
- `test_value_call_contract.ml`: **87 assertions** covering block and array
  widths 0/1/2/16/17/18/33/64, computed bounds and mutation, descriptor
  mismatches, checked opaque invocation, zero stages, under/overapplication,
  independent callable results, transfer widths 0/1/2/16/17, and explicit
  refusal cases.
- `compiler_correspondence.ml`: actual `Parse.implementation`, `Typemod`,
  `Typedtree` iteration, `Translmod.transl_implementation`, and `Tmc.rewrite`.
  It walks real Typedtree/Lambda values and asserts selected correspondences;
  it is not a frontend syntax scanner. Inferred-CMI writing is disabled.
- `correspondence_source.ml`: the observer input. Its ordinary variants/GADTs,
  OR/alias/guard patterns, labels/defaults, functions, exception patterns,
  arrays, polymorphic variants, lazy value, and functor are observations, not a
  declaration that the current backend accepts them all.
- `semantic_programs.ml`: typed no-`Obj` native oracles for numeric, string,
  lazy, and equality behavior. Native output is not JavaScript/Wasm evidence.
- `REPORT.md`: the source audit, measured observations, and separable
  captain-review seams. `contract_proposal.json` is a **draft review record**;
  `accepted` is false.

## Run everything

From the repository root:

```sh
nix --offline develop --no-write-lock-file '.?submodules=1#' --command \
  sh prototype/ocaml-wasm-value-call-contract/run_probes.sh
```

Expected stdout for the checked fixture is:

```text
PASS value-call host-model: 87 assertions; model arbitrary layouts and stages are not backend guarantees
Compiler: 5.6.0~alpha1
Evidence: prototype/ocaml-wasm-value-call-contract/evidence
```

The runner requires the pinned vendor revision, clean tracked vendor/parent
worktrees, and a HEAD descended from the audit base with no tracked changes
outside this directory. The ancestor rule permits rerunning after the probe
itself is committed; it does not permit production edits. Native sources are
copied to a fresh scratch directory and compiled there. No `.cmi`, `.cmx`, `.o`,
or executable is intentionally retained in this directory.

The model can also be run alone:

```sh
nix --offline develop --no-write-lock-file '.?submodules=1#' --command \
  dune exec prototype/ocaml-wasm-value-call-contract/test_value_call_contract.exe
```

The observer can be run alone, optionally with `--full` for Typedtree and
printed raw/capture Lambda:

```sh
nix --offline develop --no-write-lock-file '.?submodules=1#' --command \
  dune exec prototype/ocaml-wasm-value-call-contract/compiler_correspondence.exe -- \
  prototype/ocaml-wasm-value-call-contract/correspondence_source.ml
```

## Pipeline and evidence boundaries

The observer executes Typedtree -> raw `Translmod` Lambda -> `Tmc.rewrite`.
The second stage uses the same code transform as the current local
`Lambda_simplif.simplify_lambda`; optional tail diagnostics do not alter code
and are not invoked by this observer. The production capture API is audited
but not imported or modified. JavaScript optimization passes and the production
Wasm lowerer are not run.

At both observed Lambda stages this fixture has 75 typed source binders, 125
Lambda binders, 73 source binders retained, and two unused source binders that
are not Lambda binders. Raw/capture binder sets are identical for this fixture.
This is neither a universal stamp-retention theorem nor evidence that native,
later JS, or other optimization stages are identical.

`evidence/` contains:

- `host-model.txt`: the 87-assertion result;
- `melange-raw-summary.txt` and `melange-raw-full.txt`: focused checks and
  complete actual Typedtree/Lambda output;
- `native-typedtree.txt`, `native-lambda.txt`, and `native-semantics.txt`:
  separately compiled native observations;
- `js-semantics.txt`: **NOT RUN**, because no JS oracle is executed here;
- `probe-environment.txt`: base/head/vendor/compiler/backend boundaries; and
- `SHA256SUMS`: hashes of every generated evidence file above.

No emitted Wasm, native/Wasm execution, JavaScript execution, semantic
cross-backend agreement, FFI behavior, or production acceptance is claimed.
