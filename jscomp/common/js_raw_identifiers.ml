(* Copyright (C) 2026- Authors of Melange *)
open Import

(* Parse at print time so raw code arriving through a .cmj is included. Unlike
   scanning words, the parser decodes identifier escapes and ignores comments
   and string contents. Keep all identifiers, including local declarations. *)
let collect code =
  let names = ref String.Set.empty in
  let mapper =
    object
      inherit [Js_parser.Loc.t] Js_parser.Flow_ast_mapper.mapper

      method! identifier ((_, { Js_parser.Flow_ast.Identifier.name; _ }) as id)
          =
        names := String.Set.add name !names;
        id
    end
  in
  let env = Js_parser.Parser_env.init_env None code in
  let ast, errors =
    Js_parser.Parser_flow.do_parse env Js_parser.Parser_flow.Parse.program false
  in
  ignore (mapper#program ast);
  (* Raw code can use syntax newer than our parser. Reserve words from such
     fragments as well, without adding diagnostics during printing. *)
  (if errors <> [] then
     let word = function
       | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '$' -> true
       | c -> Char.code c >= 128
     in
     let len = String.length code in
     let rec scan i =
       if i < len then
         if word code.[i] then (
           let j = ref (i + 1) in
           while !j < len && word code.[!j] do
             incr j
           done;
           names := String.Set.add (String.sub code ~pos:i ~len:(!j - i)) !names;
           scan !j)
         else scan (i + 1)
     in
     scan 0);
  !names

(* A regular JS function introduces its own receiver and arguments. An
   arrow inherits both from the enclosing OCaml function. *)
let observes_call code =
  let open Js_parser in
  let exception Observed in
  let mapper =
    object
      inherit [Loc.t] Flow_ast_mapper.mapper as super
      method! function_declaration _ fn = fn

      method! expression ((_, expr) as node) =
        match expr with
        | Flow_ast.Expression.Function _ -> node
        | This _ | Identifier (_, { name = "arguments" | "eval"; _ }) ->
            raise Observed
        | _ -> super#expression node
    end
  in
  (* The fragment runs inside a function, where [new.target] is legal. *)
  let env = Parser_env.init_env None code in
  let env =
    Parser_env.enter_function env ~async:false ~generator:false
      ~simple_params:true
  in
  let ast, errors = Parser_flow.do_parse env Parser_flow.Parse.program false in
  try
    ignore (mapper#program ast);
    errors <> []
  with Observed -> true

(* Only var escapes a block. Bindings in functions and classes stay local. *)
let iter_bindings statements ~f =
  let open Js_parser in
  let bind (_, { Flow_ast.Identifier.name; _ }) = f name in
  let collector =
    object
      inherit [Loc.t] Flow_ast_mapper.mapper as super
      val mutable block_depth = 0
      method! expression expression = expression

      method! statement ((_, statement) as node) =
        match statement with
        | Flow_ast.Statement.Block _ | For _ | ForIn _ | ForOf _ | Switch _
        | Try _ ->
            block_depth <- block_depth + 1;
            let node = super#statement node in
            block_depth <- block_depth - 1;
            node
        | _ -> super#statement node

      method! function_declaration _loc function_ =
        let { Flow_ast.Function.id; _ } = function_ in
        if block_depth = 0 then Option.iter ~f:bind id;
        function_

      method! class_declaration _loc class_ =
        let { Flow_ast.Class.id; _ } = class_ in
        if block_depth = 0 then Option.iter ~f:bind id;
        class_

      method! pattern_identifier ?kind identifier =
        (match kind with
        | Some Flow_ast.Variable.Var -> bind identifier
        | Some (Let | Const) when block_depth = 0 -> bind identifier
        | Some (Let | Const) | None -> ());
        identifier

      method! pattern_object_property_identifier_key ?kind:_ key = key
    end
  in
  ignore (collector#toplevel_statement_list statements)
