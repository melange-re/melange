#!/usr/bin/env bash
# Declaration identity, not bare type names, must drive CMI/CMW provenance.
set -euo pipefail
ROOT=${DUNE_SOURCEROOT:-$(git rev-parse --show-toplevel)}
CC="$ROOT/_build/default/bin/melc.exe"
LINK="$ROOT/_build/default/jscomp/wasm/link/melange_wasm_link.exe"
GEN_SYNTHETIC="$ROOT/_build/default/jscomp/wasm/link/gen_synthetic.exe"
MANIFEST="$ROOT/jscomp/wasm/link/make_artifact_manifest.mjs"
HASH_SYNTHETIC="$ROOT/jscomp/wasm/link/hash_synthetic_manifest.mjs"
BUILD_ROOT=$(cd "$ROOT/_build/default" && pwd -P)
export MELANGELIB="$BUILD_ROOT/jscomp/stdlib/.stdlib.objs/melange${MELANGELIB:+:$MELANGELIB}"
BASE=$(mktemp -d "${TMPDIR:-/tmp}/wasm-owner-identity.XXXXXX")
SRC="$BASE/src"
mkdir -p "$SRC"

cat >"$SRC/ZOw_ref_types.ml" <<'EOF'
type 'a ref = { mutable a : 'a; mutable b : 'a }
let make () : int ref = { a = 5; b = 6 }
EOF
cat >"$SRC/AOw_ref_consumer.ml" <<'EOF'
let value = let cell = ZOw_ref_types.make () in cell.a <- 7; cell.a + cell.b
EOF
cat >"$SRC/ZOw_stdref.ml" <<'EOF'
let cell = ref 4
let () = cell := 5
let get () = !cell
let callable_cell = ref (fun n -> n + 1)
let marker = 2
EOF
cat >"$SRC/AOw_stdref_consumer.ml" <<'EOF'
let result = ZOw_stdref.get () + ZOw_stdref.marker
EOF
cat >"$SRC/ZOw_absref.mli" <<'EOF'
type 'a ref
val v : (int -> int) ref
EOF
cat >"$SRC/ZOw_absref.ml" <<'EOF'
type 'a ref = { mutable contents : 'a }
let v : (int -> int) ref = { contents = fun x -> x + 1 }
EOF
cat >"$SRC/AOw_abs_consumer.ml" <<'EOF'
type box = { contents : int -> int }
let b : box = Obj.magic ZOw_absref.v
let result = b.contents 41
EOF
cat >"$SRC/ZOw_coll_provider.ml" <<'EOF'
type box = { x : int }
let good = 1
let poison : box = { x = Obj.magic (fun y -> y + 1) }
EOF
cat >"$SRC/AOw_nocoll.ml" <<'EOF'
let result = ZOw_coll_provider.good + 1
EOF
cat >"$SRC/AOw_coll.ml" <<'EOF'
type box = { x : int -> int }
let result = ZOw_coll_provider.good + 1
EOF
cat >"$SRC/ZOw_inner_types.ml" <<'EOF'
type box = { call : int -> int }
EOF
cat >"$SRC/ZOw_outer_types.ml" <<'EOF'
type box = { inner : ZOw_inner_types.box; n : int }
EOF
cat >"$SRC/ZOw_nested_provider.ml" <<'EOF'
type box = { value : ZOw_outer_types.box }
let make () : box = { value = { inner = { call = (fun n -> n + 1) }; n = 1 } }
EOF
cat >"$SRC/AOw_nested_consumer.ml" <<'EOF'
type box = { call : int }
let nested : ZOw_nested_provider.box = ZOw_nested_provider.make ()
let result = (nested.value.inner).call 41
EOF
cat >"$SRC/AOw_local_flat.ml" <<'EOF'
type flat = { mutable left : int; mutable right : int }
let value =
  let identity (cell : flat) = cell in
  let cell = identity { left = 5; right = 6 } in
  cell.left <- 7;
  cell.left + cell.right
EOF
cat >"$SRC/AOw_poly_flat.ml" <<'EOF'
type 'a cell = { mutable payload : 'a }
let value =
  let identity (cell : int cell) = cell in
  let cell = identity { payload = 41 } in
  cell.payload <- 42;
  cell.payload
