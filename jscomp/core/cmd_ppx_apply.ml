open Import

let write_ast (type a) (kind : a Ml_binary.kind) fn (ast : a) =
  Io.write_filev_exn fn
    (Ml_binary.to_strings kind ~input_name:!Location.input_name ast)

let temp_ppx_file () =
  Filename.temp_file "ppx" (Filename.basename !Location.input_name)

let apply_rewriter fn_in ppx fn_out =
  let comm =
    String.concat ~sep:" " [ ppx; Filename.quote fn_in; Filename.quote fn_out ]
  in
  let ok = Ccomp.command comm = 0 in
  if not ok then Cmd_ast_exception.cannot_run comm;
  if not (Sys.file_exists fn_out) then Cmd_ast_exception.cannot_run comm;
  fn_out

let read_ast (type a) (kind : a Ml_binary.kind) fn : a =
  let { Ast_io.ast; _ } =
    Ast_io.read_exn (File fn) ~input_kind:Necessarily_binary
  in
  match (kind, ast) with
  | Ml, Impl ast -> ast
  | Mli, Intf ast -> ast
  | _ -> assert false

(** [ppxs] are a stack,
    [-ppx1 -ppx2  -ppx3]
    are stored as [-ppx3; -ppx2; -ppx1]
    [fold_right] happens to process the first one *)
let rewrite kind ppxs ast =
  let fn_in = temp_ppx_file () in
  let files = ref [ fn_in ] in
  let apply ppx input =
    let output = temp_ppx_file () in
    files := output :: !files;
    apply_rewriter input ppx output
  in
  Fun.protect
    ~finally:(fun () -> List.iter !files ~f:Misc.remove_file)
    (fun () ->
      write_ast kind fn_in ast;
      read_ast kind (List.fold_right ppxs ~init:fn_in ~f:apply))

let apply_rewriters ?(restore = true) ~tool_name (type a)
    (kind : a Ml_binary.kind) (ast : a) : a =
  match !Clflags.all_ppx with
  | [] -> ast
  | ppxs -> (
      match kind with
      | Ml_binary.Ml ->
          ast
          |> Ast_mapper.add_ppx_context_str ~tool_name
          |> rewrite Ml ppxs
          |> Ast_mapper.drop_ppx_context_str ~restore
      | Ml_binary.Mli ->
          ast
          |> Ast_mapper.add_ppx_context_sig ~tool_name
          |> rewrite Mli ppxs
          |> Ast_mapper.drop_ppx_context_sig ~restore)
