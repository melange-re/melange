A chain of PPX rewriters should leave no temporary files on success,
command failure or invalid output.

  $ . ./setup.sh
  $ echo 'let n = 42' > input.ml
  $ for ppx in cp false true; do
  >   mkdir "$ppx"
  >   TMPDIR="$PWD/$ppx" melc -o input.js -ppx "$ppx" -ppx cp input.ml 2>/dev/null || echo rejected
  >   node -p "require('fs').readdirSync('$ppx').length"
  > done
  2
  rejected
  3
  rejected
  3
