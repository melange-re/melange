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

let caml_hash_mix_int = Caml_hash_primitive.caml_hash_mix_int
let caml_hash_final_mix = Caml_hash_primitive.caml_hash_final_mix
let caml_hash_mix_string = Caml_hash_primitive.caml_hash_mix_string

let is_date : (Obj.t -> bool[@u]) =
  [%raw {|function(x) { return x instanceof Date }|}]

let enqueue_fields : (Obj.t -> Obj.t array -> int -> int[@u]) =
  [%raw
    {|function(obj, queue, limit) {
  if (Array.isArray(obj)) return 0
  const keys = Object.keys(obj)
  const n = Math.min(keys.length, limit - queue.length)
  if (n <= 0) return keys.length

  // Already in key order, as for many fixed-layout records.
  let sorted = 1
  while (sorted < keys.length && keys[sorted - 1] < keys[sorted]) ++sorted
  if (sorted === keys.length) {
    for (let j = 0; j < n; ++j) queue.push(obj[keys[j]])
    return keys.length
  }

  // Keep indices of the n smallest keys, bounded by the traversal limit.
  const order = []
  for (let i = 0; i < keys.length; ++i) {
    let lo = 0, hi = order.length
    if (hi === n && keys[i] > keys[order[n - 1]]) continue
    while (lo < hi) {
      const mid = (lo + hi) >>> 1
      if (keys[order[mid]] < keys[i]) lo = mid + 1
      else hi = mid
    }
    for (let j = Math.min(i, n - 1); j > lo; --j) order[j] = order[j - 1]
    order[lo] = i
  }

  // Read selected properties once in enumeration order, then hash in key order.
  const last = keys[order[n - 1]]
  for (let i = 0; i < keys.length; ++i) {
    if (keys[i] <= last) keys[i] = obj[keys[i]]
  }
  for (let i = 0; i < n; ++i) queue.push(keys[order[i]])
  return keys.length
}|}]

module DataView = Typed_array.DataView

(* Share one scratch buffer, allocated on the first float hash. *)
let float_bits = ref Js.undefined

let mix_number hash x =
  let i = Caml_nativeint_extern.of_float x in
  if x = Caml_nativeint_extern.to_float i then
    (* This also gives both signed zeros the same hash. *)
    caml_hash_mix_int hash (i + i + 1)
  else if Caml_float_extern.isNaN x then
    (* Normalize all NaN payloads as in OCaml's caml_hash_mix_double. *)
    caml_hash_mix_int (caml_hash_mix_int hash 1) 0x7ff00000
  else (
    if float_bits.contents == Js.undefined then
      float_bits.contents <-
        Undefined.return (DataView.make (Typed_array.ArrayBuffer.make 8));
    let bits = Undefined.getUnsafe float_bits.contents in
    DataView.setFloat64 0 x bits;
    let hash = caml_hash_mix_int hash (DataView.getInt32 4 bits) in
    caml_hash_mix_int hash (DataView.getInt32 0 bits))

let caml_hash (count : int) (limit : int) (seed : int) (obj : Obj.t) : int =
  let hash = ref seed in
  match Js.typeof obj with
  | "number" -> caml_hash_final_mix (mix_number seed (Obj.magic obj))
  | "string" ->
      hash.contents <-
        caml_hash_mix_string hash.contents (Obj.magic obj : string);
      caml_hash_final_mix hash.contents
  | _ ->
      (* Keep visited entries so queue length counts every enqueued node. *)
      let limit = if limit < 0 || limit > 256 then 256 else limit in
      let queue = [| obj |] in
      let pos = ref 0 in
      let num = ref (count - 1) in
      while pos.contents < Caml_array_extern.length queue && num.contents > 0 do
        let obj = Caml_array_extern.unsafe_get queue pos.contents in
        pos.contents <- pos.contents + 1;
        match Js.typeof obj with
        | "number" ->
            hash.contents <- mix_number hash.contents (Obj.magic obj);
            num.contents <- num.contents - 1
        | "string" ->
            hash.contents <-
              caml_hash_mix_string hash.contents (Obj.magic obj : string);
            num.contents <- num.contents - 1
        | "boolean" ->
            let u =
              match (Obj.magic obj : bool) with false -> 0 | true -> 1
            in
            hash.contents <- caml_hash_mix_int hash.contents (u + u + 1);
            num.contents <- num.contents - 1
        | "undefined" | "symbol" | "function" -> ()
        | _ when obj == Obj.repr Js.null || (is_date obj [@u]) ->
            hash.contents <- caml_hash_mix_int hash.contents 0;
            num.contents <- num.contents - 1
        | _ ->
            let size = Obj.size obj in
            if size <> 0 then
              let obj_tag = Obj.tag obj in
              let tag = (size lsl 10) lor obj_tag in
              if obj_tag = 248 (* Obj.object_tag*) then
                hash.contents <-
                  caml_hash_mix_int hash.contents
                    (Obj.obj (Obj.field obj 1) : int)
              else (
                hash.contents <- caml_hash_mix_int hash.contents tag;
                let i = ref 0 in
                while
                  i.contents < size && i.contents <= num.contents
                  && Caml_array_extern.length queue < limit
                do
                  ignore (Array.push ~value:(Obj.field obj i.contents) queue);
                  i.contents <- i.contents + 1
                done)
            else
              let size = (enqueue_fields obj queue limit [@u]) in
              hash.contents <- caml_hash_mix_int hash.contents (size lsl 10)
      done;
      caml_hash_final_mix hash.contents

let caml_string_hash (seed : int) (s : string) : int =
  let h = caml_hash_mix_string seed s in
  let h = caml_hash_final_mix h in
  h land 0x3FFFFFFF
