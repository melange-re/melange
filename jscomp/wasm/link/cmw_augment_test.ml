(* Production-codec corruptions used only by the CMW/CMI boundary regression.
   These are deliberately invalid metadata choices, not valid encoder defaults. *)
module Cmw_info = Wasm_link.Unit_info
module Shape = Wasm_shape.Shape

let usage = "usage: cmw_augment_test INPUT.cmw OUTPUT.cmw EXPORT PATH KIND"
let die message = prerr_endline ("cmw_augment_test: " ^ message); exit 2

let scalar = Shape.{ shape = Non_function; stages = None; nested = None }

let function_value = function
  | `Immediate -> Shape.{
      shape = Arrow (Non_function, Non_function);
      stages = Some [1];
      nested = Some (Result scalar) }
  | `Staged -> Shape.{
      shape = Arrow (Non_function, Non_function);
      stages = Some [1; 1];
      nested = Some (Result {
        shape = Arrow (Non_function, Non_function);
        stages = Some [1];
        nested = Some (Result { shape = Unknown; stages = None; nested = None }) }) }

let mutate kind (value : Shape.value) =
  match kind with
  | "original-result-attack" ->
      (* Exact recovered reviewer mutation, including replacement of the outer
         root description rather than merely its pre-existing nested result. *)
      let returned = function_value `Immediate in
      Shape.{ shape = Arrow (Non_function, returned.shape);
              stages = Some [1]; nested = Some (Result returned) }
  | "callable" -> Shape.(function_value (match value.stages with
      | Some (_ :: _ :: _) -> `Staged | _ -> `Immediate))
  | "deep-callable" -> function_value `Staged
  | "non-function" -> Shape.{ shape = Non_function; stages = None; nested = None }
  | "erase-stages" -> Shape.{ value with stages = Some [] }
  | "split-residual-stages" ->
      (* Independent review's production-codec attack: the CMI and provider
         Wasm remain valid, but one two-argument residual is represented as
         two unary activations. Shape/total arrow count alone cannot reject it. *)
      (match value.Shape.stages, value.nested with
      | Some [1; 2], Some (Result body) ->
          (match body.shape, body.stages, body.nested with
          | Arrow (parameter, Arrow (_, result)), Some [2], Some (Result terminal) ->
              let returned = Shape.{ shape = Arrow (parameter, result); stages = Some [1];
                                     nested = Some (Result terminal) } in
              let body = { body with Shape.stages = Some [1]; nested = Some (Result returned) } in
              Shape.{ shape = value.shape; stages = Some [1; 1; 1]; nested = Some (Result body) }
          | _ -> die "review split-stage mutation requires an exact residual [2]")
      | _ -> die "review split-stage mutation requires root stages [1;2]")
  | "invent-result" ->
      (match value.Shape.shape, value.stages, value.nested with
      | Arrow _, None, None -> Shape.{ value with stages = Some [1] }
      | _ -> die "invented activation requires an unstaged dynamic result")
  | "erase-result" ->
      (match value.Shape.stages with Some (_ :: _) -> Shape.{ value with nested = None }
      | _ -> die "root must have a known physical activation")
  | "erase-residual-stage" ->
      (match value.Shape.stages with
      | Some stages when List.length stages > 1 ->
          let remaining = List.rev (List.tl (List.rev stages)) in
          Shape.{ value with stages = Some remaining }
      | _ -> die "erasing a residual activation requires at least two result stages")
  | "shorten-child-result" ->
      (match value.stages, value.nested with
      | Some [_], Some (Result body) -> Shape.{ value with nested = Some (Result { body with Shape.stages = Some [1] }) }
      | _ -> die "root must have one retained dynamic result")
  | "erase-container" -> Shape.{ shape = Unknown; stages = None; nested = None }
  | _ -> die ("unknown mutation " ^ kind)

let rec descend path kind value =
  match path with
  | [] -> mutate kind value
  | part :: rest ->
      match part, value.Shape.nested with
      | "result", Some (Result nested) ->
          let nested = descend rest kind nested in
          { value with Shape.nested = Some (Result nested) }
      | field, Some (Fields fields) when String.starts_with ~prefix:"field" field
          && String.length field > 5 ->
          let index = match int_of_string_opt (String.sub field 5 (String.length field - 5)) with
            | Some index -> index
            | None -> die ("invalid field selector " ^ field)
          in
          if index < 0 || index >= List.length fields then die "CMI has no such field";
          let fields = List.mapi (fun position value ->
            if position = index then descend rest kind value else value) fields in
          { value with Shape.nested = Some (Fields fields) }
      | _ -> die ("CMW has no such nested path at " ^ part)

let () =
  match Array.to_list Sys.argv with
  | [_; input; output; export_name; path; kind] ->
      let original = Cmw_info.read_file input in
      let path = String.split_on_char '.' path in
      let matches = List.filter (fun (entry : Cmw_info.export_shape) ->
        entry.source_name = export_name) original.export_shapes in
      (match matches with [_] -> () | _ -> die "export is not exactly one CMW entry");
      let selected = List.hd matches in
      let export_shapes = List.map (fun (entry : Cmw_info.export_shape) ->
        if entry.source_name <> export_name then entry
        else
          let original_value =
            { Shape.shape = entry.shape; stages = entry.stages; nested = entry.nested } in
          let value = match path with
            | ["root"] -> mutate kind original_value
            | _ -> descend path kind original_value
          in
          { entry with Cmw_info.shape = value.shape; stages = value.stages;
                       nested = value.nested }) original.export_shapes in
      let updated = { original with Cmw_info.export_shapes } in
      if { original with Cmw_info.export_shapes = [] } <>
         { updated with Cmw_info.export_shapes = [] } then
        die "a protected identity field changed";
      let changed = List.find (fun (entry : Cmw_info.export_shape) ->
        entry.source_name = export_name) export_shapes in
      if changed = selected then die "requested augmentation did not alter recursive provenance";
      let encoded = Cmw_info.encode updated in
      ignore (Cmw_info.of_string ~source:output encoded);
      let channel = open_out_bin output in
      output_string channel encoded;
      close_out channel
  | _ -> prerr_endline usage; exit 64