EOF
cat >"$SRC/ZOw_shadow.ml" <<'EOF'
type flat = { mutable contents : int }
let exposed = { contents = 41 }
let value = exposed.contents
EOF
cat >"$SRC/AOw_shadow_nested.ml" <<'EOF'
let from_provider = ZOw_shadow.value
let result =
  let module Shadow = struct
    type flat = { mutable contents : int -> int }
  end in
  let cell = { Shadow.contents = fun n -> n + 1 } in
  cell.contents <- (fun n -> n + 2);
  cell.contents from_provider
EOF

ordinary() {
  local dir=$1 name=$2
  shift 2
  mkdir -p "$dir/js" "$dir/units"
  if test -f "$SRC/$name.mli"; then
    "$CC" -I "$dir/js" "$@" -o "$dir/js/$name.js" "$SRC/$name.mli"
  fi
  "$CC" -I "$dir/js" "$@" -o "$dir/js/$name.js" "$SRC/$name.ml"
  cp "$dir/js/$name.js" "$dir/$name.before.js"
  cp "$dir/js/$name.cmj" "$dir/$name.before.cmj"
  cp "$dir/js/$name.cmi" "$dir/$name.before.cmi"
}

unchanged() {
  local dir=$1 name=$2
  cmp "$dir/$name.before.js" "$dir/js/$name.js"
  cmp "$dir/$name.before.cmj" "$dir/js/$name.cmj"
  cmp "$dir/$name.before.cmi" "$dir/js/$name.cmi"
}

lowered() {
  local dir=$1 name=$2
  "$CC" -I "$dir/js" --experimental-wasm-lowering "$dir/units" \
    "$SRC/$name.ml" -o "$dir/js/$name.js"
  unchanged "$dir" "$name"
  test -s "$dir/units/$name.cmw"
  test -s "$dir/units/$name.wasm"
}

manifest() {
  local dir=$1 root=$2
  shift 2
  local manifest_units=()
  while test "$#" -gt 0; do
    local name=$1
    manifest_units+=("$name" "$dir/units/$name.cmw" "$dir/js/$name.cmi")
    shift
  done
  node "$MANIFEST" "$dir/$root.mwlink" "$root" "${manifest_units[@]}"
}

link_ok() {
  local dir=$1 root=$2
  "$LINK" validate "$dir/$root.mwlink"
  mkdir -p "$dir/linked"
  "$LINK" compose "$dir/$root.mwlink" "$dir/linked"
}

lower_reject() {
  local consumer_dir=$1 provider_dir=$2 provider=$3 consumer=$4 expected=$5
  ordinary "$consumer_dir" "$consumer" -I "$provider_dir/js"
  if test "$consumer_dir" != "$provider_dir"; then
    cp "$provider_dir/units/$provider.cmw" "$provider_dir/units/$provider.wasm" "$consumer_dir/units/"
  fi
  set +e
  "$CC" -I "$consumer_dir/js" -I "$provider_dir/js" \
    --experimental-wasm-lowering "$consumer_dir/units" \
    "$SRC/$consumer.ml" -o "$consumer_dir/js/$consumer.js" \
    >"$consumer_dir/$consumer.stdout" 2>"$consumer_dir/$consumer.stderr"
  local rc=$?
  set -e
  test "$rc" = 2
  grep -F "$expected" "$consumer_dir/$consumer.stderr"
  ! grep -F 'CMW/Wasm producer pair' "$consumer_dir/$consumer.stderr" >/dev/null
  unchanged "$consumer_dir" "$consumer"
  test ! -e "$consumer_dir/units/$consumer.cmw"
  test ! -e "$consumer_dir/units/$consumer.wasm"
  cmp "$consumer_dir/units/$provider.cmw" "$provider_dir/units/$provider.cmw"
  cmp "$consumer_dir/units/$provider.wasm" "$provider_dir/units/$provider.wasm"
  printf 'OWNER_IDENTITY_REJECTION consumer=%s diagnostic=%s artifact_free=true unchanged_js_cmj_cmi=true\n' \
    "$consumer" "$expected"
}

# Source annotations precede CMI saving, whose signature substitution may
# renumber their local path identifiers. The Typedtree environment supplies
# the stable declaration UID; repeated observations of it must resolve to one
# concrete current-unit CMI declaration, including an instantiated type
# parameter. Keeping same-named declarations in other CMIs cannot satisfy it.
for name in AOw_local_flat AOw_poly_flat; do
  directory="$BASE/$name"
  mkdir -p "$directory"
  ordinary "$directory" "$name"
  lowered "$directory" "$name"
  manifest "$directory" "$name" "$name"
  link_ok "$directory" "$name"
