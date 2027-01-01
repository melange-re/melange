module Original = Owner_provider
module Alias = Original
module Shadow = struct
  type owned = { left : int; right : string }
  let value = { left = 1; right = "shadow" }
end

let imported : Owner_provider.owned = Alias.value
let projected = Alias.answer imported
let shadow_answer = Shadow.value.left + String.length Shadow.value.right
let trace = [| projected; shadow_answer; Alias.answer (Alias.make 2) |]
