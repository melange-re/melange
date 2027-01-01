type evidence = Known of string | Unknown of string

type required_kind = Module_root | Exception_symbol

type required_global = {
  module_name : string;
  export_name : string;
  kind : required_kind;
}

type cmi_crc = { unit_name : string; digest : string option }

type type_identity = { scope : string; identity : string; representation : string }

type tag_signature = { owner : string; export_name : string; payload : string list }

type signature = {
  owner : string;
  export_name : string;
  parameters : string list;
  results : string list;
  convention : string;
  language_parameters : string list;
  language_result : string;
}

type export = { source_name : string; ordinal : int; value_kind : [ `Eqref | `Closure ] }

type export_shape = {
  source_name : string;
  shape : Shape.t;
  stages : int list option;
  nested : Shape.nesting option;
}

type registration = {
  import_module : string;
  import_name : string;
  export_name : string;
  function_name : string;
  arity : int;
}

type t = {
  format : string;
  version : int;
  report_abi : string;
  compiler_syntax : string;
  compiler_revision : evidence;
  module_name : string;
  cmi_digest : evidence;
  cmi_path : evidence;
  cmi_sign : evidence;
  cmi_all_cmi_crcs : cmi_crc list;
  source_filename : evidence;
  output_prefix : evidence;
  main_module_block_size : int;
  required_globals : required_global list;
  exports : export list;
  export_shapes : export_shape list;
  type_identities : type_identity list;
  signatures : signature list;
  tags : tag_signature list;
  canonical_root : string;
  root_layout : string;
  registration_table : registration list;
  initialization_export : string;
  main_export : string;
  root_global_export : string;
  integer_representation : string;
  unknowns : string list;
}

type limits = {
  max_bytes : int;
  max_string_bytes : int;
  max_path_bytes : int;
  max_identifier_bytes : int;
  max_items : int;
  max_unknowns : int;
}

type error = { source : string; offset : int; message : string }
exception Error of error

let default_limits =
  { max_bytes = 1_048_576; max_string_bytes = 65_536; max_path_bytes = 4096;
    max_identifier_bytes = 1024; max_items = 16_384; max_unknowns = 256 }

let current_format = "melange-private-cmw"
let current_version = 4

let pp_error ppf { source; offset; message } =
  Format.fprintf ppf "%s: CMW byte %d: %s" source offset message

let error_to_string error = Format.asprintf "%a" pp_error error

