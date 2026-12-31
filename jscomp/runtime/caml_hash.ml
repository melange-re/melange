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

let caml_hash (count : int) (limit : int) (seed : int) (obj : Obj.t) : int =
  let hash = ref seed in
  match Js.typeof obj with
  | "number" ->
      let u = Caml_nativeint_extern.of_float (Obj.magic obj) in
      hash.contents <- caml_hash_mix_int hash.contents (u + u + 1);
      caml_hash_final_mix hash.contents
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
            let u = Caml_nativeint_extern.of_float (Obj.magic obj) in
            hash.contents <- caml_hash_mix_int hash.contents (u + u + 1);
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
        | _ when obj == Obj.repr Js.null ->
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
              let size : int =
                ([%raw
                   {|function(obj,queue,limit){
            var size = 0
            for(var k in obj){
              if (queue.length < limit) queue.push(obj[k])
              ++size
            }
            return size
          }|}]
                   obj queue limit [@u])
              in
              hash.contents <- caml_hash_mix_int hash.contents (size lsl 10)
      done;
      caml_hash_final_mix hash.contents

let caml_string_hash (seed : int) (s : string) : int =
  let h = caml_hash_mix_string seed s in
  let h = caml_hash_final_mix h in
  h land 0x3FFFFFFF
