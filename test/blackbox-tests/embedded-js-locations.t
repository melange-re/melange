Embedded JavaScript diagnostics must point into the original OCaml string.
The baseline miscounts Unicode, uses the first line for multiline errors, and
ignores escapes in ordinary strings.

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
  File "input.ml", line 1, characters 27-28:
  1 | let _ = [%mel.raw {|"é😀" + ;|}]
                                 ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 2, characters 29-30:
  2 | let _ = [%mel.raw {js|"é😀" + ;|js}]
                                   ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 3, characters 28-29:
  3 | let _ = [%mel.raw {long|1 + ;|long}]
                                  ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 5, characters 9-10:
  5 | let _ = [%mel.raw {|
               ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 9, characters 10-11:
  9 | [%%mel.raw {|
                ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 11, characters 26-27:
  11 | let _ = [%mel.raw "\"é😀\" + ;"]
                                 ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 13, characters 0-1:
  13 | let _ = [%mel.raw "1 +\n;"]
       ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 13, characters 22-23:
  13 | let _ = [%mel.raw "1 +\
                             ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  
  File "input.ml", line 15, characters 25-26:
  15 | let _ = [%mel.raw "'\u{1f600}' + ;"]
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

JavaScript recognizes CR and Unicode line separators too; OCaml locations
still follow OCaml's line boundaries.

  $ printf 'let _ = [%%mel.raw {|\r\n"é😀" + ;\r\n|}]\n' > crlf.ml
  $ melc --color=never -ppx melppx -c crlf.ml > /dev/null
  File "crlf.ml", line 2, characters 7-8:
  2 | let _ = [%mel.raw {|
             ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  $ printf 'let _ = [%%mel.raw {|\r"é😀" + ;\r|}]\n' > cr.ml
  $ melc --color=never -ppx melppx -c cr.ml > /dev/null
  File "cr.ml", line 2, characters 7-8:
  2 | let _ = [%mel.raw {|"é😀" + ;|}]
             ^
  Warning 103 [melange-ffi-warning]: FFI warning: Unexpected token `;`
  $ printf 'let _ = [%%mel.raw {|// comment\342\200\2501 + ;|}]\n' > separator.ml
  $ melc --color=never -ppx melppx -c separator.ml > /dev/null
  File "separator.ml", line 2, characters 4-5:
  2 | let _ = [%mel.raw {|// comment 1 + ;|}]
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
