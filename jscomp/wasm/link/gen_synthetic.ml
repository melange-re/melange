open Wasm_emit
open Ast
open Wasm_link
open Unit_info

type core = {
  unary : type_index;
  main : type_index;
  empty : type_index;
  register : type_index;
  check : type_index;
  tag : type_index;
  catch_ref : type_index;
  closure : type_index;
  root : type_index;
}
let core_ref = ref None
let get_core () = match !core_ref with Some core -> core | None -> failwith "core types not initialized"
let eq = nullable Eq

let add_core builder =
  let unary = Builder.add_type builder (subtype ~label:"shared unary eqref" (Composite_func (func_type [ eq ] [ eq ]))) in
  let main = Builder.add_type builder (subtype (Composite_func (func_type [] [ eq ]))) in
  let empty = Builder.add_type builder (subtype (Composite_func (func_type [] []))) in
  let register = Builder.add_type builder (subtype (Composite_func (func_type [ eq ] []))) in
  let check = Builder.add_type builder (subtype (Composite_func (func_type [] [ I32 ]))) in
  let tag = Builder.add_type builder (subtype (Composite_func (func_type [ eq ] []))) in
  let catch_ref = Builder.add_type builder (subtype (Composite_func (func_type [] [ eq; nullable Exn ]))) in
  let closure = Builder.add_type builder (subtype ~label:"typed closure" (Composite_struct
    [ { field_label = Some "code"; storage = Value (non_null (Type unary)); mutable_ = false } ])) in
  let field index =
    { field_label = Some (Printf.sprintf "slot%d" (index - 2)); storage = Value eq; mutable_ = true }
  in
  let root = Builder.add_type builder (subtype ~label:"whole Main block" (Composite_struct
    ({ field_label = Some "tag"; storage = Value I32; mutable_ = false }
     :: { field_label = Some "length"; storage = Value I32; mutable_ = false }
     :: List.init 16 (fun index -> field index)))) in
  core_ref := Some { unary; main; empty; register; check; tag; catch_ref; closure; root }

let registration module_name = "register_" ^ module_name
let tag_signature = { owner = "melange.unit.Z_wasm_shared"; export_name = "ocaml_exception";
  payload = [ "eqref(original OCaml exception aggregate)" ] }
let self_registration module_name =
  { import_module = module_name; import_name = module_name; export_name = "unit_root";
    function_name = "register_" ^ module_name; arity = 1 }
let root_registration module_name =
  { import_module = module_name; import_name = module_name; export_name = "unit_root";
    function_name = "register_" ^ module_name; arity = 1 }
let function_registration module_name name =
  { import_module = module_name; import_name = name; export_name = name;
    function_name = name; arity = 1 }
let synthetic_language_type = function
  | "read_clock" | "check" ->
      "arrow(synthetic:unit,synthetic:int)", "synthetic:unit", "synthetic:int"
  | _ -> "arrow(synthetic:int,synthetic:int)", "synthetic:int", "synthetic:int"

let typed_signature owner name =
  let _, parameter, result = synthetic_language_type name in
  { owner; export_name = name; parameters = [ "eqref" ]; results = [ "eqref" ];
    convention = "synthetic typed one-argument closure; not a source ABI certificate";
    language_parameters = [ parameter ]; language_result = result }
