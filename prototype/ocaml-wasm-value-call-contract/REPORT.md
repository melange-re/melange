# Value/call audit and captain-review interface

## Status and evidence discipline

This is a standalone, executable investigation on base
`dbdb2cbfdd72766e734a46c3bbdaaee9a3a6b912`, using
melange-compiler-libs `c5a808411bd933bf42c0c0a804563452f2c193ad`.
It is **not an accepted contract, ABI freeze, or production implementation**.
No production, vendor, capture, existing Dune, plan, or acceptance file is
changed. The generated `probe-environment.txt` records the actual HEAD and
execution boundaries; `evidence/SHA256SUMS` authenticates the retained outputs.

Three kinds of evidence are deliberately distinct:

1. the pure host model's 87 assertions;
2. actual Typedtree/Lambda forms produced by the pinned compiler libraries;
3. independent native source-oracle output.

Neither a successful model run nor successful frontend translation proves that
the current Wasm backend can lower the fixture. No JavaScript or Wasm backend
is executed by this probe.

## 1. Current source facts, kept on separate axes

### Values, fields, arrays, and integers

- `jscomp/wasm/lowering/melange_wasm_lowering.ml:59-60` defines `max_arity = 16`
  and `max_fields = 16`. Constant blocks and runtime `Pmakeblock` reject more
  than 16 fields (`:198-203`, `:552-585`). `Pfield`/`Psetfield` independently
  reject negative or >=16 indices (`:614-622`).
- Current generic arrays are not an already-general unlimited descriptor
  representation. `Pmakearray` for the supported generic/address/int cases uses
  the same 16-field `make_block` path (`:667-670`). Array lengths and computed
  indices use runtime checks (`:671-677`, `:683-698`). Record field access and
  dynamic array bounds are therefore separate checks in the model too.
- The lowerer documents signed-i31 arithmetic and a private 16-eqref call
  convention at `:79-87`; these are existing private implementation facts, not
  a newly proposed public ABI. The host model deliberately does not emulate
  target numeric overflow.
- No 64-slot GC-block limit was found or tested. No emitted GC descriptor,
  cast, or array representation is inferred from the host model.

### Function stages and call authority

- Existing `Shape.value` has `shape`, `stages : int list option`, and `nested`
  (`jscomp/wasm/shape.ml:4-23`). Shape validation independently bounds depth,
  fields, stages, and variables (`:24-96`). `Unknown` is not callable proof.
- `Language_type.function_value`/`expected_function` derive stage information
  from real Lambda parameter lists and nested result evidence
  (`jscomp/wasm/lowering/language_type.ml:220-269`). `infer_apply` checks known
  arrows/stages and refuses an application with no known remaining source/CMI
  arrow (`:842-907`).
- Production `emit_function` rejects Lambda arity >16 and closure captures >16
  independently (`melange_wasm_lowering.ml:221-245`). `typed_application`
  resolves each actual stage and retains a checked remaining-closure runtime
  for under/overapplication (`:353-538`). That internal runtime behavior is not
  the host model and is not a proposed arbitrary data-to-callable cast.
- The typed CMI subset currently accepts only `Asttypes.Nolabel` arrows and
  explicitly rejects labelled/optional arrows
  (`jscomp/wasm/lowering/cmi_type.ml:136-148`). There is no source-label
  accumulation rule to copy from this code. Source labels are erased from
  Lambda applications, so a future label/default adapter needs Typedtree
  evidence.

### Static control, exceptions, roots, and descriptors

- `Lstaticcatch` parameter lists and `Lstaticraise` argument lists independently
  reject >16 values (`melange_wasm_lowering.ml:837-865`). This is a different
  boundary from an ordinary `Lapply`, a function parameter list, or a module
  root. `Ltrywith` uses the separate exception/exnref path at `:826-836`.
- CMW validation caps `main_module_block_size` at 16 and requires exact export
  coverage/order (`jscomp/wasm/cmw_info.ml:240-272`). That root rule must not be
  confused with a generic-value-width rule or an activation-argument rule.
- CMW is a versioned, bounded codec, not permission to reinterpret arbitrary
  values. Defaults are `max_items=16384`, `max_unknowns=256`,
  `max_string_bytes=65536`, `max_path_bytes=4096`,
  `max_identifier_bytes=1024`, and `max_bytes=1048576`
  (`cmw_info.ml:74-91`). Format/version 4 is checked exactly (`:242-249`,
  `:365-370`). These decoder budgets are not logical vector caps for all data.
- `Cmi_provenance` supplies owner/digest/UID-scoped record and shape validation;
  it is not a callable-construction algorithm (`jscomp/wasm/cmi_provenance.mli`).
  Any future shared descriptor still needs exact owner/version/layout
  validation. A raw tag, foreign CMI identity, or `Unknown` alone grants no new
  representation or call authority.

