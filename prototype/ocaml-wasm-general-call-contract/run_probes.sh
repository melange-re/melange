#!/usr/bin/env bash
# Offline replay. Everything generated (including native annotations) lives in scratch.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/../.."
base=47909fe6469ff02a060d7f907b3fb778ea1c6dd9
pin=c5a808411bd933bf42c0c0a804563452f2c193ad
probe=jscomp/wasm/probes/general-call-contract
model=jscomp/wasm/general_call_contract
head=$(git rev-parse HEAD)
git merge-base --is-ancestor "$base" "$head"
[[ $(git rev-parse HEAD:vendor/melange-compiler-libs) == "$pin" ]]
# The checkout may have an empty gitlink. Check the exact locked input and use
# its Nix store tree in scratch; never populate or modify the user's submodule.
input="(builtins.getFlake (builtins.getEnv \"PWD\")).inputs.melange-compiler-libs"
[[ $(nix --offline eval --impure --raw --expr "$input.rev") == "$pin" ]]
mcl=$(nix --offline eval --impure --raw --expr "$input.outPath")
[[ -d $mcl ]]
printf 'base=%s head=%s mcl=%s ocaml=%s dune=%s\n' "$base" "$head" "$pin" "$(ocamlc -version)" "$(dune --version)"
scratch=$(mktemp -d "${TMPDIR:-/tmp}/general-call-replay.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/src"
git archive --format=tar "$head" > "$scratch/source.tar"
git archive --format=tar "$head" | cmp "$scratch/source.tar" -
(cd "$scratch" && sha256sum source.tar)
tar -xf "$scratch/source.tar" -C "$scratch/src"
# All probe and compiler sources come from one revision, not from _build or
# an untracked working-tree overlay.
[[ -f $scratch/src/$model/dune && -f $scratch/src/$probe/dune ]]
git_dir=$(git rev-parse --absolute-git-dir)
cd "$scratch/src"
rmdir vendor/melange-compiler-libs
ln -s "$mcl" vendor/melange-compiler-libs
stdlib=_build/default/jscomp/stdlib/.stdlib.objs/melange
bin=_build/default/$probe
# The unmodified git_commit.ml generation rule needs the real revision.
GIT_DIR=$git_dir GIT_WORK_TREE=$PWD dune build --display=quiet \
  bin/melc.exe jscomp/stdlib/.stdlib.objs/melange/stdlib.cmj \
  "$probe"/{test_general_call_contract.exe,test_general_call_contract.bc,wasm_probe.exe,compiler_correspondence.exe,compiler_correspondence.bc}
[[ -f $stdlib/stdlib.cmi ]]
fixtures=(arity17 ordinary_calls source_default)
for run in first second; do
  dest=$scratch/$run
  mkdir "$dest"
  for mode in exe bc; do
    "$bin/test_general_call_contract.$mode" > "$dest/host.$mode.log" || {
      status=$?; cat "$dest/host.$mode.log"; exit "$status";
    }
  done
  cmp "$dest/host.exe.log" "$dest/host.bc.log"
  grep -x 'checks=89 failures=0 host_model_only=true' "$dest/host.exe.log"
  printf 'host: native == bytecode\n'
  # These must fail in the actual compiler, without producing lowering output.
  for tag in arity17 labelled optional; do
    name=unsupported_$tag
    mkdir -p "negative/$name"/{wasm,js}
    cp "jscomp/wasm/entry/test/$name.ml" "negative/$name/"
    diagnostic='labelled/optional arrows are outside the typed call subset'
    if [[ $tag == arity17 ]]; then diagnostic='export arrow exceeds 16'; fi
    status=0
    (cd "negative/$name" && ../../_build/default/bin/melc.exe -nostdlib -I "../../$stdlib" \
        --experimental-wasm-lowering wasm -o "js/$name.js" "$name.ml") > "$dest/$name.log" 2>&1 || status=$?
    if [[ $status != 2 ]] || ! grep -Fq "$diagnostic" "$dest/$name.log"; then
      cat "$dest/$name.log"; exit 1
    fi
    [[ -z $(find "negative/$name" -type f \( -name '*.wasm' -o -name '*.cmw' \)) ]]
    [[ -z $(find "negative/$name/wasm" -mindepth 1) ]]
    printf 'negative %s: exit=%s wasm/cmw=0, lowering directory empty\n' "$name" "$status"
    rm -r "negative/$name"
  done
  "$bin/wasm_probe.exe" "$dest/calls.wasm" > "$dest/emit.log"
  grep -x 'actual-core-wasm types=14 functions=36 exports=26 imports=0' "$dest/emit.log"
  for fixture in "${fixtures[@]}"; do
    for mode in exe bc; do
      log=$dest/$fixture.$mode.log
      "$bin/compiler_correspondence.$mode" "$probe/fixtures/$fixture.ml" "$stdlib" > "$log" 2>&1 || {
        status=$?; cat "$log"; exit "$status";
      }
      grep -q '^OBSERVER_NOT_WASM' "$log"
    done
    cmp "$dest/$fixture.exe.log" "$dest/$fixture.bc.log"
    log=$dest/$fixture.exe.log
    case $fixture in
      arity17) calls=1; changes=(swap-result) ;;
      ordinary_calls) calls=5; changes=(swap-label_reverse) ;;
      source_default)
        calls=12
        changes=(switch-optional_default switch-capture_default reverse-default-order
                 present-to-absent pending-to-absent drop-forwarded-option
                 swap-label_call replace-option-payload) ;;
    esac
    for phase in raw after-Tmc; do
      [[ $(grep -c "^APPLICATION phase=$phase .* ordered=true$" "$log") == "$calls" ]]
      for change in "${changes[@]}"; do
        grep -Fxq "REJECTED_CHANGE phase=$phase mutation=$change" "$log"
      done
    done
    printf '%s: native == bytecode\n' "$fixture"
    grep -E '^(IDENTITY phase=|FUNCTION .*id=arity17_|TYPED_OPTION |SOURCE_DEFAULT |CAPTURE |RECURSION |APPLICATION |PENDING |REJECTED_CHANGE )' "$log"
    # Compile with the ordinary native Melange driver, no observer or Wasm flags.
    # Keep the same relative filenames for both runs, remove previous outputs.
    cp "$probe/fixtures/$fixture.ml" .
    _build/default/bin/melc.exe -nostdlib -I "$stdlib" -o "$fixture.js" "$fixture.ml"
    mv "$fixture".{js,cmi,cmj} "$dest/"
    rm -f "$fixture.cmt"
  done
  ln -s "$scratch/src/node_modules" "$dest/node_modules"
  for engine in node bun; do
    "$engine" "$probe/execute_compiler_fixtures.cjs" "$dest"/{arity17,ordinary_calls,source_default}.js > "$dest/$engine-js.log"
    "$engine" "$probe/execute_core_calls.cjs" "$dest/calls.wasm" > "$dest/$engine-wasm.log"
    cat "$dest/$engine-js.log"
    tail -n 1 "$dest/$engine-wasm.log"
  done
done
for output in "$scratch/first"/*; do
  if [[ -f $output ]]; then cmp "$output" "$scratch/second/${output##*/}"; fi
done
(cd "$scratch/first" && sha256sum calls.wasm *.js &&
  printf '%s  calls.wasm\n' c7569d7b618c279cc218607b5c3668f7e6e78440e213c294765e19867c1763bc | sha256sum -c -)
printf 'replay=byte-identical host,observers,js,cmi,cmj,wasm,engine-logs; no compiler-generated Wasm\n'
