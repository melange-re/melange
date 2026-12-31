open Melange_compiler_libs

type value = private {
  shape : shape;
  stages : int list option;
}

and shape = private
  | Unknown
  | Non_function
  | Variable of int
  | Arrow of shape * shape
  | Tuple of shape list
  | List of shape
  | Array of shape list
  | Record of (string * shape) list

type type_description = private {
  parameters : string list;
  language_parameters : string list;
  result : string;
  representation : string;
  residuals : string list;
  shape : shape;
}

type t

exception Error of string

val analyze_program : Melange_wasm_capture.t -> t
val analyze : t -> Lambda.lambda -> unit
val representation : t -> string -> string
val language : t -> string -> type_description option
val value : t -> Ident.t -> value option

(* The target was statically validated for this exact Lambda application. *)
val application : t -> Lambda.lambda_apply -> value
val arrow_count : value -> int
val canonical : Cmi_format.cmi_infos -> Types.type_expr -> string
