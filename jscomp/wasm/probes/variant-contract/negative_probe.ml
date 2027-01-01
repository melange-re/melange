open Melange_compiler_libs

module Contract = Variant_contract_standalone_probe.Variant_contract

let expect_rejection label = function
  | Error message -> Printf.printf "%s: expected rejection: %s\n" label message
  | Ok _ -> failwith ("unsupported ordinary-variant evidence accepted: " ^ label)

let get label = function
  | Ok value -> value
  | Error message -> failwith (label ^ ": " ^ message)

let () =
  if Array.length Sys.argv <> 4 then
    invalid_arg "negative-probe (source|declaration) fixture.cmi fixture.cmt";
  let mode = Sys.argv.(1) in
  if not (List.mem mode ["source"; "declaration"]) then invalid_arg "negative probe mode";
  let current = Cmi_format.read_cmi Sys.argv.(2) in
  let cmt = Cmt_format.read_cmt Sys.argv.(3) in
  let typedtree =
    match cmt.Cmt_format.cmt_annots with
    | Implementation structure -> structure
    | _ -> failwith "fixture does not contain a Typedtree structure"
  in
  let declarations =
    List.concat_map
      (fun (item : Typedtree.structure_item) ->
        match item.str_desc with
        | Tstr_type (_, declarations) -> declarations
        | _ -> [])
      typedtree.str_items
  in
  let local_declaration_uids =
    List.map
      (fun (declaration : Typedtree.type_declaration) ->
        declaration.typ_id, declaration.typ_type.type_uid)
      declarations
  in
  let t =
    get "negative context"
      (Contract.of_typedtree ~module_name:current.cmi_name ~local_declaration_uids
         ~local_pattern_annotations:(Melange_wasm_capture.local_pattern_annotations typedtree)
         ~current ~dependencies:[] typedtree)
  in
  begin
    match mode with
    | "source" ->
        expect_rejection (current.cmi_name ^ " Typedtree") (Contract.check_source t)
    | "declaration" ->
        if declarations = [] then failwith "negative declaration fixture has no declaration";
        List.iter
          (fun (declaration : Typedtree.type_declaration) ->
            let path = Path.Pident declaration.typ_id in
            let instance = Ctype.newconstr path declaration.typ_type.type_params in
            expect_rejection (Ident.name declaration.typ_id)
              (Contract.declaration_of_path t ~owner:current.cmi_name ~instance path))
          declarations
    | _ -> assert false
  end;
  Printf.printf "%s: unsupported declaration was not admitted\n" current.cmi_name
