Embedded JavaScript warnings should point at the unexpected token in the
original OCaml source, including quoted strings, escapes and continuations.

  $ . ./setup.sh
  $ cat > input.ml <<'EOF'
  > let _ = [%mel.raw {|"é😀" + ;|}]
  > let _ = [%mel.raw {long|1 + ;|long}]
  > [%%mel.raw {js|
  > const x = "é😀" + ;
  > |js}]
  > let _ = [%mel.raw "\"\u{1f600}\" +\n;"]
  > let _ = [%mel.raw "1 +\
  >   ;"]
  > EOF
  $ melc --color=never -ppx melppx -c input.ml > /dev/null
  File "input.ml", line 1, characters 27-28:
  1 | let _ = [%mel.raw {|"é😀" + ;|}]
                                 ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 2, characters 28-29:
  2 | let _ = [%mel.raw {long|1 + ;|long}]
                                  ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 4, characters 17-18:
  3 | ...............
  4 | .o....................
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 7, characters 0-1:
  7 | let _ = [%mel.raw "\"\u{1f600}\" +\n;"]
      ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 7, characters 22-23:
  7 | let _ = [%mel.raw "1 +\
                            ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`

  $ cat > json.ml <<'EOF'
  > external f : (_ [@mel.as {json|{x: "é😀", y: }|json}]) -> unit = "f"
  > EOF
  $ melc --color=never -ppx melppx -c json.ml > /dev/null
  File "json.ml", line 1, characters 44-45:
  1 | external f : (_ [@mel.as {json|{x: "é😀", y: }|json}]) -> unit = "f"
                                                  ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `}`
  File "json.ml", line 1, characters 25-55:
  1 | external f : (_ [@mel.as {json|{x: "é😀", y: }|json}]) -> unit = "f"
                               ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: `[@mel.as {json| ... |json}]' only supports JavaScript literals
  [2]

JavaScript recognizes CR and U+2028 as line breaks. OCaml only advances
the line number on LF (including CRLF).

  $ printf 'let _ = [%%mel.raw {|\r\n"é😀" + ;\r\n|}]\n' > breaks.ml
  $ printf 'let _ = [%%mel.raw {|\r1 + ;|}]\n' >> breaks.ml
  $ printf 'let _ = [%%mel.raw {|// comment\342\200\2501 + ;|}]\n' >> breaks.ml
  $ melc --color=never -ppx melppx -c breaks.ml > /dev/null
  File "breaks.ml", line 2, characters 7-8:
  2 | let _ = [%mel.raw {|
             ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "breaks.ml", line 5, characters 4-5:
  5 | let _ = [%mel.raw {|1 + ;|}]
          ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "breaks.ml", line 6, characters 4-5:
  6 | let _ = [%mel.raw {|// comment 1 + ;|}]
          ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`

Runtime locations should still agree with native OCaml.

  $ cat > locations.ml <<'EOF'
  > let a = (* é😀 *) __LOC__
  > let b = __LOC_OF__
  >   ("é😀",
  >    42)
  > let () = print_endline a; print_endline (fst b)
  > EOF
  $ printf 'let _ = "é😀"\r\nlet () = print_endline __LOC__\r\n' >> locations.ml
  $ melc locations.ml > locations.js
  $ node locations.js > javascript.txt
  $ ocamlc -o locations.exe locations.ml
  $ ./locations.exe > native.txt
  $ diff -u native.txt javascript.txt
