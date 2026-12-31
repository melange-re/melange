open Melange_compiler_libs

module Cmi_type : module type of Cmi_type

module Unit_info = Melange_wasm_unit_info

type error = { location : Location.t; message : string }

(** A deterministic core-Wasm binary and its strict private unit manifest. *)
val lower : Melange_wasm_capture.t -> (string * Melange_wasm_unit_info.t, error) result
