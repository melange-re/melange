open Unit_info

module Strings = Set.Make (String)
module String_map = Map.Make (String)

type plan = {
  instantiation_order : Unit_info.t list;
  initialization_order : Unit_info.t list;
  requested_roots : string list;
}

type error =
  | Duplicate_unit of string
  | Duplicate_root of string
  | Unknown_root of string
  | Missing_provider of { consumer : string; provider : string; reason : string }
  | Root_cycle of string list
  | Provider_cycle of string list

exception Error of error

let pp_error ppf = function
  | Duplicate_unit name -> Format.fprintf ppf "duplicate CMW unit %s; module stamps cannot disambiguate two artifacts" name
  | Duplicate_root name -> Format.fprintf ppf "duplicate requested root %s" name
  | Unknown_root name -> Format.fprintf ppf "requested root %s has no supplied CMW unit" name
  | Missing_provider { consumer; provider; reason } ->
      Format.fprintf ppf "unit %s requires %s (%s), but no such CMW unit was supplied" consumer provider reason
  | Root_cycle chain ->
      Format.fprintf ppf "unsupported recursive module initialization: %s; split the module cycle or explicitly compile a proven recursive-module subset"
        (String.concat " -> " chain)
  | Provider_cycle chain ->
      Format.fprintf ppf "cyclic Wasm provider instantiation is unsupported: %s" (String.concat " -> " chain)

let error_to_string error = Format.asprintf "%a" pp_error error

let required_dependencies info =
  List.map
    (fun (item : Unit_info.required_global) ->
      let reason = match item.kind with
        | Unit_info.Module_root -> "Lambda Module_root " ^ item.export_name
        | Unit_info.Exception_symbol -> "canonical exception symbol " ^ item.export_name
      in
      item.module_name, reason)
    info.Unit_info.required_globals
  @ List.filter_map
      (fun (item : Unit_info.registration) ->
        if item.import_module = info.Unit_info.module_name then None
        else Some (item.import_module, "typed registration " ^ item.import_name))
      info.Unit_info.registration_table

let root_dependencies info =
  List.filter_map (fun (item : Unit_info.required_global) ->
    match item.kind with
    | Unit_info.Module_root -> Some item.module_name
    | Unit_info.Exception_symbol -> None)
    info.Unit_info.required_globals

let plan units ~roots =
  let table =
    List.fold_left (fun table (info : Unit_info.t) ->
      if String_map.mem info.module_name table then raise (Error (Duplicate_unit info.module_name));
      String_map.add info.module_name info table)
      String_map.empty units
  in
  ignore (List.fold_left (fun seen root ->
    if Strings.mem root seen then raise (Error (Duplicate_root root));
    if not (String_map.mem root table) then raise (Error (Unknown_root root));
    Strings.add root seen) Strings.empty roots);
  if roots = [] then raise (Error (Unknown_root "<empty root list>"));
  let find name = String_map.find name table in
  let rec closure visit_dependencies pending selected =
    match pending with
    | [] -> selected
    | name :: rest when Strings.mem name selected -> closure visit_dependencies rest selected
    | name :: rest ->
        let info = find name in
        let selected = Strings.add name selected in
        let dependencies = visit_dependencies info in
        List.iter (fun (provider, reason) ->
          if not (String_map.mem provider table) then
            raise (Error (Missing_provider { consumer = name; provider; reason }))) dependencies;
        closure visit_dependencies (List.map fst dependencies @ rest) selected
  in
  let linked = closure required_dependencies roots Strings.empty in
  let initialized =
    closure
      (fun info -> List.map (fun provider -> provider, "Lambda Module_root") (root_dependencies info))
      roots Strings.empty
  in
  let original_position =
    List.mapi (fun index (info : Unit_info.t) -> info.module_name, index) units
    |> List.to_seq |> String_map.of_seq
  in
  let find_cycle selected dependencies =
    let completed = Hashtbl.create 17 in
    let rec visit path name =
      if List.mem name path then begin
        let chain = List.rev path in
        let rec from_start = function
          | [] -> assert false
          | item :: rest when item = name -> item :: rest
          | _ :: rest -> from_start rest
        in
        Some (from_start chain @ [ name ])
      end else if Hashtbl.mem completed name then None
      else begin
        let rec first = function
          | [] ->
              Hashtbl.add completed name ();
              None
          | dependency :: rest when Strings.mem dependency selected ->
              (match visit (name :: path) dependency with
               | Some _ as cycle -> cycle
               | None -> first rest)
          | _ :: rest -> first rest
        in
        first (dependencies (find name))
      end
    in
    let rec first = function
      | [] -> [ "<unknown cycle>" ]
      | (name, _) :: rest ->
          (match visit [] name with Some cycle -> cycle | None -> first rest)
    in
    first (String_map.bindings table |> List.filter (fun (name, _) -> Strings.mem name selected))
  in
  let stable_order ~root selected dependencies =
    let rec loop emitted remaining =
      let ready = List.filter (fun (info : Unit_info.t) ->
        List.for_all (fun dependency -> Strings.mem dependency emitted) (dependencies info)) remaining
      in
      match ready with
      | [] ->
          if remaining = [] then []
          else
            let cycle = find_cycle selected dependencies in
            raise (Error (if root then Root_cycle cycle else Provider_cycle cycle))
      | _ ->
          let names = List.map (fun (info : Unit_info.t) -> info.module_name) ready in
          let emitted = List.fold_left (fun set name -> Strings.add name set) emitted names in
          let remaining = List.filter (fun (info : Unit_info.t) -> not (List.mem info.module_name names)) remaining in
          ready @ loop emitted remaining
    in
    let selected_units = List.filter (fun (info : Unit_info.t) -> Strings.mem info.module_name selected) units in
    let selected_units = List.sort (fun (left : Unit_info.t) right ->
      Int.compare (String_map.find left.module_name original_position)
        (String_map.find right.module_name original_position)) selected_units
    in
    loop Strings.empty selected_units
  in
  let initialization_order = stable_order ~root:true initialized root_dependencies in
  let instantiation_order = stable_order ~root:false linked
    (fun info -> List.map fst (required_dependencies info)) in
  { instantiation_order; initialization_order; requested_roots = roots }
