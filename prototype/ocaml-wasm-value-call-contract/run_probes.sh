#!/bin/sh
# Pure model + actual pinned frontend pipeline + native source oracles, not Wasm.
set -eu
prototype=prototype/ocaml-wasm-value-call-contract
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$root"
expected=dbdb2cbfdd72766e734a46c3bbdaaee9a3a6b912
mcl_expected=c5a808411bd933bf42c0c0a804563452f2c193ad
# Run either directly at the accepted base or from a commit that adds only this
# prototype. The committed deliverable must remain reproducible after commit.
git merge-base --is-ancestor "$expected" HEAD || exit 2
[ "$(git -C vendor/melange-compiler-libs rev-parse HEAD)" = "$mcl_expected" ] || exit 2
[ -z "$(git -C vendor/melange-compiler-libs status --porcelain --untracked-files=no)" ] || exit 2
[ -z "$(git status --porcelain --untracked-files=no)" ] || exit 2
[ -z "$(git diff --name-only "$expected" HEAD -- . ":(exclude)$prototype")" ] || exit 2

scratch=$(mktemp -d "${TMPDIR:-/tmp}/ocaml-wasm-contract.XXXXXX")
trap 'rm -rf "$scratch"' EXIT INT HUP TERM
mkdir -p "$prototype/evidence"
native=$(command -v ocamlopt)
dune exec "$prototype/test_value_call_contract.exe" > "$prototype/evidence/host-model.txt"
cat "$prototype/evidence/host-model.txt"
dune build "$prototype/compiler_correspondence.exe"
_build/default/"$prototype"/compiler_correspondence.exe \
  "$prototype/correspondence_source.ml" > "$prototype/evidence/melange-raw-summary.txt"
_build/default/"$prototype"/compiler_correspondence.exe \
  "$prototype/correspondence_source.ml" --full > "$prototype/evidence/melange-raw-full.txt"

# Standard compiler dumps are intentionally NOT the same stage as Melange's
# capture. Compile copies in scratch so no native artifacts enter this probe.
cp "$prototype/correspondence_source.ml" "$scratch/correspondence_source.ml"
cp "$prototype/semantic_programs.ml" "$scratch/semantic_programs.ml"
(
  cd "$scratch"
  env -u OCAMLPATH "$native" -dtypedtree -c correspondence_source.ml \
    > "$root/$prototype/evidence/native-typedtree.txt" 2>&1
  env -u OCAMLPATH "$native" -dlambda -c correspondence_source.ml \
    > "$root/$prototype/evidence/native-lambda.txt" 2>&1
  env -u OCAMLPATH "$native" -o semantic_programs.exe semantic_programs.ml
  ./semantic_programs.exe > "$root/$prototype/evidence/native-semantics.txt"
)

cat > "$prototype/evidence/js-semantics.txt" <<'EOF'
NOT RUN: this standalone probe invokes no JavaScript or Wasm backend/oracle.
Native results are observations of native OCaml only, not JS/Wasm agreement.
EOF
{
  printf 'base=%s\n' "$expected"
  printf 'head=%s\n' "$(git rev-parse HEAD)"
  printf 'melange_compiler_libs=%s\n' "$(git -C vendor/melange-compiler-libs rev-parse HEAD)"
  printf 'native_compiler='; "$native" -version
  printf 'model=host-only;compiler_observer=Typedtree/Translmod/Tmc;javascript=not-run;wasm=not-run\n'
} > "$prototype/evidence/probe-environment.txt"
cd "$prototype/evidence"
find . -type f ! -name SHA256SUMS -print | LC_ALL=C sort |
  xargs sha256sum > SHA256SUMS
printf 'Compiler: '; "$native" -version
printf 'Evidence: %s/evidence\n' "$prototype"
