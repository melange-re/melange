(* Byte binding between the private CMW record and its producer Wasm module.
   This is pairing evidence, not an executable signature or source acceptance:
   the separately authenticated artifact manifest still authenticates both. *)

let section_name = "melange.cmw.provenance.v1"
let max_wasm_bytes = 16 * 1024 * 1024

type error = { source : string; offset : int; message : string }
exception Error of error

let pp_error ppf { source; offset; message } =
  Format.fprintf ppf "%s: Wasm byte %d: %s" source offset message

let error_to_string error = Format.asprintf "%a" pp_error error

type cursor = {
  source : string;
  bytes : string;
  origin : int;
  mutable offset : int;
}

let fail cursor message =
  raise (Error {
    source = cursor.source;
    offset = cursor.origin + cursor.offset;
    message;
  })

let byte cursor =
  if cursor.offset >= String.length cursor.bytes then fail cursor "truncated Wasm section";
  let value = Char.code cursor.bytes.[cursor.offset] in
  cursor.offset <- cursor.offset + 1;
  value

let u32 cursor =
  let rec loop index shift value =
    if index = 5 then fail cursor "Wasm u32 LEB128 exceeds five bytes";
    let current = byte cursor in
    if index = 4 && current land 0xf0 <> 0 then
      fail cursor "Wasm u32 LEB128 exceeds 32 bits";
    let value = value lor ((current land 0x7f) lsl shift) in
    if current land 0x80 = 0 then value else loop (index + 1) (shift + 7) value
  in
  loop 0 0 0

let add_u32 buffer value =
  if value < 0 then invalid_arg "negative Wasm u32";
  let rec loop value =
    let current = value land 0x7f in
    let remaining = value lsr 7 in
    Buffer.add_char buffer (Char.chr (current lor if remaining = 0 then 0 else 0x80));
    if remaining <> 0 then loop remaining
  in
  loop value

let bounded_sub cursor length label =
  if length < 0 || length > String.length cursor.bytes - cursor.offset then
    fail cursor ("truncated " ^ label);
  let offset = cursor.offset in
  let value = String.sub cursor.bytes offset length in
  cursor.offset <- offset + length;
  offset, value

let scan ~source bytes =
  let length = String.length bytes in
  if length > max_wasm_bytes then
    raise (Error { source; offset = max_wasm_bytes; message = "Wasm input exceeds 16 MiB" });
  if length < 8 || String.sub bytes 0 8 <> "\000asm\001\000\000\000" then
    raise (Error { source; offset = 0; message = "wrong Wasm magic/version" });
  let cursor = { source; bytes; origin = 0; offset = 8 } in
  let found = ref [] in
  while cursor.offset < length do
    let id = byte cursor in
    let size = u32 cursor in
    let payload_offset = cursor.offset in
    if size > length - payload_offset then fail cursor "truncated Wasm section payload";
    let payload_end = payload_offset + size in
    if id = 0 then begin
      (* A malformed custom section must not read its name from the following
         section.  Give its payload an independent bounded cursor while
         retaining absolute offsets in diagnostics. *)
      let payload = String.sub bytes payload_offset size in
      let custom = { source; bytes = payload; origin = payload_offset; offset = 0 } in
      let name_length = u32 custom in
      let relative_name_offset, name =
        bounded_sub custom name_length "Wasm custom-section name"
      in
      let name_offset = payload_offset + relative_name_offset in
      if String.equal name section_name then begin
        let metadata_offset = payload_offset + custom.offset in
        let remaining = size - custom.offset in
        if remaining > Cmw_info.default_limits.max_bytes then
          raise (Error { source; offset = metadata_offset; message = "embedded CMW exceeds 1 MiB" });
        let metadata = String.sub bytes metadata_offset remaining in
        found := (name_offset, metadata) :: !found;
        if List.length !found > 1 then
          raise (Error { source; offset = name_offset;
            message = "duplicate CMW producer provenance section" })
      end
    end;
    cursor.offset <- payload_end
  done;
  match !found with
  | [] -> None
  | [ (_, metadata) ] -> Some metadata
  | _ -> assert false

let metadata ~source bytes =
  match scan ~source bytes with
  | Some metadata -> metadata
  | None ->
      raise (Error {
        source;
        offset = String.length bytes;
        message = "missing CMW producer provenance section";
      })

let embed ~source ~metadata:cmw bytes =
  if String.length cmw > Cmw_info.default_limits.max_bytes then
    raise (Error { source; offset = 0; message = "embedded CMW exceeds 1 MiB" });
  (match scan ~source bytes with
   | None -> ()
   | Some _ -> raise (Error { source; offset = String.length bytes;
                   message = "producer Wasm already has a CMW provenance section" }));
  let payload = Buffer.create (String.length section_name + String.length cmw + 8) in
  add_u32 payload (String.length section_name);
  Buffer.add_string payload section_name;
  Buffer.add_string payload cmw;
  let output = Buffer.create (String.length bytes + Buffer.length payload + 6) in
  Buffer.add_string output bytes;
  Buffer.add_char output '\000';
  add_u32 output (Buffer.length payload);
  Buffer.add_buffer output payload;
  let encoded = Buffer.contents output in
  if String.length encoded > max_wasm_bytes then
    raise (Error { source; offset = max_wasm_bytes; message = "bounded producer Wasm exceeds 16 MiB" });
  if not (String.equal (metadata ~source encoded) cmw) then
    raise (Error { source; offset = String.length bytes; message = "CMW producer binding self-check failed" });
  encoded

let read_file ~max_bytes label path =
  let channel = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in_noerr channel) (fun () ->
    let length = in_channel_length channel in
    if length < 0 || length > max_bytes then
      raise (Error { source = path; offset = 0; message = label ^ " exceeds its byte bound" });
    let contents = really_input_string channel length in
    if String.length contents <> length then
      raise (Error { source = path; offset = length; message = "truncated " ^ label });
    contents)

let check_pair ~cmw_path ~wasm_path () =
  let cmw = read_file ~max_bytes:Cmw_info.default_limits.max_bytes "CMW artifact" cmw_path in
  let wasm = read_file ~max_bytes:max_wasm_bytes "Wasm artifact" wasm_path in
  let embedded = metadata ~source:wasm_path wasm in
  (* Keep the existing CMI/CMJ diagnostic ordering: the caller decodes CMW
     first.  Every subsequent byte, including NJ-staging and registration
     fields that cannot be inferred from CMI, must equal its producer binding. *)
  if not (String.equal cmw embedded) then
    raise (Error { source = wasm_path; offset = 0;
      message = "CMW bytes differ from producer Wasm provenance for " ^ cmw_path })

let verify_unit ~cmw_path ~wasm_path () =
  try check_pair ~cmw_path ~wasm_path ()
  with Sys_error message ->
    raise (Error { source = cmw_path; offset = 0; message })
