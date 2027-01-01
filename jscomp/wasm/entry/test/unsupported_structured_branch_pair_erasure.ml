let pair = ((fun x -> x + 1), (fun x y -> (x * 100) + y))
let attack flag =
  let raw : Obj.t = if flag then Obj.repr 0 else Obj.repr pair in
  Obj.set_field raw 1 (Obj.repr 0)
let () = attack false
let after = (snd pair) 3 4