module Decoder = struct
  type state = {
    source : string;
    limits : limits;
    contents : string;
    mutable offset : int;
    mutable remaining : int;
  }

  let fail state message = raise (Error { source = state.source; offset = state.offset; message })

  let check_limits source limits =
    let positive name value = if value <= 0 then raise (Error { source; offset = 0; message = name ^ " must be positive" }) in
    positive "max_bytes" limits.max_bytes;
    positive "max_string_bytes" limits.max_string_bytes;
    positive "max_path_bytes" limits.max_path_bytes;
    positive "max_identifier_bytes" limits.max_identifier_bytes;
    positive "max_items" limits.max_items;
    positive "max_unknowns" limits.max_unknowns

  let byte state =
    if state.remaining < 1 then fail state "truncated CMW input";
    let value = Char.code state.contents.[state.offset] in
    state.offset <- state.offset + 1;
    state.remaining <- state.remaining - 1;
    value

  let bytes state length =
    if length < 0 || length > state.remaining then fail state "truncated CMW field";
    if length > state.limits.max_string_bytes then fail state "CMW string exceeds the configured bound";
    let value = String.sub state.contents state.offset length in
    state.offset <- state.offset + length;
    state.remaining <- state.remaining - length;
    value

  let u32 state =
    let b0 = byte state in
    let b1 = byte state in
    let b2 = byte state in
    let b3 = byte state in
    b0 + (b1 * 0x100) + (b2 * 0x10000) + (b3 * 0x1000000)

  let bounded_count state ~limit label =
    let count = u32 state in
    if count > limit then fail state (label ^ " exceeds the configured bound");
    count

  let validate_utf8 ?(allow_layout = false) state value =
    let length = String.length value in
    let rec loop index =
      if index < length then begin
        let decode = String.get_utf_8_uchar value index in
        if not (Uchar.utf_decode_is_valid decode) then fail state "invalid UTF-8";
        let uchar = Uchar.utf_decode_uchar decode in
        let code = Uchar.to_int uchar in
        if code < 0x20 || (code >= 0x7f && code <= 0x9f) then
          if not (allow_layout && (code = 0x09 || code = 0x0a || code = 0x0d)) then
            fail state "control characters are not valid CMW text";
        loop (index + Uchar.utf_decode_length decode)
      end
    in
    loop 0

  let string state = let value = bytes state (u32 state) in validate_utf8 state value; value

  let string_with_bound state bound label =
    let length = u32 state in
    if length > bound then fail state (label ^ " exceeds its configured bound");
    if length > state.limits.max_string_bytes then fail state "CMW string exceeds the configured bound";
    let value = bytes state length in
    validate_utf8 state value;
    value

  let text_evidence state label =
    let text () =
      let length = u32 state in
      if length > state.limits.max_string_bytes then fail state (label ^ " exceeds its configured bound");
      let value = bytes state length in
      validate_utf8 ~allow_layout:true state value;
      value
    in
    match byte state with
    | 0 -> Unknown (text ())
    | 1 -> Known (text ())
    | tag -> fail state (Printf.sprintf "unknown evidence tag %d for %s" tag label)

  let path_evidence state label =
    match byte state with
    | 0 -> Unknown (string_with_bound state state.limits.max_string_bytes (label ^ " unknown reason"))
    | 1 -> Known (string_with_bound state state.limits.max_path_bytes label)
    | tag -> fail state (Printf.sprintf "unknown evidence tag %d for %s" tag label)

  let list state ~limit decode =
    let count = bounded_count state ~limit "CMW collection" in
    let rec loop remaining reversed =
      if remaining = 0 then List.rev reversed
      else loop (remaining - 1) (decode state :: reversed)
    in
    loop count []

  let finish state = if state.remaining <> 0 then fail state "trailing bytes after the CMW record"
end

let is_alpha = function 'A' .. 'Z' | 'a' .. 'z' -> true | _ -> false
let is_ident_char = function 'A' .. 'Z' | 'a' .. 'z' | '0' .. '9' | '_' | '\'' -> true | _ -> false

let validate_module ~source module_name =
  let fail message = raise (Error { source; offset = 0; message }) in
  let length = String.length module_name in
  if length = 0 || length > 255 then fail "module identity has invalid length";
  (match module_name.[0] with 'A' .. 'Z' -> () | _ -> fail "module identity must start with an ASCII capital");
  String.iter (fun character -> if not (is_ident_char character) then fail "module identity is not an OCaml compilation-unit name") module_name

let validate_value_name ~source ~offset name =
  let fail message = raise (Error { source; offset; message }) in
  let length = String.length name in
  if length = 0 then fail "empty source/export identifier";
  if not ((name.[0] = '_' || is_alpha name.[0]) && String.for_all is_ident_char name) then
    fail (Printf.sprintf "unsupported source/export identifier %S" name)

let validate_export_name ~source ~offset name =
  let fail message = raise (Error { source; offset; message }) in
  let length = String.length name in
  if length = 0 || length > 1024 then fail "Wasm export name has invalid length";
  String.iter (fun character ->
    if not (is_ident_char character || character = '$' || character = '.' || character = '-') then
      fail (Printf.sprintf "unsupported generated Wasm export name %S" name)) name

let ensure_unique ~source ~offset ~label values =
  let module Set = Set.Make (String) in
  ignore (List.fold_left (fun seen value ->
    if Set.mem value seen then raise (Error { source; offset; message = "duplicate " ^ label ^ " " ^ String.escaped value });
    Set.add value seen) Set.empty values)

let validate_hex_digest ~source ~label value =
  let valid = String.length value = 32 && String.for_all (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false) value in
  if not valid then raise (Error { source; offset = 0; message = label ^ " must be 32 lowercase hexadecimal BLAKE128 digits" })

let validate_evidence_digest ~source ~label = function
  | Unknown _ -> ()
  | Known digest -> validate_hex_digest ~source ~label digest

