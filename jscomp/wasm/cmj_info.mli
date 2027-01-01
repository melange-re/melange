type decoder = source:string -> body:string -> string array

exception Error of string

(** Check the real binary CMJ framing, then use the supplied backend decoder.
    No JSON text, source names, or duplicated Marshal record layout is trusted. *)
val read_file : decode:decoder -> string -> string array
val of_string : decode:decoder -> source:string -> string -> string array
