# Private CMW v4 producer contract

`Wasm_shape.Cmw_info` owns the bounded CMW encoder and decoder shared by
lowering and linking. Its input is the typed record from the live
`Melange_wasm_capture.t` lowering. No printed Lambda, JSON Lambda, native
OCaml `Marshal`, or textual export-name inference supplies provenance.

All lengths and unsigned counts are 32-bit little-endian integers. Every
string is a length followed by explicit UTF-8/source bytes (normal `string`
fields are checked UTF-8). Decoding consumes the exact bounded input: a
truncation, unsupported version, invalid field, count beyond its limit, or
trailing byte is an error. The default total bound is 1 MiB. Evidence is
`00 + string(reason)` for unknown/error or `01 + string(value)` for known;
an optional CMI CRC is absent or a 32-lowercase-hex digest. An evidence field
for a path has the same tags with the dedicated path-size bound.

After `MCMW`, the fields have this exact order:

1. `version:u32 (=4)`, `format:string (=melange-private-cmw)`, `report_abi`,
   `compiler_syntax`, `compiler_revision:evidence`, `module_name`.
2. `cmi_digest`, `cmi_path`, `cmi_sign`, all evidence, and
   `cmi_all_cmi_crcs`, the count-prefixed `(unit_name, optional hex digest)`
   list from the actual CMI.
3. `source_filename`, `output_prefix` evidence and `main_module_block_size:u32`.
4. `required_globals`, each a unit, export name and one-byte kind
   (`00=Module_root`, `01=Exception_symbol`). Only these explicit graph inputs
   may introduce runtime dependencies.
5. `exports`: source name, full-Main-block ordinal and one-byte value kind
   (`00=Eqref`, `01=Closure`). The unique ordinals must cover the exact whole
   block and occur in deterministic order.
6. `export_shapes`, exactly one aligned row per export. Every row carries its
   source name and a bounded recursive value: a physical-provenance shape,
   optional ordered `Lfunction` activation stages, and nested physical evidence.
   Nested evidence is `00` for absent, `01 + value` for the callable result of
   one activation, or `02 + count + values` for immediate container fields.
   Absence is never inferred staging. Stages follow application depth and may
   repeat or decrease (`[2;1]` is not sorted); arities are `0..16` with at most
   16 stages. Recursive shapes/evidence share explicit depth and node bounds.
   The vocabulary distinguishes unknown, non-function and callable/container
   evidence; the binary CMW is not a permissive JSON signature.
   `language_parameters` is the entire
   CMI arrow chain, while signature `parameters` covers the proven first
   executable Lambda stage. When a selected or partially-applied value has no
   common runtime stage, its CMW `stages` stays `None`: the signature retains
   the widest CMI call envelope and its residual, not invented physical stages.
   `language_result` is the CMI residual for the corresponding signature
   prefix, not a terminal result projected past later stages.
7. `type_identities`, `signatures` and `tags`. A typed signature includes
   physical parameters/results, call convention and canonical CMI arrow
   parameters (the whole chain) and the residual after the physical activation.
   Its proven first activation agrees with its physical arity. A `None` stage
   means dynamic activation: no single physical arity is asserted by export
   provenance. Such a signature requires a physical arrow prefix matching its
   full CMI call envelope; an annotation alone cannot prove callability. Zero,
   empty and mismatching activation signatures are rejected. Actual Lambda
   zero-arity activation frames are retained; later, repeated and
   non-monotonic stages retain their source order as well.
   The shared native EH tag is `melange.unit.<owner> / ocaml_exception` with
   one `eqref` payload (the original OCaml exception aggregate, retaining the
   generative constructor). A dependent imports the explicit canonical owner.
8. `canonical_root`, `root_layout`, the explicit registration table,
   `initialization_export`, `main_export`, `root_global_export`, and
   `integer_representation`. The root layout is the nominal
   `CMW.root.ml-block.v1:tag+i32,length+i32,fields[16]:eqref;tag248=generative-constructor`.
   Cross-unit calls use `CMW.call.ml-closure.v2`, the common 16-argument
   closure convention and the exact runtime activation. Calls use shared-root
   closures, never fabricated direct imports from inferred source names.
9. The bounded list of unknown/error diagnostics.

Imported metadata is loaded from the explicit Wasm-unit output directory, not
from the JavaScript output directory or an inferred name. A structured import
requires actual CMW evidence. Lowering compares its unit identity, actual CMI
path/CRC set and own digest; it also obtains the ordered CMJ export names from
the JavaScript backend's own typed decoder. The CMJ framing check and that
callback do not duplicate the backend's `Marshal` record layout. Ordinary CMI
record declarations needed only by source annotations are read from the real
resolution directories, recursively checked against their requester's CRCs,
and never added as runtime imports. Typedtree annotations exist before CMI
saving. When CMI saving renumbers their source-local declaration identifiers,
the capture also retains the declaration's stable [Types.Uid.t] from the final
Typedtree environment. Lowering uses that exact UID only within the checked
current-unit declaration table; serialized CMI paths retain exact [Ident.same]
matching. No UID hint or record lookup is keyed by a bare type name.

Wholly-integer mutable records, arrays and refs are valid structured controls.
Every import with a CMI value declaration, and every CMI-checked link unit,
also undergoes the shared bounded [Wasm_shape.Cmi_provenance.validate]
comparison. It recursively reconciles actual CMI arrows, concrete/tuple/array/
record shapes, immediate fields, activation stages and nested residuals with
the canonical CMW evidence keyed by source name and export signature. Known
record identities and every required callable arrow must agree recursively;
CMW cannot add callable evidence to an opaque/non-callable CMI result or erase
one that the CMI requires. Unknown or abstract structure permits only
non-callable physical fallback; it never proves a callable projection.
Exceptions and module-only runtime exports do not require value declarations.
Non-callable structural erasure remains compatible. A mismatch rejects
lowering, link validation and composition before host execution, without
rewriting JavaScript/CMJ or emitting rejected-unit CMW/Wasm.
[test_augmented_provenance.sh](../../../test/blackbox-tests/wasm-derived.t/test_augmented_provenance.sh)
exercises the original whole-root result forgery byte-for-byte plus callable
fields, nested results, deeper residuals and stage corruptions through the
production CMW codec. Its real-CMI positive controls compose and run on Node
and Bun.

Opaque function parameters and results, unresolved/raw aliases, and mutations
of callable-containing containers are not justified by a non-callable CMI
annotation: the actual retained provider shape governs rejection. Call and
mutation checks recurse through compatible source/CMI containers. A partial
activation cannot be inferred from nonsensical textual arities; source Lambda
stages and the complete CMI residual arrows are the evidence.

Artifact SHA256 remains in the separate trusted linker manifest. CMW has no
self-referential content digest. `compiler_revision` is compared with the
linker's generated `Git_commit.version`; it is reproducible build-tree
provenance, not a hash of uncommitted compiler source, a semantic compatibility
proof, or a native-host floor.

The owned `entry/test/run.sh` remains the compiler-derived smoke integration.
Its real-unit checks compare ordinary JavaScript and CMJ artifacts, exercise
explicit WebAssembly Global/function/tag imports in Node and Bun, and cover
compiler-boxed mutable `ref` captures. Those checks do not establish a public
Dune/CMW syntax, complete OCaml/stdlib semantics, native Wasmtime execution, or
production-backend availability.
