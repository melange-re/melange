open Wasm_link

let fail message = raise (Failure message)
let contains text fragment =
  let rec loop offset =
    offset + String.length fragment <= String.length text
    && (String.sub text offset (String.length fragment) = fragment || loop (offset + 1))
  in
  fragment = "" || loop 0

let expect_error label fragment action =
  match action () with
  | exception Artifact_manifest.Error error ->
      let message = Artifact_manifest.error_to_string error in
      if not (contains message fragment) then fail (label ^ ": " ^ message)
  | exception exn -> fail (label ^ ": unexpected " ^ Printexc.to_string exn)
  | _ -> fail (label ^ ": malformed trusted manifest accepted")

let hex path =
  let digits = "0123456789abcdef" in
  String.concat "" (List.init (String.length path) (fun index ->
    let code = Char.code path.[index] in
    Printf.sprintf "%c%c" digits.[code lsr 4] digits.[code land 15]))

let zero = String.make 64 '0'
let one = String.make 64 '1'
let two = String.make 64 '2'
let valid = Artifact_manifest.current_header ^ "\n" ^
  "u " ^ zero ^ " " ^ one ^ " " ^ two ^ " " ^ hex "out/Z.cmw" ^ "\n" ^
  "u " ^ zero ^ " " ^ one ^ " " ^ two ^ " " ^ hex "out/A.cmw" ^ "\n" ^
  "r A_wasm_main\n"

let () =
  let manifest = Artifact_manifest.of_string ~source:"valid.mwlink" valid in
  if List.length manifest.units <> 2 || manifest.roots <> [ "A_wasm_main" ] then fail "valid sidecar shape";
  let unit = List.hd manifest.units in
  if Artifact_manifest.wasm_path unit <> "out/Z.wasm" then fail "Wasm sibling derivation";
  if unit.cmw_sha256 <> zero || unit.wasm_sha256 <> one || unit.cmi_sha256 <> two then fail "digest field order";
  expect_error "wrong header" "format/version" (fun () ->
    Artifact_manifest.of_string ~source:"bad" "melange-wasm-link-v2\nr A_wasm_main\n");
  expect_error "uppercase digest" "lowercase hexadecimal" (fun () ->
    Artifact_manifest.of_string ~source:"bad"
      (Artifact_manifest.current_header ^ "\nu " ^ String.make 64 'A' ^ " " ^ one ^ " " ^ two ^ " " ^ hex "A.cmw" ^ "\nr A_wasm_main\n"));
  expect_error "path escape" "path-escape" (fun () ->
    Artifact_manifest.of_string ~source:"bad"
      (Artifact_manifest.current_header ^ "\nu " ^ zero ^ " " ^ one ^ " " ^ two ^ " " ^ hex "../A.cmw" ^ "\nr A_wasm_main\n"));
  expect_error "duplicate paths" "duplicate CMW path" (fun () ->
    Artifact_manifest.of_string ~source:"bad"
      (String.sub valid 0 (String.length valid) ^ "u " ^ zero ^ " " ^ one ^ " " ^ two ^ " " ^ hex "out/Z.cmw" ^ "\n"));
  expect_error "missing roots" "no roots" (fun () ->
    Artifact_manifest.of_string ~source:"bad"
      (Artifact_manifest.current_header ^ "\nu " ^ zero ^ " " ^ one ^ " " ^ two ^ " " ^ hex "A.cmw" ^ "\n"));
  expect_error "bad root identity" "root identity" (fun () ->
    Artifact_manifest.of_string ~source:"bad"
      (Artifact_manifest.current_header ^ "\nu " ^ zero ^ " " ^ one ^ " " ^ two ^ " " ^ hex "A.cmw" ^ "\nr not_A_root\n"));
  expect_error "extra schema field" "expected bounded" (fun () ->
    Artifact_manifest.of_string ~source:"bad" (valid ^ "extra unknown\n"));
  let empty = Sha256.hex "" in
  if empty <> "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" then fail ("SHA-256 empty vector: " ^ empty);
  if Sha256.hex "abc" <> "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" then fail "SHA-256 abc vector";
  if Sha256.hex "The quick brown fox jumps over the lazy dog" <> "d7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592" then
    fail "SHA-256 fox vector";
  if Sha256.hex (String.make 1000 'a') <> "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3" then
    fail "SHA-256 multiblock vector";
  Printf.printf "PASS trusted link manifest parser, corruption controls, and SHA-256 vectors (including multiblock)\n"
