let observed : Owner_forge.owned = Owner_forge.value
let trace = [| Owner_forge.answer observed; Owner_forge.answer { left = 4; other = 5 } |]
