# Private CMW v1 producer contract

`Melange_wasm_unit_info.encode` is the only CMW encoder. It accepts the typed
record directly from the live `Melange_wasm_capture.t` lowering; no printed
Lambda, JSON Lambda, input Marshal, or external artifact is parsed. The binary
is deterministic for equal inputs and equal CMI/revision evidence.

All integer lengths/counts are unsigned 32-bit little-endian. Strings are a
length followed by exactly that many UTF-8/source bytes (do not assume UTF-8
for arbitrary source paths). An evidence field is `00 + string(reason)` for
unknown/error evidence or `01 + string(value)` for known evidence. A CRC digest
is `00` for absent or `01 + string(hex)` when present. After the four bytes
`MCMW`, fields appear in this exact order:

1. `version:u32 (=1)`, `format:string (=melange-private-cmw)`, `report_abi`,
   `compiler_syntax`, `compiler_revision:evidence`, `module_name`.
2. `cmi_digest`, `cmi_path`, `cmi_sign`, all evidence; `cmi_all_cmi_crcs`, a
   count-prefixed list of `(unit_name:string,digest)`.
3. `source_filename`, `output_prefix` as evidence and
   `main_module_block_size:u32`.
4. `required_globals`: each has `module_name`, `export_name` and one-byte kind
   (`00=Module_root`, `01=Exception_symbol`). Only declared module roots and the
   separately declared canonical EH signature may drive the graph.
5. `exports`: `(source_name,ordinal:u32,value_kind=00/eqref)`. These are the
   actual `export_identifiers`, in source order, with main block size checked.
6. `type_identities`: `(scope,identity,representation)`. The current bounded
   physical representation is deliberately universal `eqref` values, signed
   i31 immediates, the shared nominal block and the exact fixed closure
   convention. A complete transitive OCaml Types-ID closure is not asserted;
   CMI and root/nominal ABI mismatches must fail closed rather than infer one.
7. `signatures`: `(owner,export_name,parameters,results,convention)` where
   arity is explicit and each parameter/result is a string. `tags` has
   `(owner,export_name,payload-types)`. The shared native EH tag is
   `melange.unit.<owner> / ocaml_exception` with one `eqref` payload (the
   original OCaml exception aggregate); generative constructor identity is
   retained in that aggregate. A producer without required predecessors defines
   the native tag. A dependent imports it from the CMW-declared canonical owner,
   the first required module root, and may re-export the alias. Independent
   multi-root composition requires an explicit owner and never infers identity
   from textual imports; it is not an implicit cross-program compatibility
   guarantee.
8. `canonical_root`: the persistent Lambda global symbol (`unique_toplevel_name`
   with the captured `!` convention), for example `Z!`. It is not a guessed CMI
   path or a unit-name hash.
   `root_layout` follows immediately and is the encoded nominal layout string:
   `CMW.root.ml-block.v1:tag+i32,length+i32,fields[16]:eqref;tag248=generative-constructor`.
   Closure layout is `code:funcref,arity:i32,captured[16]:eqref` with a
   16-parameter common typed function signature and a closure parameter.
   `CMW.call.ml-closure.v1` requires exact runtime arity.
9. `registration_table`: own row then one row for each required module, with
   `(import_module,import_name,export_name,function_name,arity)`. The first
   two are logical CMI unit names, not raw host namespaces. The reader derives
   and validates the actual `melange.unit.<unit>` namespace, root/global,
   registration and initialization bindings from these explicit rows. No direct
   source-call imports are fabricated: calls go through the shared root closures.
   `Main` aliases the actual registered root global, not a new copy. Main/main
   and roots are explicit, never inferred from imports or traversal order.
10. `integer_representation` and a length-prefixed list of `unknowns`.

Artifact content SHA256 belongs in D's separate trusted linker manifest. Do not
introduce a self-referential digest field. `compiler_revision` is compared with
the linker's own generated `Git_commit.version`; this is reproducible build-tree
provenance, not trust inference, a content hash of uncommitted compiler source,
or a semantic compatibility proof. No native host floor, public Dune syntax,
complete stdlib/OCaml type semantics, or production backend is implied.

Explicit `raise`/`try ... with`/`reraise` of the bounded constructor-identified
exceptions use the canonical native Wasm EH tag. Native integer traps, traps
from invalid nominal casts, and implementation bounds checks are not translated
into OCaml exception constructors and do not become catchable by OCaml handlers.
They remain host-visible failures. Runtime integer division/modulo and array
bounds therefore do **not** have full OCaml runtime-error equivalence yet.

The owned `entry/test/run.sh` is the compiler-derived smoke integration. It
covers compiler-boxed `ref` values captured by closures through their actual
mutable objects; the lowerer also rejects a direct `Lmutlet` free-variable
capture rather than capturing only its current contents. The raw-Lambda guard is
defensive and is not claimed to be source coverage for a distinct frontend form.
It compiles two real ML units, byte-compares JS and CMJ with the feature disabled,
and uses explicit WebAssembly Global/function/tag imports in Node and Bun. Run
it only after building `bin/melc.exe`. Its output is not interchangeably
identical with the earlier hand-built writer's separate acceptance suite.