## 2. Executed Typedtree -> Lambda observations

### Exact stages and binder identity

`compiler_correspondence.ml` calls the real parser/typechecker,
`Translmod.transl_implementation`, and `Tmc.rewrite`. This mirrors the current
code transform in `jscomp/core/js_implementation.cppo.ml:209-255` and
`jscomp/core/lambda_simplif.cppo.ml:118-124`. It does not run subsequent JS
compilation or native Lambda simplification. `Clflags.dont_write_files` is set
because `Typemod.type_implementation` otherwise writes an inferred CMI.

At both raw-Translmod and after-Tmc stages, the retained summary reports:

| observation | result |
| --- | ---: |
| typed source binders | 75 |
| Lambda binders | 125 |
| source/Lambda shared identities | 73 |
| source binders not bound in Lambda | 2 |
| raw-only / capture-only Lambda binders | 0 / 0 |
| functions / functors / switches / static handlers | 19 / 1 / 5 / 20 |

The two absent stamps are the unused `value` and `view` fields of the
`gadt_dispatch` `Witness` branch. Same-looking binders elsewhere retain
separate `Ident.t` stamps. The zero raw/capture difference is fixture-specific
and is not a claim about TMC-attributed programs or later native/JS passes.

Existing capture already collects exact `Ident.t -> Types.type_expr` entries
for source variable/alias patterns and declaration UIDs at snapshot time
(`jscomp/wasm/capture/melange_wasm_capture.ml:8-80`). It does **not** retain
`fp_arg_label`, the optional-default expression, or a complete source-pattern /
fresh-Lambda-parameter relation in its stored record. Such facts cannot be
reconstructed from the current capture alone. They require a captain-owned
adapter at the Typedtree-bearing snapshot hook or an earlier compiler callback;
no vendor edit is proposed or made here.

### Constructor, pattern, and control probes

Focused assertions, not just dump inspection, pass at both Lambda stages:

- `ordinary_dispatch` has source/runtime immediate tag `[0]` and block tags
  `[0;1]`; `gadt_dispatch` has block tags `[0;1;2]`. Constructor names,
  `Types.Uid.t`, result paths, constant/nonconstant counts, and local-type
  counts are retained in the full dump. The observation does not turn GADT
  local types into runtime arguments.
- OR arms are compared with `Ident.Set.equal`, not names or counts. Alias and
  guard fixtures also exercise mutable `ref` assignment and real Matching
  continuation forms. `separate_or_aliases` retains the three selected source
  aliases. The observed `or_alias_guard` zero-value static handlers are paired
  to same-label raises; ordinary `Lapply` nodes are never relabelled as exits.
- Exception cases inside tuple `match` expressions produce the larger real
  static arguments through `Translcore.transl_match`. Paired handler/raise
  widths 2, 16, and 17 are observed. Together with Matching's width 0 this
  completes the measured 0/2/16/17 matrix. Width 17 is frontend evidence that
  reaches the independently known >16 backend refusal boundary, not backend
  acceptance.
- `multi_stage` is nested Lambda functions of arities `[1;2]`. Partial and full
  calls are checked independently in the host model, with returned callable
  stage layouts checked at each boundary. No single source argument count is
  treated as a universal Lambda calling convention.
- `location_labeled` demonstrates label erasure at application sites. For each
  optional function, Typedtree `fp_param` identifies an option-valued runtime
  parameter (printed `*opt*`), while `Tparam_optional_default` separately
  identifies the source `offset` binding and literal default 3. The assertion
  checks that exact Lambda default match rather than assuming `offset` is a
  direct Lambda parameter. A names-only or reversed-label lookup would miss
  this relation.

The summary's ordinary call arities are 1, 2, 3, and 5 in this fixture. They
are observations, not accepted source-stage widths. Full identities, switch
tables, static arguments, optional defaults, calls, and functor forms are in
`evidence/melange-raw-summary.txt`; printed Typedtree and raw/capture Lambda
are in `evidence/melange-raw-full.txt`.

### Module roots

The fixture's `Root` and `Make` become actual module/functor Lambda forms;
`Make` has `is_a_functor=true` and a compiler-fresh module parameter. This
proves only what translation produced. It does not prove native functor
execution, universally stable source stamps, arbitrary-size CMW roots, or a
callable scalar representation.

## 3. What the host model establishes

`value_call_contract.mli` is deliberately narrower than a compiler contract.
Its executable semantics establish:

- independently checked block tags/indices, array identity/extent/version, and
  dynamic bounds for reads and writes;
- algebraic data and opaque callable values, with no raw-tag-to-callable cast;
- explicit `Unknown_observation` and schema-version refusal;
- authority-sealing constructors with documented prevalidation preconditions,
  not certification by the host engine;