let validate ~source (info : t) =
  validate_module ~source info.module_name;
  if info.format <> current_format then raise (Error { source; offset = 0; message = "unknown CMW format " ^ String.escaped info.format });
  if info.version <> current_version then raise (Error { source; offset = 0; message = Printf.sprintf "unsupported CMW version %d" info.version });
  if info.report_abi = "" || info.compiler_syntax = "" then
    raise (Error { source; offset = 0; message = "missing report/compiler ABI identity" });
  if info.canonical_root = "" || info.root_layout = "" || info.integer_representation = "" then
    raise (Error { source; offset = 0; message = "missing canonical root/value ABI identity" });
  if info.main_module_block_size > 16 then
    raise (Error { source; offset = 0; message = "main_module_block_size exceeds canonical root capacity 16" });
  List.iter (validate_export_name ~source ~offset:0)
    [ info.initialization_export; info.main_export; info.root_global_export ];
  validate_evidence_digest ~source ~label:"own CMI digest" info.cmi_digest;
  ensure_unique ~source ~offset:0 ~label:"CMI CRC unit"
    (List.map (fun (item : cmi_crc) -> item.unit_name) info.cmi_all_cmi_crcs);
  List.iter (fun (item : cmi_crc) ->
    validate_module ~source item.unit_name;
    Option.iter (validate_hex_digest ~source ~label:("CMI CRC for " ^ item.unit_name)) item.digest)
    info.cmi_all_cmi_crcs;
  let required_key (item : required_global) = Printf.sprintf "%s/%s/%d" item.module_name item.export_name (match item.kind with Module_root -> 0 | Exception_symbol -> 1) in
  ensure_unique ~source ~offset:0 ~label:"required global" (List.map required_key info.required_globals);
  List.iter (fun (item : required_global) ->
    validate_module ~source item.module_name;
    validate_export_name ~source ~offset:0 item.export_name)
    info.required_globals;
  ensure_unique ~source ~offset:0 ~label:"export source name" (List.map (fun (item : export) -> item.source_name) info.exports);
  ensure_unique ~source ~offset:0 ~label:"export ordinal" (List.map (fun (item : export) -> string_of_int item.ordinal) info.exports);
  List.iter (fun (item : export) -> validate_value_name ~source ~offset:0 item.source_name) info.exports;
  let ordinals = List.sort Int.compare (List.map (fun (item : export) -> item.ordinal) info.exports) in
  if ordinals <> List.init info.main_module_block_size Fun.id || List.length info.exports <> info.main_module_block_size then
    raise (Error { source; offset = 0; message = "exports do not cover the exact whole Main/alias block" });
  if List.map (fun (item : export) -> item.ordinal) info.exports <> ordinals then
    raise (Error { source; offset = 0; message = "export ordinals are not in deterministic signature order" });
  ensure_unique ~source ~offset:0 ~label:"type identity"
    (List.map (fun (item : type_identity) -> item.scope ^ "\000" ^ item.identity) info.type_identities);
  List.iter (fun (item : type_identity) ->
    validate_module ~source item.scope;
    if item.identity = "" || item.representation = "" then
      raise (Error { source; offset = 0; message = "missing language type identity or representation" }))
    info.type_identities;
  ensure_unique ~source ~offset:0 ~label:"typed signature"
    (List.map (fun (item : signature) -> item.owner ^ "\000" ^ item.export_name) info.signatures);
  List.iter (fun (item : signature) ->
    validate_module ~source item.owner;
    validate_value_name ~source ~offset:0 item.export_name;
    if item.convention = ""
       || List.exists (( = ) "") (item.parameters @ item.results)
       || item.language_parameters = [] || item.language_result = "" then
      raise (Error { source; offset = 0; message = "incomplete typed signature" }))
    info.signatures;
  ensure_unique ~source ~offset:0 ~label:"tag signature"
    (List.map (fun (item : tag_signature) -> item.owner ^ "\000" ^ item.export_name) info.tags);
  List.iter (fun (item : tag_signature) ->
    validate_export_name ~source ~offset:0 item.export_name;
    if item.owner = "" || List.exists (( = ) "") item.payload then
      raise (Error { source; offset = 0; message = "incomplete native tag signature" }))
    info.tags;
  ensure_unique ~source ~offset:0 ~label:"registration import"
    (List.map (fun (item : registration) -> item.import_module ^ "\000" ^ item.import_name) info.registration_table);
  List.iter (fun (item : registration) ->
    validate_module ~source item.import_module;
    List.iter (validate_export_name ~source ~offset:0) [ item.import_name; item.export_name; item.function_name ])
    info.registration_table;
  if List.map (fun (item : export_shape) -> item.source_name) info.export_shapes
     <> List.map (fun (item : export) -> item.source_name) info.exports
  then
    raise (Error { source; offset = 0; message = "export shapes must cover every export exactly once and in order" });
  List.iter (fun (item : export_shape) ->
    validate_value_name ~source ~offset:0 item.source_name;
    if not (Shape.valid_value { shape = item.shape; stages = item.stages; nested = item.nested }) then
      let stages =
        match item.stages with
        | None -> "none"
        | Some values -> "[" ^ String.concat ";" (List.map string_of_int values) ^ "]"
      in
      raise (Error { source; offset = 0;
        message = Printf.sprintf
          "invalid or unbounded export shape/staging evidence for %s (shape_valid=%b, stages=%s)"
          item.source_name (Shape.valid item.shape) stages }))
    info.export_shapes;
  List.iter (fun (item : signature) ->
    let rec exact_arrow_prefix count shape =
      count = 0
      || match shape, count > 0 with
         | Shape.Arrow (_, result), true -> exact_arrow_prefix (count - 1) result
         | _ -> false
    in
    match List.find_opt (fun (shape : export_shape) -> shape.source_name = item.export_name) info.export_shapes with
    | None -> raise (Error { source; offset = 0; message = "typed signature has no export shape: " ^ item.export_name })
    | Some { stages = None; shape; _ }
      when Shape.valid shape
           && List.length item.parameters <= Shape.max_depth
           && exact_arrow_prefix (List.length item.parameters) shape ->
        (* A branch join or residual closure can be callable without one fixed
           Lambda activation stage.  Its full CMI call envelope describes the
           supported calls; consumers still inspect the closure's actual
           remaining arity.  A physical arrow prefix must prove callability;
           an annotation alone cannot create this evidence. *)
        ()
    | Some { stages = None | Some []; _ } ->
        raise (Error { source; offset = 0; message = "typed signature has no callable staging evidence or physical arrow envelope: " ^ item.export_name })
    | Some { stages = Some stages; _ } ->
        match List.find_opt (fun arity -> arity > 0) stages with
        | None ->
            raise (Error { source; offset = 0; message = "typed signature has only zero-stage activations: " ^ item.export_name })
        | Some arity when arity <> List.length item.parameters ->
            raise (Error { source; offset = 0; message = Printf.sprintf
              "typed signature and export staging disagree for %s: CMI parameters=%d, staged arity=%d"
              item.export_name (List.length item.parameters) arity })
        | Some _ -> ())
    info.signatures;
  ensure_unique ~source ~offset:0 ~label:"unknown diagnostic" info.unknowns

