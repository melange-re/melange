(* Copyright (C) 2015-2016 Bloomberg Finance L.P.
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Lesser General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * In addition to the permissions granted to you by the LGPL, you may combine
 * or link a "work that uses the Library" with a publicly distributed version
 * of this file to produce a combined library or application, then distribute
 * that combined work under the terms of your choosing, with no requirement
 * to comply with the obligations normally placed on you by section 4 of the
 * LGPL version 3 (or the corresponding section of a later version of the LGPL
 * should you choose to use a later version).
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 59 Temple Place - Suite 330, Boston, MA 02111-1307, USA. *)

external _NaN : float = "NaN"
external isNaN : float -> bool = "isNaN"
external isFinite : float -> bool = "isFinite"

external toExponentialWithPrecision : float -> digits:int -> string
  = "toExponential"
[@@mel.send]

external toFixed : float -> string = "toFixed" [@@mel.send]

external toFixedWithPrecision : float -> digits:int -> string = "toFixed"
[@@mel.send]

external fromString : string -> float = "Number"

type buffer
type view

external make_buffer : int -> buffer = "ArrayBuffer" [@@mel.new]
external make_view : buffer -> view = "DataView" [@@mel.new]
external setInt32 : view -> int -> int -> unit = "setInt32" [@@mel.send]
external getInt32 : view -> int -> int = "getInt32" [@@mel.send]
external setFloat32 : view -> int -> float -> unit = "setFloat32" [@@mel.send]
external getFloat32 : view -> int -> float = "getFloat32" [@@mel.send]
external setFloat64 : view -> int -> float -> unit = "setFloat64" [@@mel.send]
external getFloat64 : view -> int -> float = "getFloat64" [@@mel.send]

(* Each conversion writes and reads the same bytes without calling user code.
   Allocate the view on first use so the module stays pure. *)
let%private scratch = ref Caml_undefined_extern.empty

let bit_view () =
  match Caml_undefined_extern.toOption scratch.contents with
  | Some v -> v
  | None ->
      let v = make_view (make_buffer 8) in
      scratch.contents <- Caml_undefined_extern.return v;
      v