let exports names =
  List.mapi (fun ordinal source_name -> { source_name; ordinal; value_kind = `Closure }) names
let type_identities module_name exports =
  List.map (fun export ->
    let representation, _, _ = synthetic_language_type export.source_name in
    { scope = module_name;
      identity = Printf.sprintf "%s/%d" export.source_name export.ordinal;
      representation }) exports

let info ~module_name ~exports ~signatures ~required_globals ~registration_table = {
  format = current_format; version = current_version;
  report_abi = "CMW.report-abi.v1"; compiler_syntax = "synthetic-not-a-compiler";
  compiler_revision = Known "synthetic-not-a-source-revision"; module_name;
  cmi_digest = Unknown "synthetic fixture has no CMI"; cmi_path = Unknown "synthetic fixture has no CMI";
  cmi_sign = Unknown "synthetic fixture has no CMI"; cmi_all_cmi_crcs = [];
  source_filename = Unknown "synthetic fixture has no source filename"; output_prefix = Known module_name;
  main_module_block_size = List.length exports; required_globals; exports;
  type_identities = type_identities module_name exports; signatures; tags = [ tag_signature ];
  canonical_root = module_name ^ "!";
  root_layout = "CMW.root.ml-block.v1:tag+i32,length+i32,fields[16]:eqref;tag248=generative-constructor";
  registration_table; initialization_export = "initialize"; main_export = "main"; root_global_export = "unit_root";
  integer_representation = "signed-i31; arithmetic follows bounded i31 wrapping; larger OCaml integer constants rejected";
  unknowns = [ "synthetic Builder metadata: no source frontend, CMI, or transitive source acceptance claim" ] }

let define_registration builder register_function root registration_flag =
  Builder.define_function builder register_function
    [ Block (Block_empty,
        [ Global_get registration_flag; Br_if 0;
          Local_get 0; Ref_as_non_null; Global_set root;
          I32_const 1l; Global_set registration_flag ]) ]

let define_main builder core main_function register_function initialize_function root main_size closures =
  let slot index =
    match List.assoc_opt index closures with
    | Some function_index -> [ Ref_func function_index; Struct_new core.closure ]
    | None -> [ I32_const 0l; Ref_i31 ]
  in
  Builder.define_function builder main_function
    ([ I32_const 0l; I32_const (Int32.of_int main_size) ]
     @ List.concat (List.init 16 slot)
     @ [ Struct_new core.root; Local_set 0;
         Local_get 0; Ref_as_non_null;
         Ref_cast { nullable = false; heap = Type core.root };
         Call register_function; Call initialize_function; Global_get root ])

let add_common builder module_name =
  let registration_flag = Builder.add_global builder ~label:"registration once" ~mutable_:true I32 (Const_i32 0l) in
  let initialization_flag = Builder.add_global builder ~label:"initialization once" ~mutable_:true I32 (Const_i32 0l) in
  let root = Builder.add_global builder ~label:"unit root" ~mutable_:true eq (Const_ref_null Eq) in
  registration_flag, initialization_flag, root

let populate_shared () =
  let builder = Builder.create () in
  add_core builder;
  let core = get_core () in
  let packet = Builder.add_tag builder ~label:"canonical shared exception" core.tag in
  let decoy = Builder.add_tag builder ~label:"same-shape wrong exception identity" core.tag in
  let clock = Builder.add_global builder ~label:"shared initialization clock" ~mutable_:true I32 (Const_i32 0l) in
  let registration_flag, initialization_flag, root = add_common builder "Z_wasm_shared" in
  let register = Builder.reserve_function builder core.register in
  let initialize = Builder.reserve_function builder core.empty in
  let main = Builder.reserve_function builder ~locals:[ Some "root", eq ] core.main in
  let check = Builder.reserve_function builder core.check in
  let read_clock = Builder.add_function builder core.unary [ Global_get clock; Ref_i31 ] in
  let raise_shared = Builder.add_function builder core.unary [ Global_get root; Ref_as_non_null; Throw packet ] in
  let same_as_shared = Builder.add_function builder core.unary [ Global_get root; Local_get 0; Ref_eq; Ref_i31 ] in
  let mistyped_clock = Builder.add_function builder core.check [ Global_get clock ] in
  define_registration builder register root registration_flag;
  Builder.define_function builder initialize
    [ Block (Block_empty,
        [ Global_get initialization_flag; Br_if 0;
          I32_const 1l; Global_set clock;
          I32_const 1l; Global_set initialization_flag ]) ];
  define_main builder core main register initialize root 3 [ 0, read_clock; 1, raise_shared; 2, same_as_shared ];
  Builder.define_function builder check
    [ I32_const 0l; Ref_i31;
      Global_get root; Ref_as_non_null;
      Ref_cast { nullable = false; heap = Type core.root };
      Struct_get (core.root, 2);
      Ref_cast { nullable = false; heap = Type core.closure };
      Struct_get (core.closure, 0);
      Call_ref core.unary; Ref_cast { nullable = false; heap = I31 }; I31_get true;
      I32_const 1l; I32_binary I32_eq;
      (* Mutate a real eqref slot in the retained root and compare function identity. *)
      Global_get root; Ref_as_non_null;
      Ref_cast { nullable = false; heap = Type core.root };
      Global_get root; Ref_as_non_null;
      Ref_cast { nullable = false; heap = Type core.root };
      Struct_get (core.root, 2);
      Struct_set (core.root, 17);
      Global_get root; Ref_as_non_null;
      Ref_cast { nullable = false; heap = Type core.root };
      Struct_get (core.root, 2);
      Global_get root; Ref_as_non_null;
      Ref_cast { nullable = false; heap = Type core.root };
      Struct_get (core.root, 17);
      Ref_eq;
      I32_binary I32_and;
      Global_get clock; I32_const 1l; I32_binary I32_eq;
      I32_binary I32_and ];
  List.iter (fun (name, index) -> Builder.export_function builder name index)
    [ registration "Z_wasm_shared", register; "initialize", initialize; "main", main;
      "read_clock", read_clock; "raise_shared", raise_shared; "same_as_shared", same_as_shared;
      "mistyped_clock", mistyped_clock; "__melange_link_check", check ];
  Builder.export_global builder "unit_root" root;
  Builder.export_tag builder "ocaml_exception" packet;
  Builder.export_tag builder "wrong_ocaml_exception" decoy;
  builder

let populate_main ?(module_name = "A_wasm_main") ?(parent = "Z_wasm_shared") ?(offset = 1)
    ?(check_parent_root = true) ?second_parent () =
  let builder = Builder.create () in
  add_core builder;
  let core = get_core () in
  let namespace = "melange.unit." ^ parent in
  let import name = Builder.import_function builder ~module_name:namespace ~name core.unary in
  let read_clock = import "read_clock" in
  let register_shared = Builder.import_function builder ~module_name:namespace
    ~name:(registration parent) core.register in
  ignore register_shared;
  let raise_shared = import "raise_shared" in
  let same_as_shared = import "same_as_shared" in
  let shared_root = Builder.import_global builder ~module_name:namespace ~name:"unit_root"
    { global_value = eq; global_mutable = true } in
  let initialize_shared = Builder.import_function builder ~module_name:namespace ~name:"initialize" core.empty in
  let packet = Builder.import_tag builder ~module_name:namespace ~name:"ocaml_exception" core.tag in
  let second_initializer = Option.map (fun parent ->
    Builder.import_function builder ~module_name:("melange.unit." ^ parent) ~name:"initialize" core.empty)
    second_parent
  in
  Option.iter (fun parent ->
    ignore (Builder.import_function builder ~module_name:("melange.unit." ^ parent)
      ~name:(registration parent) core.register);
    ignore (Builder.import_global builder ~module_name:("melange.unit." ^ parent) ~name:"unit_root"
      { global_value = eq; global_mutable = true })) second_parent;
  let observed = Builder.add_global builder ~label:"observed dependency clock" ~mutable_:true I32 (Const_i32 0l) in
  let registration_flag, initialization_flag, root = add_common builder module_name in
  let register = Builder.reserve_function builder core.register in
  let initialize = Builder.reserve_function builder core.empty in
  let main = Builder.reserve_function builder ~locals:[ Some "root", eq ] core.main in
  let check = Builder.reserve_function builder ~locals:[ Some "caught payload", eq ] core.check in
  let propagate = Builder.add_function builder ~locals:[ Some "exception", nullable Exn ] core.unary
    [ Block (Block_value eq,
        [ Block (Block_type core.catch_ref,
            [ Try_table
                ( Block_empty,
                  [ { catch_tag = packet; catch_label = 0; catch_ref = true } ],
                  [ Local_get 0; Call raise_shared; Drop ] );
              Unreachable ]);
          Local_set 1; Drop; Local_get 1; Throw_ref ]);
      Unreachable ]
  in
  define_registration builder register root registration_flag;
  Builder.define_function builder initialize
    [ Block (Block_empty,
        ([ Global_get initialization_flag; Br_if 0; Call initialize_shared ]
         @ Option.to_list (Option.map (fun function_index -> Call function_index) second_initializer)
         @ [ I32_const 0l; Ref_i31; Call read_clock;
             Ref_cast { nullable = false; heap = I31 }; I31_get true;
             I32_const 100l; I32_binary I32_mul;
             I32_const (Int32.of_int offset); I32_binary I32_add;
             Global_set observed;
             I32_const 1l; Global_set initialization_flag ])) ];
  define_main builder core main register initialize root 4
    [ 0, read_clock; 1, raise_shared; 2, same_as_shared ];
  let check_body =
    Block (Block_value I32,
      [ Block (Block_value eq,
          [ Try_table
              ( Block_empty,
                [ { catch_tag = packet; catch_label = 0; catch_ref = false } ],
                [ I32_const 0l; Ref_i31; Call propagate; Drop ] );
            Unreachable ]);
        Local_tee 0;
        Call same_as_shared; Ref_cast { nullable = false; heap = I31 }; I31_get true ])
  in
  Builder.define_function builder check
    ([ check_body ]
     @ (if check_parent_root then [ Global_get shared_root; Local_get 0; Ref_eq; I32_binary I32_and ]
        else [])
     @ [ I32_const (Int32.of_int (100 + offset)); Global_get observed; I32_binary I32_eq;
         I32_binary I32_and ]);
  List.iter (fun (name, index) -> Builder.export_function builder name index)
    [ registration module_name, register; "initialize", initialize; "main", main;
      "read_clock", read_clock; "raise_shared", raise_shared; "same_as_shared", same_as_shared;
      "check", check; "__melange_link_check", check ];
  Builder.export_global builder "unit_root" root;
  Builder.export_tag builder "ocaml_exception" packet;
  builder

let encode_cmw info =
  let buffer = Buffer.create 512 in
  let byte value = Buffer.add_char buffer (Char.chr value) in
  let u32 value = List.iter (fun shift -> Buffer.add_char buffer (Char.chr ((value lsr shift) land 0xff))) [ 0; 8; 16; 24 ] in
  let string value = u32 (String.length value); Buffer.add_string buffer value in
  let list encode values = u32 (List.length values); List.iter encode values in
  let evidence = function Known value -> byte 1; string value | Unknown reason -> byte 0; string reason in
  Buffer.add_string buffer "MCMW"; u32 info.version; string info.format;
  string info.report_abi; string info.compiler_syntax; evidence info.compiler_revision; string info.module_name;
  evidence info.cmi_digest; evidence info.cmi_path; evidence info.cmi_sign;
  list (fun (item : cmi_crc) -> string item.unit_name;
    match item.digest with None -> byte 0 | Some digest -> byte 1; string digest) info.cmi_all_cmi_crcs;
  evidence info.source_filename; evidence info.output_prefix; u32 info.main_module_block_size;
  list (fun (item : required_global) -> string item.module_name; string item.export_name;
    byte (match item.kind with Module_root -> 0 | Exception_symbol -> 1)) info.required_globals;
  list (fun (item : export) -> string item.source_name; u32 item.ordinal;
    byte (match item.value_kind with `Eqref -> 0 | `Closure -> 1)) info.exports;
  list (fun (item : type_identity) -> string item.scope; string item.identity; string item.representation) info.type_identities;
  list (fun (item : signature) -> string item.owner; string item.export_name;
    list string item.parameters; list string item.results; string item.convention;
    list string item.language_parameters; string item.language_result) info.signatures;
  list (fun (item : tag_signature) -> string item.owner; string item.export_name; list string item.payload) info.tags;
  string info.canonical_root; string info.root_layout;
  list (fun (item : registration) -> string item.import_module; string item.import_name;
    string item.export_name; string item.function_name; u32 item.arity) info.registration_table;
  string info.initialization_export; string info.main_export; string info.root_global_export;
  string info.integer_representation; list string info.unknowns;
  Buffer.contents buffer

let write path contents =
  let channel = open_out_bin path in
  Fun.protect ~finally:(fun () -> close_out channel) (fun () -> output_string channel contents)

let serialize label builder =
  match Builder.serialize builder with
  | Error message -> failwith (label ^ ": " ^ message)
  | Ok wasm ->
      if Builder.serialize builder <> Ok wasm then failwith (label ^ ": nondeterministic writer");
      wasm

let hex path =
  let digits = "0123456789abcdef" in
  String.concat "" (List.init (String.length path) (fun index ->
    let code = Char.code path.[index] in
    Printf.sprintf "%c%c" digits.[code lsr 4] digits.[code land 15]))

let forwarding_info ~module_name ~parents =
  let parent = match parents with [] -> invalid_arg "forwarding_info expects a parent" | parent :: _ -> parent in
  let export_names = [ "read_clock"; "raise_shared"; "same_as_shared"; "check" ] in
  let exports = exports export_names in
  let required_globals = List.map (fun module_name ->
    { module_name; export_name = "unit_root"; kind = Module_root }) parents
  in
  let registration_table = self_registration module_name
    :: (List.map root_registration parents
        @ List.map (function_registration parent) [ "read_clock"; "raise_shared"; "same_as_shared" ])
  in
  info ~module_name ~exports ~signatures:(List.map (typed_signature module_name) export_names)
    ~required_globals ~registration_table
  |> fun info -> { info with tags = [ { tag_signature with owner = "melange.unit." ^ parent } ] }

let shared_unit () =
  let exports_z = exports [ "read_clock"; "raise_shared"; "same_as_shared" ] in
  "Z_wasm_shared", info ~module_name:"Z_wasm_shared" ~exports:exports_z
    ~signatures:(List.map (typed_signature "Z_wasm_shared") [ "read_clock"; "raise_shared"; "same_as_shared" ])
    ~required_globals:[] ~registration_table:[ self_registration "Z_wasm_shared" ],
  populate_shared ()

let forwarding_unit module_name parents offset check_parent_root =
  let second_parent = match parents with _ :: second :: _ -> Some second | _ -> None in
  module_name, forwarding_info ~module_name ~parents,populate_main ~module_name ~parent:(List.hd parents) ~offset ~check_parent_root ?second_parent ()

let write_unit directory (module_name, info, builder) =
  let prefix = Filename.concat directory module_name in
  write (prefix ^ ".cmw") (encode_cmw info);
  let parsed = Unit_info.read_file (prefix ^ ".cmw") in
  if parsed <> info then failwith (module_name ^ ": CMW roundtrip changed metadata");
  write (prefix ^ ".wasm") (serialize module_name builder)

let synthetic_manifest directory ~roots ~names =
  let zero = String.make 64 '0' in
  let entry name = "u " ^ zero ^ " " ^ zero ^ " " ^ zero ^ " " ^ hex (name ^ ".cmw") ^ "\n" in
  let manifest = Artifact_manifest.current_header ^ "\n" ^ String.concat "" (List.map entry names)
    ^ String.concat "" (List.map (fun root -> "r " ^ root ^ "\n") roots)
  in
  write (Filename.concat directory "synthetic.mwlink") manifest

let generate directory =
  let shared = shared_unit () in
  let main = forwarding_unit "A_wasm_main" [ "Z_wasm_shared" ] 1 true in
  List.iter (write_unit directory) [ shared; main ];
  synthetic_manifest directory ~roots:[ "A_wasm_main" ] ~names:[ "A_wasm_main"; "Z_wasm_shared" ];
  Printf.printf "SYNTHETIC_ONLY Builder modules generated (not source acceptance)\n"

let generate_forwarding directory =
  let shared = shared_unit () in
  let middle_b = forwarding_unit "B_reexport" [ "Z_wasm_shared" ] 2 true in
  let middle_c = forwarding_unit "C_reexport" [ "Z_wasm_shared" ] 3 true in
  let outer = forwarding_unit "A_forward" [ "B_reexport"; "C_reexport" ] 4 false in
  List.iter (write_unit directory) [ shared; middle_b; middle_c; outer ];
  synthetic_manifest directory ~roots:[ "A_forward" ]
    ~names:[ "A_forward"; "B_reexport"; "Z_wasm_shared"; "C_reexport" ];
  Printf.printf "SYNTHETIC_FORWARDING_ONLY three-unit re-export and diamond (not source acceptance)\n"

let compose ?(forwarding = false) directory =
  let path = Filename.concat directory "synthetic.mwlink" in
  let manifest = Artifact_manifest.read_file path in
  let pairs = Artifact_manifest.resolve_unit_paths ~manifest_path:path manifest in
  let composed = Composer.prepare pairs ~roots:manifest.roots in
  let expected_order = if forwarding then [ "Z_wasm_shared"; "B_reexport"; "C_reexport"; "A_forward" ]
    else [ "Z_wasm_shared"; "A_wasm_main" ]
  in
  if Composer.initialization_order composed <> expected_order then failwith "root composer order";
  let document, runner = Composer.render composed Synthetic_metadata_only in
  Composer.write directory "link-manifest.json" document;
  Composer.write directory "run.mjs" runner

let () =
  if Array.length Sys.argv = 4 && Sys.argv.(2) = "--forward" && Sys.argv.(3) = "--compose" then compose ~forwarding:true Sys.argv.(1)
  else if Array.length Sys.argv = 3 && Sys.argv.(2) = "--compose" then compose Sys.argv.(1)
  else if Array.length Sys.argv = 3 && Sys.argv.(2) = "--forward" then generate_forwarding Sys.argv.(1)
  else if Array.length Sys.argv = 2 then generate Sys.argv.(1)
  else failwith "usage: gen_synthetic OUTPUT_DIRECTORY [--forward] [--compose]"