let decode state =
  let fail = Decoder.fail in
  let bytes = Decoder.bytes in
  let byte = Decoder.byte in
  let u32 = Decoder.u32 in
  let bounded_count = Decoder.bounded_count in
  let string = Decoder.string in
  let string_with_bound = Decoder.string_with_bound in
  let path_evidence = Decoder.path_evidence in
  let text_evidence = Decoder.text_evidence in
  let list = Decoder.list in
  let finish = Decoder.finish in
  let magic = bytes state 4 in
  if magic <> "MCMW" then fail state "wrong CMW magic (expected MCMW)";
  let version = u32 state in
  if version <> current_version then fail state (Printf.sprintf "unsupported CMW version %d (expected %d)" version current_version);
  let format = string state in
  if format <> current_format then fail state ("unknown CMW format " ^ String.escaped format);
  let report_abi = string_with_bound state 128 "report ABI" in
  let compiler_syntax = string_with_bound state 128 "compiler syntax version" in
  let compiler_revision = text_evidence state "compiler revision" in
  let module_name = string_with_bound state 255 "module identity" in
  validate_module ~source:state.source module_name;
  let cmi_digest = text_evidence state "CMI digest" in
  let cmi_path = path_evidence state "CMI path" in
  let cmi_sign = text_evidence state "CMI signature" in
  let cmi_all_cmi_crcs = list state ~limit:state.limits.max_items (fun state ->
    let unit_name = string_with_bound state 255 "CMI CRC unit" in
    validate_module ~source:state.source unit_name;
    match byte state with
    | 0 -> { unit_name; digest = None }
    | 1 ->
        let digest = string_with_bound state 32 "CMI BLAKE128" in
        validate_hex_digest ~source:state.source ~label:("CMI CRC for " ^ unit_name) digest;
        { unit_name; digest = Some digest }
    | tag -> fail state (Printf.sprintf "unknown optional CMI digest tag %d" tag))
  in
  let source_filename = path_evidence state "source filename" in
  let output_prefix = path_evidence state "output prefix" in
  let main_module_block_size = bounded_count state ~limit:state.limits.max_identifier_bytes "main_module_block_size" in
  let required_globals = list state ~limit:state.limits.max_items (fun state ->
    let module_name = string_with_bound state 255 "required module identity" in
    validate_module ~source:state.source module_name;
    let export_name = string_with_bound state state.limits.max_identifier_bytes "required export identity" in
    let kind = match byte state with 0 -> Module_root | 1 -> Exception_symbol | tag -> fail state (Printf.sprintf "unknown required-global kind %d" tag) in
    { module_name; export_name; kind })
  in
  let exports = list state ~limit:state.limits.max_items (fun state ->
    let source_name = string_with_bound state state.limits.max_identifier_bytes "source export" in
    validate_value_name ~source:state.source ~offset:state.offset source_name;
    let ordinal = bounded_count state ~limit:state.limits.max_items "export ordinal" in
    let value_kind = match byte state with 0 -> `Eqref | 1 -> `Closure | tag -> fail state (Printf.sprintf "unknown export value kind %d" tag) in
    { source_name; ordinal; value_kind })
  in
  let export_shapes = list state ~limit:state.limits.max_items (fun state ->
    let source_name = string_with_bound state state.limits.max_identifier_bytes "export shape source" in
    validate_value_name ~source:state.source ~offset:state.offset source_name;
    let shape_nodes = ref 16384 in
    let rec shape depth =
      decr shape_nodes;
      if !shape_nodes < 0 then fail state "export shape exceeds its node bound";
      let composite () =
        if depth >= Shape.max_depth then fail state "export shape nesting exceeds its configured bound"
      in
      match byte state with
      | 0 -> Shape.Unknown
      | 1 -> Shape.Non_function
      | 2 -> Shape.Variable (bounded_count state ~limit:(Stdlib.max_int lsr 1) "runtime type variable")
      | 3 ->
          composite ();
          let parameter = shape (depth + 1) in
          let result = shape (depth + 1) in
          Shape.Arrow (parameter, result)
      | 4 -> composite (); Shape.Tuple (list state ~limit:Shape.max_fields (fun state -> shape (depth + 1)))
      | 5 -> composite (); Shape.List (shape (depth + 1))
      | 6 -> composite (); Shape.Array (list state ~limit:Shape.max_fields (fun state -> shape (depth + 1)))
      | 7 ->
          composite ();
          Shape.Record (list state ~limit:Shape.max_fields (fun state ->
            let field = string_with_bound state state.limits.max_identifier_bytes "export shape field" in
            if String.equal field "" then fail state "export shape has an empty field name";
            field, shape (depth + 1)))
      | tag -> fail state (Printf.sprintf "unknown export shape tag %d" tag)
    in
    let rec value depth =
      if depth >= Shape.max_depth then fail state "nested staging evidence exceeds its configured bound";
      let decoded_shape = shape depth in
      let stages =
        match byte state with
        | 0 -> None
        | 1 -> Some (list state ~limit:Shape.max_fields (fun state -> bounded_count state ~limit:Shape.max_fields "export callable stage"))
        | tag -> fail state (Printf.sprintf "unknown export staging tag %d" tag)
      in
      let nested =
        match byte state with
        | 0 -> None
        | 1 -> Some (Shape.Result (value (depth + 1)))
        | 2 -> Some (Shape.Fields (list state ~limit:Shape.max_fields (fun state -> value (depth + 1))))
        | tag -> fail state (Printf.sprintf "unknown nested staging tag %d" tag)
      in
      { Shape.shape = decoded_shape; stages; nested }
    in
    (* The root and every recursive child use the same wire order and bounds. *)
    let exported_value = value 0 in
    if not (Shape.valid_value exported_value) then
      fail state "invalid or unbounded export shape/staging evidence";
    { source_name; shape = exported_value.shape; stages = exported_value.stages;
      nested = exported_value.nested })
  in
  let type_identities = list state ~limit:state.limits.max_items (fun state ->
    let scope = string_with_bound state 255 "type identity scope" in
    validate_module ~source:state.source scope;
    let identity = string_with_bound state state.limits.max_identifier_bytes "language type identity" in
    let representation = string_with_bound state state.limits.max_string_bytes "language type representation" in
    { scope; identity; representation })
  in
  let signatures = list state ~limit:state.limits.max_items (fun state ->
    let owner = string_with_bound state 255 "signature owner" in
    validate_module ~source:state.source owner;
    let export_name = string_with_bound state state.limits.max_identifier_bytes "signature export" in
    let parameters = list state ~limit:255 (fun state -> string_with_bound state state.limits.max_string_bytes "signature parameter") in
    let results = list state ~limit:255 (fun state -> string_with_bound state state.limits.max_string_bytes "signature result") in
    let convention = string_with_bound state state.limits.max_string_bytes "call convention" in
    let language_parameters = list state ~limit:16 (fun state ->
      string_with_bound state state.limits.max_string_bytes "canonical CMI arrow parameter")
    in
    let language_result = string_with_bound state state.limits.max_string_bytes "canonical CMI arrow result" in
    if (language_parameters = []) <> (language_result = "") then
      fail state "partial canonical CMI arrow signature";
    { owner; export_name; parameters; results; convention; language_parameters; language_result })
  in
  let tags = list state ~limit:state.limits.max_items (fun state ->
    let owner = string_with_bound state state.limits.max_identifier_bytes "tag owner" in
    let export_name = string_with_bound state state.limits.max_identifier_bytes "tag export" in
    let payload = list state ~limit:255 (fun state -> string_with_bound state state.limits.max_string_bytes "tag payload type") in
    { owner; export_name; payload })
  in
  let canonical_root = string_with_bound state state.limits.max_identifier_bytes "canonical root" in
  let root_layout = string_with_bound state state.limits.max_identifier_bytes "nominal root layout" in
  let registration_table = list state ~limit:state.limits.max_items (fun state ->
    let import_module = string_with_bound state 255 "registration module identity" in
    validate_module ~source:state.source import_module;
    let import_name = string_with_bound state state.limits.max_identifier_bytes "registration import name" in
    let export_name = string_with_bound state state.limits.max_identifier_bytes "registration export name" in
    let function_name = string_with_bound state state.limits.max_identifier_bytes "registration function name" in
    let arity = bounded_count state ~limit:255 "cross-unit closure arity" in
    { import_module; import_name; export_name; function_name; arity })
  in
  let initialization_export = string_with_bound state state.limits.max_identifier_bytes "initialization export" in
  let main_export = string_with_bound state state.limits.max_identifier_bytes "Main export" in
  let root_global_export = string_with_bound state state.limits.max_identifier_bytes "root global export" in
  let integer_representation = string_with_bound state 128 "integer representation" in
  let unknowns = list state ~limit:state.limits.max_unknowns (fun state -> string_with_bound state state.limits.max_string_bytes "unknown diagnostic") in
  let info = { format; version; report_abi; compiler_syntax; compiler_revision;
    module_name; cmi_digest; cmi_path; cmi_sign; cmi_all_cmi_crcs; source_filename;
    output_prefix; main_module_block_size; required_globals; exports; export_shapes; type_identities;
    signatures; tags; canonical_root; root_layout;
    registration_table; initialization_export; main_export; root_global_export;
    integer_representation; unknowns }
  in
  validate ~source:state.source info;
  finish state;
  info

