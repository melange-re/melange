let read_shared () = Z_cmi_shared.shared.value
let add_via_closure left right = Z_cmi_shared.add left right
let same_box = Z_cmi_shared.shared
let update_box value = Z_cmi_shared.shared.value <- value
let imported_alias : Z_cmi_shared.function_alias = Z_cmi_shared.alias