- immutable saved argument prefixes and stage-local progress;
- checked next-callable layout between stages, zero-argument activations,
  terminal/overapplication handling, and positional order after an external
  adapter has resolved labels/defaults.

The 87 tests include arbitrary host layouts 0/1/2/16/17/18/33/64 and transfer
widths 0/1/2/16/17. These widths exercise model logic, not a proposal to lift
production's independent 16-value guards. The host integer/string/function
representations and successful calls say nothing about Wasm validation.

## 4. Native source oracle; JavaScript remains separate

`semantic_programs.ml` is typed source with no `Obj` or FFI. The pinned native
compiler 5.6.0~alpha1 actually produced:

- `max_int + 1 = -4611686018427387904`, `(-7)/2 = -3`,
  `(-7) mod 2 = -1`;
- `Printf.sprintf "%.12g" ... = "1.33333333333"`;
- structural and physical equality both `true` for this boxed-float example
  (not a general identity theorem), structural equality for a freshly built
  string, and escaped NUL/0xff output;
- one lazy evaluation after repeated forces, shared-lazy identity `true`,
  shared-array identity `false`, copied-array structural equality `true`, and
  observable aliased mutation;
- `Invalid_argument("compare: functional value")` for structural equality of
  the distinct lazy values whose payload includes a function.

These are literal native results in `evidence/native-semantics.txt`, not desired
outputs imposed on another backend. `evidence/js-semantics.txt` records **NOT
RUN**. No native/JS agreement, numeric range equivalence, formatting agreement,
lazy-equality agreement, or Wasm behavior is asserted. A backend owner must run
corresponding oracle programs before recording any JS results.

## 5. Captain-review seams and separability

These are minimum review obligations, not preauthorized implementation work.

1. **Typed observation adapter (separable but required before label/default
   lowering).** At the existing Typedtree-bearing capture hook, preserve exact
   source/runtime `Ident.t` relations, types, locations, argument labels,
   optional defaults, parameter grouping, source/fresh status, and exact Lambda
   stage. Fresh binders stay explicitly fresh. Do not replace this with bare
   names, syntax scanning, or a reverse-label heuristic. Unrecovered optional
   semantics refuse.
2. **Value operation interface (separable from calls).** Keep immutable/mutable
   blocks, arrays, indices, actual extent, descriptor version, and owner/layout
   validation distinct. Reject `Unknown` or unsupported versions for any new
   generic lowering. Do not infer GC descriptors or emit an interchangeable
   record/array/closure layout from host-model success.
3. **Callable authority and staged calls (depends on typed observations).**
   Expose only a locally validated callable authority with exact stage order
   and checked result layouts. Preserve the existing production proof path;
   do not add a raw closure-tag, CMI-identity, or type-variable cast. Extra
   arguments require the returned callable, and partial applications preserve
   their own argument prefix. A separate legacy compatibility path, if retained,
   remains explicitly separate from generic values.
4. **Logical-vector boundaries (separate dimensions).** Model and audit ordinary
   calls, function parameters/captures, module exports/roots, static arguments,
   and exception control independently. The existing 16 guards are real, as is
   raw Lambda width 17; removing any guard requires its own descriptor, stack/
   GC-root, CMW, emitter, and validation work. Decoder `max_items` is not a
   generic value cap and does not authorize that work.
5. **Roots, provenance, and GC descriptors (shared identity review).** Preserve
   current no-artifact/error behavior and exact CMW version/digest/UID/owner
   checks. A future shared layout or root vector needs checked identity and
   field sequence at both producer and consumer. CMI provenance alone cannot
   make a value callable or prove a physical descriptor.
6. **Backend oracle boundary (independent).** Native results stay native. Each
   JavaScript/Wasm semantic claim needs an actually executed backend oracle and
   separate retained output. No host/native result is an oracle substitute.

A narrow exact-stamp annotation addition is potentially extractable without
changing value representation, but it remains captain-owned and is not needed
to accept the current bounded unlabelled subset. By contrast, >16 logical
vectors, arbitrary GC layouts, optional/default erasure recovery, and generic
value-to-callable conversion are not independent one-line limit changes. The
model and observer in this directory are separable as evidence only; none of
those production extensions is completed or accepted here.

## 6. Validation coverage

The exact command in `README.md` completed successfully. It ran 87 host-model
assertions and all focused Typedtree/Lambda checks twice, produced native
Typedtree/Lambda dumps, executed all 15 native semantic cases, wrote an
explicit JavaScript-not-run record, and hashed eight generated evidence files.
There is no emitted Wasm or native/Wasm runtime result. No broad primitive
matrix, FFI, C ABI, public calling convention, or production acceptance was
added.
