module Cmw = Wasm_shape.Cmw_info
module Shape = Wasm_shape.Shape

let kind (shape : Shape.t) =
  match shape with
  | Unknown -> "unknown" | Non_function -> "non_function" | Variable _ -> "variable"
  | Arrow _ -> "arrow" | Tuple _ -> "tuple" | List _ -> "list"
  | Array _ -> "array" | Record _ -> "record"

let stages stages =
  match stages with None -> "none" | Some xs -> String.concat "," (List.map string_of_int xs)

let rec dump_value label (value : Shape.value) =
  Printf.printf "%s shape=%s stages=[%s]\n" label (kind value.shape) (stages value.stages);
  match value.nested with
  | None -> ()
  | Some (Result body) -> dump_value (label ^ ".result") body
  | Some (Fields fields) -> List.iteri (fun index field -> dump_value (Printf.sprintf "%s.field%d" label index) field) fields

let dump label (info : Cmw.t) =
  List.iter (fun (item : Cmw.export_shape) ->
    Printf.printf "%s export=%s shape=%s stages=[%s]\n" label item.source_name (kind item.shape) (stages item.stages);
    match item.nested with
    | None -> ()
    | Some (Result body) -> dump_value (label ^ "." ^ item.source_name ^ ".result") body
    | Some (Fields fields) -> List.iteri (fun index field -> dump_value (Printf.sprintf "%s.%s.field%d" label item.source_name index) field) fields)
    info.Cmw.export_shapes

let () =
  if Array.length Sys.argv <> 4 then failwith "usage: cmw_augment INPUT OUTPUT EXPORT";
  let input, output, target = Sys.argv.(1), Sys.argv.(2), Sys.argv.(3) in
  let info = Cmw.read_file input in
  dump "before" info;
  let scalar = ({ Shape.shape = Non_function; stages = None; nested = None } : Shape.value) in
  let returned = ({ Shape.shape = Arrow (Non_function, Non_function); stages = Some [1];
                    nested = Some (Result scalar) } : Shape.value) in
  let replacement = { Shape.shape = Arrow (Non_function, returned.shape); stages = Some [1];
                      nested = Some (Result returned) } in
  let seen = ref false in
  let export_shapes = List.map (fun (item : Cmw.export_shape) ->
    if String.equal item.source_name target then begin
      seen := true;
      { item with shape = replacement.shape; stages = replacement.stages; nested = replacement.nested }
    end else item) info.export_shapes in
  if not !seen then failwith ("missing export " ^ target);
  let updated = { info with export_shapes } in
  let channel = open_out_bin output in
  Fun.protect ~finally:(fun () -> close_out_noerr channel) (fun () -> output_string channel (Cmw.encode updated));
  let decoded = Cmw.read_file output in
  dump "after" decoded