done

# This local two-field type is not Stdlib.ref. Its valid mutations and nested
# physical CMW provenance must remain supported.
mkdir -p "$BASE/user-ref"
ordinary "$BASE/user-ref" ZOw_ref_types
ordinary "$BASE/user-ref" AOw_ref_consumer
lowered "$BASE/user-ref" ZOw_ref_types
lowered "$BASE/user-ref" AOw_ref_consumer
manifest "$BASE/user-ref" AOw_ref_consumer ZOw_ref_types AOw_ref_consumer
link_ok "$BASE/user-ref" AOw_ref_consumer

# Real Stdlib.ref, including a callable cell, remains structural. Only this
# qualified declaration receives the one-contents-field interpretation.
mkdir -p "$BASE/stdref"
ordinary "$BASE/stdref" ZOw_stdref
ordinary "$BASE/stdref" AOw_stdref_consumer
lowered "$BASE/stdref" ZOw_stdref
lowered "$BASE/stdref" AOw_stdref_consumer
manifest "$BASE/stdref" AOw_stdref_consumer ZOw_stdref AOw_stdref_consumer
link_ok "$BASE/stdref" AOw_stdref_consumer

# Repeated names in three different declaring CMIs cannot change the owner of
# an external record's fields. The intentionally local box is not a substitute.
mkdir -p "$BASE/nested"
for name in ZOw_inner_types ZOw_outer_types; do
  ordinary "$BASE/nested" "$name"
done
for name in ZOw_nested_provider AOw_nested_consumer; do
  ordinary "$BASE/nested" "$name"
  lowered "$BASE/nested" "$name"
done
manifest "$BASE/nested" AOw_nested_consumer ZOw_nested_provider AOw_nested_consumer
link_ok "$BASE/nested" AOw_nested_consumer

cat >"$BASE/result_check.mjs" <<'EOF'
const [unit, specification] = process.argv.slice(2);
const g = (await import('./run.mjs')).__melange_wasm_composition;
const c = g.instances.get(unit);
c.exports.main();
for (const [ordinal, expected] of JSON.parse(specification)) {
  let actual = c.exports.get_export(ordinal);
  if (typeof actual !== 'number') actual = new WebAssembly.Global({value: 'i32'}, actual).value;
  if (actual !== expected) throw new Error(`${unit}/${ordinal}: ${actual} != ${expected}`);
}
console.log(`OWNER_IDENTITY_NODE_BUN_RESULT ${unit}`);
EOF
for case in AOw_local_flat AOw_poly_flat user-ref stdref nested; do
  cp "$BASE/result_check.mjs" "$BASE/$case/linked/check.mjs"
done
for directory in "$BASE/AOw_local_flat/linked" "$BASE/AOw_poly_flat/linked" "$BASE/user-ref/linked" "$BASE/nested/linked" "$BASE/stdref/linked"; do
  case $directory in
    *AOw_local_flat*) unit=AOw_local_flat; specification='[[0,13]]' ;;
    *AOw_poly_flat*) unit=AOw_poly_flat; specification='[[0,42]]' ;;
    *nested*) unit=AOw_nested_consumer; specification='[[1,42]]' ;;
    *user-ref*) unit=AOw_ref_consumer; specification='[[0,13]]' ;;
    *) unit=AOw_stdref_consumer; specification='[[0,7]]' ;;
  esac
  node --no-warnings "$directory/check.mjs" "$unit" "$specification"
  bun --bun "$directory/check.mjs" "$unit" "$specification"
done
printf 'OWNER_IDENTITY_VALID_REF_STDLIB_NESTED_AND_HOSTS_OK\n'

# An abstract provider ref cannot manufacture a callable field from its hidden
# implementation. Provider validation and consumer import both reject first.
mkdir -p "$BASE/abstract"
ordinary "$BASE/abstract" ZOw_absref
lowered "$BASE/abstract" ZOw_absref
manifest "$BASE/abstract" ZOw_absref ZOw_absref
set +e
"$LINK" validate "$BASE/abstract/ZOw_absref.mwlink" \
  >"$BASE/abstract/provider.stdout" 2>"$BASE/abstract/provider.stderr"
abstract_rc=$?
set -e
test "$abstract_rc" = 2
grep -F 'CMW callable provenance disagrees with actual CMI for v: CMW adds callable structure not present in the actual CMI' \
  "$BASE/abstract/provider.stderr"
