open Melange_compiler_libs
module Shape = Wasm_shape.Shape

type value = Shape.value = {
  shape : shape;
  stages : int list option;
  nested : nesting option;
}

and nesting = Shape.nesting =
  | Result of value
  | Fields of value list

and shape = Shape.t =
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

val analyze_program :
  ?artifact_directory:string ->
  cmjs:Wasm_shape.Cmj_info.decoder ->
  Melange_wasm_capture.t -> unit -> t
val analyze : t -> Lambda.lambda -> unit
val representation : t -> string -> string
val language : t -> string -> type_description option
val value : t -> Ident.t -> value option

(* The target was statically validated for this exact Lambda application. *)
val application : t -> Lambda.lambda_apply -> value
val arrow_count : value -> int
val canonical : Cmi_format.cmi_infos -> Types.type_expr -> string
val export_shape : t -> string -> Shape.value