let read ?(limits = default_limits) ~source channel =
  Decoder.check_limits source limits;
  (* Bound the channel before allocating its complete contents.  The decoder
     then consumes exactly the resulting bounded stream, including its end. *)
  let buffer = Buffer.create 4096 in
  let chunk = Bytes.create 8192 in
  let rec copy () =
    let buffered = Buffer.length buffer in
    if buffered > limits.max_bytes then
      raise (Error { source; offset = limits.max_bytes; message = "CMW input exceeds max_bytes" });
    let wanted = min (Bytes.length chunk) (limits.max_bytes + 1 - buffered) in
    let count = input channel chunk 0 wanted in
    if count > 0 then begin
      Buffer.add_subbytes buffer chunk 0 count;
      copy ()
    end
  in
  copy ();
  let contents = Buffer.contents buffer in
  if String.length contents > limits.max_bytes then
    raise (Error { source; offset = limits.max_bytes; message = "CMW input exceeds max_bytes" });
  decode { Decoder.source; limits; contents; offset = 0; remaining = String.length contents }

let of_string ?(limits = default_limits) ~source contents =
  Decoder.check_limits source limits;
  if String.length contents > limits.max_bytes then
    raise (Error { source; offset = limits.max_bytes; message = "CMW input exceeds max_bytes" });
  decode { Decoder.source; limits; contents; offset = 0; remaining = String.length contents }

