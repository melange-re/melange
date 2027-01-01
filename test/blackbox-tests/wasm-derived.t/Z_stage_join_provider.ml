let add_three x y z = x + y + z
let via_first x = add_three (10 + x)
let nested_step x = fun y -> add_three (20 + x) y
let nonmonotonic x y = fun z -> x + y + z

(* Both branches have the same flattened CMI type, but their complete source
   stage lists differ: [3] versus [1; 2].  The alternative pair agrees on its
   first stage and still differs at the next stage: [1; 2] versus [1; 1]. *)
let choose_initial flag = if flag then add_three else via_first
let choose_residual flag = if flag then via_first else nested_step

(* These public arrows are selected branch-local values, not newly generated
   wrappers.  Consumers must dynamically inspect the actual callee remaining
   arity instead of inheriting either sibling's staging. *)
let initial_choice = choose_initial false
let residual_choice = choose_residual false
