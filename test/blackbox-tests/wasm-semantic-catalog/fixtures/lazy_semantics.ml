let evaluations = ref 0
let ordinary = lazy (evaluations := !evaluations + 1; 40 + 2)
let before = Lazy.force ordinary
let after = Lazy.force ordinary
let same_object = ordinary == ordinary

let forward_like = lazy (Lazy.force ordinary + 1)
let forward_value = Lazy.force forward_like

let rec reentrant = lazy (try Lazy.force reentrant with Lazy.Undefined -> 99)
let reentrant_value = Lazy.force reentrant

let trace = [| before; after; !evaluations; if same_object then 1 else 0; forward_value; reentrant_value |]
