Global_categories.value := !Global_categories.value * 10 + 2
let () =
  match Global_categories.global with
  | Global fields ->
      let alias = fields.pointer in
      alias := !alias + 1;
      fields.atomic <- fst fields.atomic + 1, snd fields.atomic + 2;
      fields.integer <- fields.integer + 3;
      fields.float <- fields.float +. 10.0;
      fields.unboxed <- fields.unboxed + 4
  | _ -> ()

let trace =
  match Global_categories.global with
  | Global fields -> [| !Global_categories.value; fst fields.atomic; snd fields.atomic; fields.integer; !(fields.pointer); int_of_float fields.float; fields.unboxed |]
  | _ -> [| -1 |]
