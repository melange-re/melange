#!/usr/bin/env bash
# Synthetic CMW corruption versus the real CMI: this must not emit consumer artifacts.
set -euo pipefail
ROOT=$(git rev-parse --show-toplevel)
BASE="$(mktemp -d "${TMPDIR:-/tmp}/wasm-cmi-augmented.XXXXXX")"
CC="$ROOT/_build/default/bin/melc.exe"
LINK="$ROOT/_build/default/jscomp/wasm/link/melange_wasm_link.exe"
AUGMENT="$ROOT/_build/default/jscomp/wasm/link/cmw_augment_test.exe"
ORIGINAL_AUGMENT="$ROOT/_build/default/jscomp/wasm/link/cmw_original_attack_test.exe"
MANIFEST="$ROOT/jscomp/wasm/link/make_artifact_manifest.mjs"
SRC="$BASE/src"; mkdir -p "$SRC" "$BASE/normal" "$BASE/units" "$BASE/linked"
cat >"$SRC/Rv_valid_types.ml" <<'EOF'
(** Types only: no CMW or runtime dependency. *)
type flat = { mutable left : int; mutable right : int }
let value = 0
EOF
cat >"$SRC/Rv_valid_provider.ml" <<'EOF'
let make_flat () : Rv_valid_types.flat = { left = 5; right = 6 }
let flat_identity (cell : Rv_valid_types.flat) = cell
let make_array () = [| 1; 2; 3 |]
let make_ref () = ref 4
type record = { left : int; right : int -> int }
let record = { left = 8; right = (fun x -> x + 1) }
let add_three x y z = x + y + z
let via_first x = add_three (10 + x)
let nested_step x = fun y -> add_three (20 + x) y
let choose_initial flag = if flag then add_three else via_first
let make_function_result () = fun x -> x + 1
let staged_flag flag = if flag then fun x -> x + 1 else fun x -> x + 2
EOF
cat >"$SRC/Rv_valid_consumer.ml" <<'EOF'
let flat = Rv_valid_provider.flat_identity (Rv_valid_provider.make_flat ())
let () = flat.Rv_valid_types.left <- 7
let flat_result = flat.Rv_valid_types.left + flat.Rv_valid_types.right
let record_result = Rv_valid_provider.record.right 4
let stage_false = Rv_valid_provider.choose_initial false 1 2 3
let stage_true = Rv_valid_provider.choose_initial true 1 2 3
let callable_result = (Rv_valid_provider.make_function_result ()) 3
let staged_result = Rv_valid_provider.via_first 1 2 3
let split_staged_result = (Rv_valid_provider.via_first 1) 2 3
EOF
cat >"$SRC/Rv_augmented_consumer.ml" <<'EOF'
let flat = Rv_valid_provider.flat_identity (Rv_valid_provider.make_flat ())
let record_result = Rv_valid_provider.record.right 4
let via_result = Rv_valid_provider.via_first 1 2 3
let choose_result = Rv_valid_provider.choose_initial false 1 2 3
let function_result = (Rv_valid_provider.make_function_result ()) 3
let staged_result = Rv_valid_provider.staged_flag true 3
let fake : int -> int = Obj.magic (Rv_valid_provider.make_flat ())
let result = fake 5 + flat.Rv_valid_types.left + flat.Rv_valid_types.right
  + record_result + via_result + choose_result + function_result + staged_result
EOF
for name in Rv_valid_types Rv_valid_provider Rv_valid_consumer Rv_augmented_consumer; do
  "$CC" -I "$BASE/normal" -o "$BASE/normal/$name.js" "$SRC/$name.ml"
  cp "$BASE/normal/$name.js" "$BASE/before-$name.js"
  cp "$BASE/normal/$name.cmj" "$BASE/before-$name.cmj"
done
for name in Rv_valid_provider Rv_valid_consumer; do
  "$CC" -I "$BASE/normal" -I "$BASE/units" --experimental-wasm-lowering \
    "$BASE/units" "$SRC/$name.ml" -o "$BASE/normal/$name.js"
  cmp "$BASE/before-$name.js" "$BASE/normal/$name.js"
  cmp "$BASE/before-$name.cmj" "$BASE/normal/$name.cmj"
done
node "$MANIFEST" "$BASE/pristine.mwlink" Rv_valid_consumer \
  Rv_valid_provider "$BASE/units/Rv_valid_provider.cmw" "$BASE/normal/Rv_valid_provider.cmi" \
  Rv_valid_consumer "$BASE/units/Rv_valid_consumer.cmw" "$BASE/normal/Rv_valid_consumer.cmi"
"$LINK" validate "$BASE/pristine.mwlink"
"$LINK" compose "$BASE/pristine.mwlink" "$BASE/linked"
cp "$BASE/before-Rv_valid_consumer.js" "$BASE/normal/Rv_valid_consumer.js"
cat >"$BASE/pristine.mjs" <<'EOF'
import { readFileSync } from 'node:fs';
const g = (await import('./linked/run.mjs')).__melange_wasm_composition;
if (g.manifest.assurance !== 'bounded-cmi' || g.instances.size !== 2 ||
    g.manifest.initialization_order.join(',') !== 'Rv_valid_provider,Rv_valid_consumer')
  throw new Error('pristine provenance and type-only dependency contract changed');
const c = g.instances.get('Rv_valid_consumer');
if (!(c.compiled instanceof WebAssembly.Module) || c.exports.main() !== g.roots.get('Rv_valid_consumer'))
  throw new Error('invalid or uninvoked consumer');