lower_reject "$BASE/abstract-consumer" "$BASE/abstract" ZOw_absref AOw_abs_consumer \
  'CMW import callable provenance disagrees with actual CMI for v: CMW adds callable structure not present in the actual CMI'

# A genuine pair with a poisoned later export is checked in its declaring unit.
# Importer definitions named box must neither hide nor change that diagnostic.
mkdir -p "$BASE/collision"
ordinary "$BASE/collision" ZOw_coll_provider
lowered "$BASE/collision" ZOw_coll_provider
manifest "$BASE/collision" ZOw_coll_provider ZOw_coll_provider
set +e
"$LINK" validate "$BASE/collision/ZOw_coll_provider.mwlink" \
  >"$BASE/collision/provider.stdout" 2>"$BASE/collision/provider.stderr"
collision_rc=$?
set -e
test "$collision_rc" = 2
grep -F 'CMW callable provenance disagrees with actual CMI for poison: CMW adds callable structure to a non-callable CMI value' \
  "$BASE/collision/provider.stderr"
for name in AOw_nocoll AOw_coll; do
  lower_reject "$BASE/collision/$name" "$BASE/collision" ZOw_coll_provider "$name" \
    'CMW import callable provenance disagrees with actual CMI for poison: CMW adds callable structure to a non-callable CMI value'
done
printf 'OWNER_IDENTITY_ABSTRACT_REF_AND_ALL_EXPORT_COLLISIONS_REJECTED\n'

# Composer.prepare precedes byte-pair verification even when both fail. These
# roots deliberately omit Wasm: maskings thereof must not preempt Graph.Error.
mkdir -p "$BASE/ordering/semantic" "$BASE/ordering/both"
"$GEN_SYNTHETIC" "$BASE/ordering/semantic"
node "$HASH_SYNTHETIC" "$BASE/ordering/semantic"
sed 's/r A_wasm_main/r Missing_root/' "$BASE/ordering/semantic/synthetic.mwlink" \
  >"$BASE/ordering/semantic/replaced.mwlink"
mv "$BASE/ordering/semantic/replaced.mwlink" "$BASE/ordering/semantic/synthetic.mwlink"
cp "$BASE/ordering/semantic/"*.cmw "$BASE/ordering/semantic/"*.wasm \
  "$BASE/ordering/semantic/synthetic.mwlink" "$BASE/ordering/both/"
rm "$BASE/ordering/both/A_wasm_main.wasm"
for case in semantic both; do
  directory="$BASE/ordering/$case"
  find "$directory" -type f -print0 | sort -z | xargs -0 sha256sum >"$BASE/ordering/$case.before"
  set +e
  "$GEN_SYNTHETIC" "$directory" --compose >"$directory/compose.stdout" 2>"$directory/compose.stderr"
  rc=$?
  set -e
  test "$rc" = 2
  grep -F 'Wasm_link.Graph.Error(_)' "$directory/compose.stderr"
  ! grep -E 'Cmw_wasm|CMW bytes differ|cannot read paired Wasm' "$directory/compose.stderr" >/dev/null
  test ! -e "$directory/run.mjs"
  test ! -e "$directory/link-manifest.json"
  # Rejection cannot modify synthetic CMWs, WASMs, interfaces or manifests.
  for file in $(find "$directory" -type f ! -name 'compose.stdout' ! -name 'compose.stderr' | sort); do
    grep -F "  $file" "$BASE/ordering/$case.before" | sha256sum -c - >/dev/null
  done
  printf 'OWNER_IDENTITY_SYNTHETIC_GRAPH_PRECEDENCE case=%s rc=2 artifact_free=true\n' "$case"
done
# A nested declaration can shadow the exported [ZOw_shadow.flat]. Its record
# is absent from the current-unit CMI, so neither a name nor a guessed ordinal
# can make its callable field mutable in the supported typed subset.
mkdir -p "$BASE/shadow"
ordinary "$BASE/shadow" ZOw_shadow
lowered "$BASE/shadow" ZOw_shadow
lower_reject "$BASE/shadow" "$BASE/shadow" ZOw_shadow AOw_shadow_nested \
  'mutation of a callable-containing container is outside the typed call subset'
printf 'OWNER_IDENTITY_NESTED_SHADOW_REJECTED artifact_free=true\n'
printf 'OWNER_IDENTITY_PROVENANCE_OK\n'
