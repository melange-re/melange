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