for (const [i, expected] of [[1,13],[2,5],[3,16],[4,6],[5,4],[6,16],[7,16]]) {
  const value = new WebAssembly.Global({value:'i32'}, c.exports.get_export(i)).value;
  if (value !== expected) throw new Error(`${i}: ${expected} != ${value}`);
}
if (!WebAssembly.validate(readFileSync(g.manifest.artifacts.find(a => a.module === 'Rv_valid_provider').wasm_path))) throw new Error('provider');
console.log('PRISTINE_REAL_CMI_VALIDATION_COMPOSITION_OK');
EOF
node "$BASE/pristine.mjs"
bun "$BASE/pristine.mjs"
while read -r export_name path kind diagnostic consumer_diagnostic; do
  dir="$BASE/mutations/${export_name}-${path}-${kind}"
  mkdir -p "$dir" "$dir/consumer-output"
  mutated="$dir/Rv_valid_provider.cmw"
  "$AUGMENT" "$BASE/units/Rv_valid_provider.cmw" "$mutated" "$export_name" "$path" "$kind"
  if test "$kind" = original-result-attack; then
    ORIGINAL_ATTACK="$BASE/original-root.cmw"
    "$ORIGINAL_AUGMENT" "$BASE/units/Rv_valid_provider.cmw" "$ORIGINAL_ATTACK" make_flat \
      >"$dir/original_stdout.log"
    cmp "$ORIGINAL_ATTACK" "$mutated"
    printf 'ORIGINAL_AND_CHECKED_ROOT_MUTATION_BYTE_IDENTICAL\n'
  fi
  cp "$BASE/units/Rv_valid_provider.wasm" "$dir/Rv_valid_provider.wasm"
  # Every mutation has two semantic boundaries, also when no consumer exists.
  unit_manifest="$dir/Rv_valid_provider-provider.mwlink"
  node "$MANIFEST" "$unit_manifest" Rv_valid_provider \
    Rv_valid_provider "$mutated" "$BASE/normal/Rv_valid_provider.cmi"
  node "$MANIFEST" "$dir/mixed.mwlink" Rv_valid_consumer \
    Rv_valid_provider "$mutated" "$BASE/normal/Rv_valid_provider.cmi" \
    Rv_valid_consumer "$BASE/units/Rv_valid_consumer.cmw" "$BASE/normal/Rv_valid_consumer.cmi"
  grep '^u ' "$dir/mixed.mwlink" | head -1 | awk '{print $2, $3}' >"$dir/observed-hashes.txt"
  sha256sum "$mutated" "$dir/Rv_valid_provider.wasm" | awk 'NR == 1 {cmw = $1} NR == 2 {print cmw " " $1}' >"$dir/expected-hashes.txt"
  cmp "$dir/expected-hashes.txt" "$dir/observed-hashes.txt"
  set +e
  "$LINK" validate "$unit_manifest" >"$dir/link_stdout.log" 2>"$dir/link_stderr.log"
  link_rc=$?
  "$CC" -I "$BASE/normal" -I "$dir" --experimental-wasm-lowering "$dir" \
    "$SRC/Rv_augmented_consumer.ml" -o "$BASE/normal/Rv_augmented_consumer.js" \
    >"$dir/consumer_stdout.log" 2>"$dir/consumer_stderr.log"
  consumer_rc=$?
  set -e
  grep -F 'callable provenance disagrees with actual CMI' "$dir/link_stderr.log"
  grep -F "$diagnostic" "$dir/link_stderr.log"
  grep -F 'callable provenance disagrees with actual CMI' "$dir/consumer_stderr.log"
  grep -F "$consumer_diagnostic" "$dir/consumer_stderr.log"
  test "$link_rc" = 2
  test "$consumer_rc" = 2
  test ! -e "$dir/Rv_augmented_consumer.cmw"
  test ! -e "$dir/Rv_augmented_consumer.wasm"
  set +e
  "$LINK" validate "$dir/mixed.mwlink" >"$dir/mixed_stdout.log" 2>"$dir/mixed_stderr.log"
  mixed_rc=$?
  "$LINK" compose "$dir/mixed.mwlink" "$dir/consumer-output" >"$dir/compose_stdout.log" 2>"$dir/compose_stderr.log"
  compose_rc=$?
  set -e
  grep -F 'callable provenance disagrees with actual CMI' "$dir/mixed_stderr.log"
  grep -F 'callable provenance disagrees with actual CMI' "$dir/compose_stderr.log"
  test "$mixed_rc" = 2
  test "$compose_rc" = 2
  test ! -e "$dir/consumer-output/run.mjs"
  cmp "$BASE/before-Rv_augmented_consumer.js" "$BASE/normal/Rv_augmented_consumer.js"
  cmp "$BASE/before-Rv_augmented_consumer.cmj" "$BASE/normal/Rv_augmented_consumer.cmj"
  printf 'AUGMENTED_REJECTED export=%s path=%s kind=%s link_rc=%s consumer_rc=%s artifact_free=true\n' "$export_name" "$path" "$kind" "$link_rc" "$consumer_rc"
done <<'CASES'
make_flat root original-result-attack actual actual
make_flat result callable resolvable erases
record field1 non-function erases erases
record field1.result callable activation activation
via_first result.result callable activation activation
via_first result.result deep-callable activation activation
record field1 erase-stages staging staging
make_function_result result.result deep-callable activation activation
make_function_result result deep-callable CMI CMI
staged_flag result.result deep-callable activation activation
record field1.result deep-callable activation activation
via_first root split-residual-stages residual residual
choose_initial result invent-result activation activation
via_first root erase-result activation activation
choose_initial root shorten-child-result activation activation
via_first root erase-residual-stage residual residual
CASES
printf 'AUGMENTED_RESULT_PERMUTATIONS_ARTIFACT_FREE_JS_CMJ_UNCHANGED_OK\n'