let read_file ?limits path =
  let input = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in_noerr input) (fun () -> read ?limits ~source:path input)

let encode info =
  validate ~source:"CMW encoder" info;
  let buffer = Buffer.create 4096 in
  let byte value = Buffer.add_char buffer (Char.chr value) in
  let u32 value =
    if value < 0 then invalid_arg "negative CMW length";
    List.iter (fun shift -> byte ((value lsr shift) land 0xff)) [ 0; 8; 16; 24 ]
  in
  let string value = u32 (String.length value); Buffer.add_string buffer value in
  let list encode_item values = u32 (List.length values); List.iter encode_item values in
  let evidence_item = function Known value -> byte 1; string value | Unknown reason -> byte 0; string reason in
  let shape value =
    List.iter (function `Atom atom -> byte atom | `String text -> string text) (Shape.encode value)
  in
  let rec encode_nested = function
    | Shape.Result body -> byte 1; value body
    | Shape.Fields fields -> byte 2; list value fields
  and value (item : Shape.value) =
    shape item.shape;
    (match item.stages with None -> byte 0 | Some stages -> byte 1; list u32 stages);
    match item.nested with None -> byte 0 | Some nested -> encode_nested nested
  in
  Buffer.add_string buffer "MCMW";
  u32 info.version;
  string info.format;
  string info.report_abi;
  string info.compiler_syntax;
  evidence_item info.compiler_revision;
  string info.module_name;
  evidence_item info.cmi_digest;
  evidence_item info.cmi_path;
  evidence_item info.cmi_sign;
  list
    (fun (item : cmi_crc) ->
      string item.unit_name;
      match item.digest with None -> byte 0 | Some value -> byte 1; string value)
    info.cmi_all_cmi_crcs;
  evidence_item info.source_filename;
  evidence_item info.output_prefix;
  u32 info.main_module_block_size;
  list
    (fun (item : required_global) ->
      string item.module_name;
      string item.export_name;
      byte (match item.kind with Module_root -> 0 | Exception_symbol -> 1))
    info.required_globals;
  list
    (fun (item : export) ->
      string item.source_name;
      u32 item.ordinal;
      byte (match item.value_kind with `Eqref -> 0 | `Closure -> 1))
    info.exports;
  list
    (fun (item : export_shape) ->
      string item.source_name;
      value { Shape.shape = item.shape; stages = item.stages; nested = item.nested })
    info.export_shapes;
  list
    (fun (item : type_identity) -> string item.scope; string item.identity; string item.representation)
    info.type_identities;
  list
    (fun (item : signature) ->
      string item.owner;
      string item.export_name;
      list string item.parameters;
      list string item.results;
      string item.convention;
      list string item.language_parameters;
      string item.language_result)
    info.signatures;
  list
    (fun (item : tag_signature) ->
      string item.owner; string item.export_name; list string item.payload)
    info.tags;
  string info.canonical_root;
  string info.root_layout;
  list
    (fun (item : registration) ->
      string item.import_module;
      string item.import_name;
      string item.export_name;
      string item.function_name;
      u32 item.arity)
    info.registration_table;
  string info.initialization_export;
  string info.main_export;
  string info.root_global_export;
  string info.integer_representation;
  list string info.unknowns;
  let contents = Buffer.contents buffer in
  if String.length contents > default_limits.max_bytes then
    raise (Error { source = "CMW encoder"; offset = default_limits.max_bytes; message = "CMW output exceeds max_bytes" });
  contents
