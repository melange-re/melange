Embedded JavaScript diagnostics must point into the original OCaml string.
Use byte columns in the original source, including decoded escapes and
line continuations in ordinary strings.

  $ . ./setup.sh
  $ cat > input.ml <<'EOF'
  > let _ = [%mel.raw {|"é😀" + ;|}]
  > let _ = [%mel.raw {js|"é😀" + ;|js}]
  > let _ = [%mel.raw {long|1 + ;|long}]
  > let _ = [%mel.raw {|
  >   "é😀" + ;
  > |}]
  > [%%mel.raw {|
  > const s = "é😀";
  > const x = ;
  > |}]
  > let _ = [%mel.raw "\"é😀\" + ;"]
  > let _ = [%mel.raw "1 +\n;"]
  > let _ = [%mel.raw "1 +\
  >   ;"]
  > let _ = [%mel.raw "'\u{1f600}' + ;"]
  > EOF
  $ melc --color=never -ppx melppx -c input.ml > /dev/null
  File "input.ml", line 1, characters 31-32:
  1 | let _ = [%mel.raw {|"é😀" + ;|}]
                                     ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 2, characters 33-34:
  2 | let _ = [%mel.raw {js|"é😀" + ;|js}]
                                       ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 3, characters 28-29:
  3 | let _ = [%mel.raw {long|1 + ;|long}]
                                  ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 5, characters 13-14:
  5 |   "é😀" + ;
                   ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 9, characters 10-11:
  9 | const x = ;
                ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 11, characters 32-33:
  11 | let _ = [%mel.raw "\"é😀\" + ;"]
                                       ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 12, characters 24-25:
  12 | let _ = [%mel.raw "1 +\n;"]
                               ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 14, characters 2-3:
  14 |   ;"]
         ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 15, characters 33-34:
  15 | let _ = [%mel.raw "'\u{1f600}' + ;"]
                                        ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`

  $ cat > json.ml <<'EOF'
  > external f : (_ [@mel.as {json|{x: "é😀", y: }|json}]) -> unit = "f"
  > EOF
  $ melc --color=never -ppx melppx -c json.ml > /dev/null
  File "json.ml", line 1, characters 48-49:
  1 | external f : (_ [@mel.as {json|{x: "é😀", y: }|json}]) -> unit = "f"
                                                      ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `}`
  File "json.ml", line 1, characters 25-55:
  1 | external f : (_ [@mel.as {json|{x: "é😀", y: }|json}]) -> unit = "f"
                               ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: `[@mel.as {json| ... |json}]' only supports JavaScript literals
  [2]

JavaScript recognizes CR and Unicode line separators too; OCaml locations
still follow OCaml's line boundaries.

  $ printf 'let _ = [%%mel.raw {|\r\n"é😀" + ;\r\n|}]\n' > crlf.ml
  $ melc --color=never -ppx melppx -c crlf.ml > /dev/null
  File "crlf.ml", line 2, characters 11-12:
  2 | "é😀" + ;
                 ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  $ printf 'let _ = [%%mel.raw {|\r"é😀" + ;\r|}]\n' > cr.ml
  $ melc --color=never -ppx melppx -c cr.ml > /dev/null
  File "cr.ml", line 1, characters 32-33:
  1 | let _ = [%mel.raw {|"é😀" + ;|}]
                                      ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  $ printf 'let _ = [%%mel.raw {|// comment\342\200\2501 + ;|}]\n' > separator.ml
  $ melc --color=never -ppx melppx -c separator.ml > /dev/null
  File "separator.ml", line 1, characters 37-38:
  1 | let _ = [%mel.raw {|// comment 1 + ;|}]
                                           ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`

Runtime location strings retain OCaml byte positions, including multiline
ranges and Unicode preceding the expression.

  $ cat > locations.ml <<'EOF'
  > let a = (* é😀 *) __LOC__
  > let b = __LOC_OF__
  >   ("é😀",
  >    42)
  > let () = print_endline a; print_endline (fst b)
  > EOF
  $ melc locations.ml > locations.js
  $ node locations.js > javascript.txt
  $ ocamlc -o locations.exe locations.ml
  $ ./locations.exe > native.txt
  $ diff -u native.txt javascript.txt
  $ cat javascript.txt
  File "locations.ml", line 1, characters 21-28
  File "locations.ml", line 2, characters 8-38

  $ printf 'let _ = "é😀"\r\nlet () = print_endline __LOC__\r\n' > crlf_loc.ml
  $ melc crlf_loc.ml > crlf_loc.js
  $ node crlf_loc.js > javascript.txt
  $ ocamlc -o crlf_loc.exe crlf_loc.ml
  $ ./crlf_loc.exe > native.txt
  $ diff -u native.txt javascript.txt
