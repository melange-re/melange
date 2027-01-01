module type Show = sig val show : int -> int end
module A = struct let show n = n + 1 end
module B = struct let show n = n + 2 end

module Twice (S : Show) = struct
  let show n = S.show (S.show n)
end

module AA = Twice(A)
module BB = Twice(B)

let choose flag =
  let module S = (val (if flag then (module A : Show) else (module B : Show)) : Show) in
  S.show 10

let coerced = (module A : Show)
let trace = [| AA.show 10; BB.show 10; choose true; choose false; (let module S = (val coerced) in S.show 41) |]
