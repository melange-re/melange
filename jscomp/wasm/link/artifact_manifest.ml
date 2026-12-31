type artifact_unit = {
  cmw_path : string;
  cmw_sha256 : string;
  wasm_sha256 : string;
  cmi_sha256 : string;
}

type t = { units : artifact_unit list; roots : string list }
type error = { source : string; line : int; message : string }
exception Error of error

let current_header = "melange-wasm-link-v1"

let pp_error ppf { source; line; message } = Format.fprintf ppf "%s:%d: %s" source line message
let error_to_string error = Format.asprintf "%a" pp_error error

let hex_value = function
  | '0' .. '9' as character -> Char.code character - Char.code '0'
  | 'a' .. 'f' as character -> 10 + Char.code character - Char.code 'a'
  | _ -> -1

let validate_hex ~source ~line ~length ~label value =
  if String.length value <> length then raise (Error { source; line; message = label ^ " has the wrong length" });
  String.iter (fun character -> if hex_value character < 0 then
    raise (Error { source; line; message = label ^ " must use lowercase hexadecimal" })) value

let decode_path ~source ~line value =
  validate_hex ~source ~line ~length:(String.length value) ~label:"path hex" value;
  if String.length value mod 2 <> 0 then raise (Error { source; line; message = "path hex is byte-aligned" });
  let output = Bytes.create (String.length value / 2) in
  for index = 0 to Bytes.length output - 1 do
    Bytes.set output index (Char.chr ((hex_value value.[2 * index] * 16) + hex_value value.[(2 * index) + 1]))
  done;
  let path = Bytes.to_string output in
  if path = "" || String.length path = 0 || String.length path > 4096 then
    raise (Error { source; line; message = "artifact path is empty or exceeds 4096 bytes" });
  let rec validate_utf8 offset =
    if offset < String.length path then begin
      let decoded = String.get_utf_8_uchar path offset in
      if not (Uchar.utf_decode_is_valid decoded) then raise (Error { source; line; message = "artifact path is not UTF-8" });
      let code = Uchar.to_int (Uchar.utf_decode_uchar decoded) in
      if code < 0x20 || code = 0x7f || code = 0x5c then raise (Error { source; line; message = "artifact path contains a forbidden control/backslash" });
      validate_utf8 (offset + Uchar.utf_decode_length decoded)
    end
  in
  validate_utf8 0;
  let segments = String.split_on_char '/' path in
  if List.exists (fun segment -> segment = "." || segment = ".." || segment = "") segments && not (Filename.is_relative path) then begin
    (* Absolute paths may begin with '/', but all named segments remain capped. *)
    if List.exists (fun segment -> segment = "." || segment = "..") segments then
      raise (Error { source; line; message = "artifact path contains a dot/path-escape segment" })
  end else if List.exists (fun segment -> segment = "." || segment = ".." || segment = "") segments then
    raise (Error { source; line; message = "artifact path contains empty/dot/path-escape segments" });
  path

let validate_module ~source ~line name =
  let valid_first = String.length name > 0 && match name.[0] with 'A' .. 'Z' -> true | _ -> false in
  let valid_rest = String.for_all (function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '\'' -> true | _ -> false) name in
  if String.length name = 0 || String.length name > 255 || not valid_first || not valid_rest then
    raise (Error { source; line; message = "invalid OCaml root identity" })

let of_string ~source contents =
  if String.length contents > 1024 * 1024 then raise (Error { source; line = 0; message = "link manifest exceeds 1 MiB" });
  let lines = String.split_on_char '\n' contents in
  let lines = match List.rev lines with "" :: rest -> List.rev rest | _ -> lines in
  if List.exists (( = ) "") lines then raise (Error { source; line = 0; message = "blank link-manifest line" });
  if List.exists (fun line -> String.contains line '\r') lines then raise (Error { source; line = 0; message = "CR is not valid link-manifest syntax" });
  match lines with
  | [] -> raise (Error { source; line = 1; message = "missing link-manifest header" })
  | header :: entries ->
      if header <> current_header then raise (Error { source; line = 1; message = "unknown link-manifest format/version" });
      let units, roots = List.fold_left (fun (units, roots) line ->
        let line_number = 1 + List.length units + List.length roots in
        let fields = String.split_on_char ' ' line in
        match fields with
        | [ "u"; cmw_sha256; wasm_sha256; cmi_sha256; encoded_path ] ->
            let cmw_path = decode_path ~source ~line:line_number encoded_path in
            if not (Filename.check_suffix cmw_path ".cmw") then raise (Error { source; line = line_number; message = "unit path must end in .cmw" });
            List.iter (fun (label, value) -> validate_hex ~source ~line:line_number ~length:64 ~label value)
              [ "CMW SHA-256", cmw_sha256; "Wasm SHA-256", wasm_sha256; "CMI SHA-256", cmi_sha256 ];
            ({ cmw_path; cmw_sha256; wasm_sha256; cmi_sha256 } :: units, roots)
        | [ "r"; root ] -> validate_module ~source ~line:line_number root; (units, root :: roots)
        | _ -> raise (Error { source; line = line_number; message = "expected bounded 'u' or 'r' record" }))
        ([], []) entries
      in
      let units = List.rev units and roots = List.rev roots in
      if units = [] then raise (Error { source; line = 1; message = "no units in link manifest" });
      if roots = [] then raise (Error { source; line = 1; message = "no roots in link manifest" });
      let unique_paths = List.sort_uniq String.compare (List.map (fun unit -> unit.cmw_path) units) in
      if List.length unique_paths <> List.length units then raise (Error { source; line = 1; message = "duplicate CMW path in link manifest" });
      { units; roots }

let read_file path =
  let channel = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in_noerr channel) (fun () ->
    let length = in_channel_length channel in
    if length < 0 || length > 1024 * 1024 then raise (Error { source = path; line = 0; message = "link manifest exceeds 1 MiB" });
    let contents = really_input_string channel length in
    if String.length contents <> length then raise (Error { source = path; line = 0; message = "truncated link manifest" });
    of_string ~source:path contents)

let resolve_unit_paths ~manifest_path manifest =
  let base = Filename.dirname manifest_path in
  List.map (fun unit ->
    let path = if Filename.is_relative unit.cmw_path then Filename.concat base unit.cmw_path else unit.cmw_path in
    let info = Unit_info.read_file path in
    let cmi_path = match info.Unit_info.cmi_path with
      | Unit_info.Known cmi when Filename.is_relative cmi ->
          raise (Unit_info.Error { source = path; offset = 0;
            message = "compiler-emitted CMI path must be absolute for trusted composition" })
      | evidence -> evidence
    in
    { info with Unit_info.cmi_path = cmi_path }, { unit with cmw_path = path }) manifest.units

let wasm_path unit = Filename.chop_suffix unit.cmw_path ".cmw" ^ ".wasm"
