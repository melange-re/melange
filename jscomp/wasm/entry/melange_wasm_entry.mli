(** Configuration and emitter for the private, disabled-by-default experiment. *)
val configure : string option -> unit
val enabled : unit -> bool

val emit :
  compiler_revision:string ->
  cmjs:Wasm_shape.Cmj_info.decoder ->
  Melange_wasm_capture.t ->
  unit
(** Lower a live capture through its typed API and write only validated Wasm and
    deterministic CMW bytes. All failures are reported with source/module data. *)
