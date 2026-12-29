Inlining P.load makes the JS emitter resolve Q via the same hidden path as
its CMJ. The caller cannot refer to Q directly.

  $ . ./setup.sh
  $ mkdir hidden
  $ echo 'let g x = x + 1' > hidden/q.ml
  $ melc -o hidden/q.js hidden/q.ml
  $ echo 'let[@inline always] load () = Js.import Q.g' > p.ml
  $ melc --mel-cross-module-opt -I hidden -o p.js p.ml
  $ echo 'let result = P.load ()' > app.ml
  $ melc --mel-cross-module-opt -I . -H hidden -o app.js app.ml
  File "app.ml", line 1:
  Error: q.js not found, needed in script mode
  [2]
