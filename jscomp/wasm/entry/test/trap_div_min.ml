let zero () = 0
let observed = try 1 / zero () with _ -> 42
