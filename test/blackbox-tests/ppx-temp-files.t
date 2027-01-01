A chain of PPX rewriters should leave no temporary files on success,
command failure or invalid output.

  $ . ./setup.sh
  $ echo 'let n = 42' > input.ml
  $ for ppx in cp false true; do
  >   mkdir "$ppx"
  >   tmp="$PWD/$ppx"
  >   TMPDIR="$tmp" TMP="$tmp" TEMP="$tmp" \
  >     melc -o input.js -ppx "$ppx" -ppx cp input.ml 2>/dev/null || echo rejected
  >   node -p "require('fs').readdirSync('$ppx').length"
  > done
  0
  rejected
  0
  rejected
  0
