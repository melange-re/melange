(***********************************************************************)
(*                                                                     *)
(*                                OCaml                                *)
(*                                                                     *)
(*            Xavier Leroy, projet Cristal, INRIA Rocquencourt         *)
(*                                                                     *)
(*  Copyright 1996 Institut National de Recherche en Informatique et   *)
(*  en Automatique.  All rights reserved.  This file is distributed    *)
(*  under the terms of the Q Public License version 1.0.               *)
(*                                                                     *)
(***********************************************************************)

open Import
open Format
open Asttypes

let rec struct_const ppf (cst : Lam.Constant.t) =
  match cst with
  | Const_js_true -> fprintf ppf "#true"
  | Const_js_false -> fprintf ppf "#false"
  | Const_js_null -> fprintf ppf "#null"
  | Const_module_alias -> fprintf ppf "#alias"
  | Const_js_undefined { is_unit } -> fprintf ppf "#undefined(unit=%B)" is_unit
  | Const_int { i; _ } -> fprintf ppf "%ld" i
  | Const_char c -> fprintf ppf "%C" c
  | Const_string { s; _ } -> fprintf ppf "%S" s
  | Const_float f -> fprintf ppf "%s" f
  | Const_int64 n -> fprintf ppf "%LiL" n
  | Const_pointer name -> fprintf ppf "`%s" name
  | Const_some n -> fprintf ppf "[some-c]%a" struct_const n
  | Const_block (tag, _, []) -> fprintf ppf "[%i]" tag
  | Const_block (tag, _, sc1 :: scl) ->
      let sconsts ppf scl =
        List.iter ~f:(fun sc -> fprintf ppf "@ %a" struct_const sc) scl
      in
      fprintf ppf "@[<1>[%i:@ @[%a%a@]]@]" tag struct_const sc1 sconsts scl
  | Const_float_array [] -> fprintf ppf "[| |]"
  | Const_float_array (f1 :: fl) ->
      let floats ppf fl = List.iter ~f:(fun f -> fprintf ppf "@ %s" f) fl in
      fprintf ppf "@[<1>[|@[%s%a@]|]@]" f1 floats fl

let record_rep ppf (r : Lam_primitive.Record_representation.t) =
  match r with
  | Record_object -> fprintf ppf "object"
  | Record_regular -> fprintf ppf "regular"
  | Record_inlined { tag = i; _ } -> fprintf ppf "inlined %d" i
  | Record_extension -> fprintf ppf "ext"

(* let string_of_loc_kind (loc : Lambda.loc_kind) =
   match loc with
   | Loc_FILE -> "loc_FILE"
   | Loc_LINE -> "loc_LINE"
   | Loc_MODULE -> "loc_MODULE"
   | Loc_POS -> "loc_POS"
   | Loc_LOC -> "loc_LOC" *)

let primitive ppf (prim : Lam_primitive.t) =
  match prim with
  (* | Pcreate_exception s -> fprintf ppf "[exn-create]%S" s  *)
  | Pcreate_extension s -> fprintf ppf "[ext-create]%S" s
  | Pwrap_exn -> fprintf ppf "#exn"
  | Pcaml_obj_length -> fprintf ppf "#obj_length"
  | Pinit_mod -> fprintf ppf "init_mod!"
  | Pupdate_mod -> fprintf ppf "update_mod!"
  | Pbytes_to_string -> fprintf ppf "bytes_to_string"
  | Pbytes_of_string -> fprintf ppf "bytes_of_string"
  | Pjs_apply -> fprintf ppf "#apply"
  | Pjs_runtime_apply -> fprintf ppf "#runtime_apply"
  | Pjs_unsafe_downgrade { name; setter; _ } ->
      if setter then fprintf ppf "##%s#=" name else fprintf ppf "##%s" name
  | Pjs_function_length -> fprintf ppf "#function_length"
  | Pjs_curry (`Direct arity) -> fprintf ppf "#curry_direct%i" arity
  | Pjs_curry (`Stage (first, supplied)) ->
      fprintf ppf "#curry_stage%i_%i" first supplied
  | Pjs_curry (`Apply arity) -> fprintf ppf "#curry_%i" arity
  | Pvoid_run -> fprintf ppf "#run"
  | Pfull_apply -> fprintf ppf "#full_apply"
  | Pjs_fn_make i -> fprintf ppf "js_fn_make_%i" i
  | Pjs_fn_method -> fprintf ppf "js_fn_method"
  | Pdebugger -> fprintf ppf "debugger"
  | Praw_js_code _ -> fprintf ppf "[raw]"
  | Pjs_typeof -> fprintf ppf "[typeof]"
  | Pnull_to_opt -> fprintf ppf "[null->opt]"
  | Pundefined_to_opt -> fprintf ppf "[undefined->opt]"
  | Pnull_undefined_to_opt -> fprintf ppf "[null/undefined->opt]"
  | Pis_null -> fprintf ppf "[?null]"
  | Pis_not_none -> fprintf ppf "[?is-not-none]"
  | Psome -> fprintf ppf "[some]"
  | Psome_not_nest -> fprintf ppf "[some-not-nest]"
  | Pval_from_option -> fprintf ppf "[?unbox]"
  | Pval_from_option_not_nest -> fprintf ppf "[?unbox-not-nest]"
  | Pis_undefined -> fprintf ppf "[?undefined]"
  | Pis_null_undefined -> fprintf ppf "[?null?undefined]"
  | Pimport -> fprintf ppf "[import]"
  (* | Psetglobal id -> fprintf ppf "setglobal %a" Ident.print id *)
  | Pmakeblock (tag, _, Immutable) -> fprintf ppf "makeblock %i" tag
  | Pmakeblock (tag, _, Mutable) -> fprintf ppf "makemutable %i" tag
  | Pfield (n, field_info) -> (
      match Lam_compat.Field_dbg_info.to_string field_info with
      | None -> fprintf ppf "field %i" n
      | Some s -> fprintf ppf "field %s/%i" s n)
  | Pfield_computed -> fprintf ppf "field_computed"
  | Psetfield_computed -> fprintf ppf "setfield_computed"
  | Psetfield (n, _) ->
      let instr = "setfield " in
      fprintf ppf "%s%i" instr n
  | Pduprecord rep -> fprintf ppf "duprecord %a" record_rep rep
  | Plazyforce -> fprintf ppf "force"
  | Pccall p -> fprintf ppf "%s" p.prim_name
  | Pjs_call { prim_name; _ } -> fprintf ppf "%s[js]" prim_name
  | Pjs_object_create _ -> fprintf ppf "[js.obj]"
  | Praise -> fprintf ppf "raise"
  | Psequand -> fprintf ppf "&&"
  | Psequor -> fprintf ppf "||"
  | Pnot -> fprintf ppf "not"
  | Pnegint -> fprintf ppf "~"
  | Paddint -> fprintf ppf "+"
  | Pstringadd -> fprintf ppf "+*"
  | Psubint -> fprintf ppf "-"
  | Pmulint -> fprintf ppf "*"
  | Pdivint -> fprintf ppf "/"
  | Pmodint -> fprintf ppf "mod"
  | Pandint -> fprintf ppf "and"
  | Porint -> fprintf ppf "or"
  | Pxorint -> fprintf ppf "xor"
  | Plslint -> fprintf ppf "lsl"
  | Plsrint -> fprintf ppf "lsr"
  | Pasrint -> fprintf ppf "asr"
  | Pintcomp Ceq -> fprintf ppf "==[int]"
  | Pintcomp Cne -> fprintf ppf "!=[int]"
  | Pintcomp Clt -> fprintf ppf "<"
  | Pintcomp Cle -> fprintf ppf "<="
  | Pintcomp Cgt -> fprintf ppf ">"
  | Pintcomp Cge -> fprintf ppf ">="
  | Poffsetint n -> fprintf ppf "%i+" n
  | Poffsetref n -> fprintf ppf "+:=%i" n
  | Pintoffloat -> fprintf ppf "int_of_float"
  | Pfloatofint -> fprintf ppf "float_of_int"
  | Pnegfloat -> fprintf ppf "~."
  (* | Pabsfloat -> fprintf ppf "abs." *)
  | Paddfloat -> fprintf ppf "+."
  | Psubfloat -> fprintf ppf "-."
  | Pmulfloat -> fprintf ppf "*."
  | Pdivfloat -> fprintf ppf "/."
  | Pfloatcomp CFeq -> fprintf ppf "==."
  | Pfloatcomp CFneq -> fprintf ppf "!=."
  | Pfloatcomp CFlt -> fprintf ppf "<."
  | Pfloatcomp CFle -> fprintf ppf "<=."
  | Pfloatcomp CFgt -> fprintf ppf ">."
  | Pfloatcomp CFge -> fprintf ppf ">=."
  | Pfloatcomp CFnlt -> fprintf ppf "(! <.)"
  | Pfloatcomp CFngt -> fprintf ppf "(! >.)"
  | Pfloatcomp CFnle -> fprintf ppf "(! <=)"
  | Pfloatcomp CFnge -> fprintf ppf "(! >=)"
  | Pjscomp Ceq -> fprintf ppf "#=="
  | Pjscomp Cne -> fprintf ppf "#!="
  | Pjscomp Clt -> fprintf ppf "#<"
  | Pjscomp Cle -> fprintf ppf "#<="
  | Pjscomp Cgt -> fprintf ppf "#>"
  | Pjscomp Cge -> fprintf ppf "#>="
  | Pstringlength -> fprintf ppf "string.length"
  | Pstringrefu -> fprintf ppf "string.unsafe_get"
  | Pstringrefs -> fprintf ppf "string.get"
  | Pbyteslength -> fprintf ppf "bytes.length"
  | Pbytesrefu -> fprintf ppf "bytes.unsafe_get"
  | Pbytessetu -> fprintf ppf "bytes.unsafe_set"
  | Pbytesrefs -> fprintf ppf "bytes.get"
  | Pbytessets -> fprintf ppf "bytes.set"
  | Pstring_load_16 b -> fprintf ppf "string.get16%s" (if b then "u" else "")
  | Pstring_load_32 b -> fprintf ppf "string.get32%s" (if b then "u" else "")
  | Pstring_load_64 b -> fprintf ppf "string.get64%s" (if b then "u" else "")
  | Pbytes_load_16 b -> fprintf ppf "bytes.get16%s" (if b then "u" else "")
  | Pbytes_load_32 b -> fprintf ppf "bytes.get32%s" (if b then "u" else "")
  | Pbytes_load_64 b -> fprintf ppf "bytes.get64%s" (if b then "u" else "")
  | Pbytes_set_16 b -> fprintf ppf "bytes.set16%s" (if b then "u" else "")
  | Pbytes_set_32 b -> fprintf ppf "bytes.set32%s" (if b then "u" else "")
  | Pbytes_set_64 b -> fprintf ppf "bytes.set64%s" (if b then "u" else "")
  | Parraylength -> fprintf ppf "array.length"
  | Pmakearray -> fprintf ppf "makearray"
  | Parrayrefu -> fprintf ppf "array.unsafe_get"
  | Parraysetu -> fprintf ppf "array.unsafe_set"
  | Parrayrefs -> fprintf ppf "array.get"
  | Parraysets -> fprintf ppf "array.set"
  | Pctconst c ->
      let const_name =
        match c with
        | Big_endian -> "big_endian"
        | Ostype_unix -> "ostype_unix"
        | Ostype_win32 -> "ostype_win32"
        | Ostype -> "ostype"
        | Backend_type -> "backend_type"
        | Standard_library_default -> "standard_library_default"
      in
      fprintf ppf "sys.constant_%s" const_name
  | Pbswap16 -> fprintf ppf "bswap16"
  | Pbbswap Pnativeint -> fprintf ppf "bswap_nativeint"
  | Pbbswap Pint32 -> fprintf ppf "bswap32"
  | Pbbswap Pint64 -> fprintf ppf "bswap64"
  | Popaque -> fprintf ppf "opaque"
  | Pisint -> fprintf ppf "isint"
  | Pis_poly_var_const -> fprintf ppf "#is_poly_var_const"
  | Pisout i -> fprintf ppf "isout %d" i
  | Pint64ofint -> fprintf ppf "of_int"
  | Pintofint64 -> fprintf ppf "to_int"
  | Pnegint64 -> fprintf ppf "neg64"
  | Paddint64 -> fprintf ppf "add64"
  | Psubint64 -> fprintf ppf "sub64"
  | Pmulint64 -> fprintf ppf "mul64"
  | Pdivint64 -> fprintf ppf "div64"
  | Pmodint64 -> fprintf ppf "mod64"
  | Pandint64 -> fprintf ppf "and64"
  | Porint64 -> fprintf ppf "or64"
  | Pxorint64 -> fprintf ppf "xor64"
  | Plslint64 -> fprintf ppf "lsl64"
  | Plsrint64 -> fprintf ppf "lsr64"
  | Pasrint64 -> fprintf ppf "asr64"
  | Pint64comp Ceq -> fprintf ppf "=="
  | Pint64comp Cne -> fprintf ppf "!="
  | Pint64comp Clt -> fprintf ppf "<"
  | Pint64comp Cgt -> fprintf ppf ">"
  | Pint64comp Cle -> fprintf ppf "<="
  | Pint64comp Cge -> fprintf ppf ">="

type print_kind = Alias | Strict | StrictOpt | Recursive

let kind = function
  | Alias -> "a"
  | Strict -> ""
  | StrictOpt -> "o"
  | Recursive -> "r"

let to_print_kind (k : Lam_compat.let_kind) : print_kind =
  match k with Alias -> Alias | Strict -> Strict | StrictOpt -> StrictOpt

(* type left_var =
   {
     kind : print_kind ;
     id : Ident.t
   } *)

(* type left =
   | Id of left_var *)
(* | Nop *)

let flatten : Lam.t -> (print_kind * Ident.t * Lam.t) list * Lam.t =
  let rec aux (acc : (print_kind * Ident.t * Lam.t) list) (lam : Lam.t) =
    match lam with
    | Llet (str3, id3, arg3, body3) ->
        aux ((to_print_kind str3, id3, arg3) :: acc) body3
    | Lletrec (bind_args, body) ->
        aux
          (List.map ~f:(fun (id, l) -> (Recursive, id, l)) bind_args @ acc)
          body
    | e -> (acc, e)
  in
  function
  | Llet (str, id, arg, body) -> aux [ (to_print_kind str, id, arg) ] body
  | Lmutlet (id, arg, body) -> aux [ (to_print_kind Strict, id, arg) ] body
  | Lletrec (bind_args, body) ->
      aux (List.map ~f:(fun (id, l) -> (Recursive, id, l)) bind_args) body
  | _ -> assert false

(* let get_string ((id : Ident.t), (pos : int)) (env : Env.t) : string =
   match  Env.find_module (Pident id) env with
   | {md_type = Mty_signature signature  ; _ } ->
     (* Env.prefix_idents, could be cached  *)
     let serializable_sigs =
       Ext_list.filter (fun x ->
           match x with
           | Sig_typext _
           | Sig_module _
           | Sig_class _ -> true
           | Sig_value(_, {val_kind = Val_prim _}) -> false
           | Sig_value _ -> true
           | _ -> false
         ) signature  in
     (begin match Ext_list.nth_opt  serializable_sigs  pos  with
        | Some (Sig_value (i,_)
        | Sig_module (i,_,_)
        | Sig_typext (i,_,_)
        | Sig_modtype(i,_)
        | Sig_class (i,_,_)
        | Sig_class_type(i,_,_)
        | Sig_type(i,_,_)) -> i
        | None -> assert false
      end).name
   | _ -> assert false
*)

let lambda ppf v =
  let rec lam ppf (l : Lam.t) =
    match l with
    | Lvar id -> Ident.print ppf id
    | Lmutvar id -> fprintf ppf "*%a" Ident.print id
    | Lglobal_module { id; dynamic_import } ->
        fprintf ppf "%sglobal %a"
          (if dynamic_import then "dynamic " else "")
          Ident.print id
    | Lconst cst -> struct_const ppf cst
    | Lapply { ap_func; ap_args; ap_info = { ap_inlined; _ } } ->
        let lams ppf args =
          List.iter ~f:(fun l -> fprintf ppf "@ %a" lam l) args
        in
        fprintf ppf "@[<2>(apply%s@ %a%a)@]"
          (match ap_inlined with Always_inline -> "%inlned" | _ -> "")
          lam ap_func lams ap_args
    | Lfunction { params; body; _ } ->
        let pr_params ppf params =
          List.iter
            ~f:(fun param -> fprintf ppf "@ %a" Ident.print param)
            params
          (* | Tupled -> *)
          (*     fprintf ppf " ("; *)
          (*     let first = ref true in *)
          (*     List.iter *)
          (*       (fun param -> *)
          (*         if !first then first := false else fprintf ppf ",@ "; *)
          (*         Ident.print ppf param) *)
          (*       params; *)
          (*     fprintf ppf ")"  *)
        in
        fprintf ppf "@[<2>(function%a@ %a)@]" pr_params params lam body
    | (Llet _ | Lmutlet _ | Lletrec _) as x ->
        let args, body = flatten x in
        let bindings ppf id_arg_list =
          let spc = ref false in
          List.iter
            ~f:(fun (k, id, l) ->
              if !spc then fprintf ppf "@ " else spc := true;
              fprintf ppf "@[<2>%a =%s@ %a@]" Ident.print id (kind k) lam l)
            id_arg_list
        in
        fprintf ppf "@[<2>(let@ (@[<hv 1>%a@]" bindings (List.rev args);
        fprintf ppf ")@ %a)@]" lam body
    | Lprim
        {
          primitive = Pfield (n, Fld_module { name = s });
          args = [ Lglobal_module { id; dynamic_import } ];
          _;
        } ->
        fprintf ppf "%s%s.%s/%d"
          (if dynamic_import then "dynamic " else "")
          (Ident.name id) s n
    | Lprim { primitive = prim; args = largs; _ } ->
        let lams ppf largs =
          List.iter ~f:(fun l -> fprintf ppf "@ %a" lam l) largs
        in
        fprintf ppf "@[<2>(%a%a)@]" primitive prim lams largs
    | Lswitch (larg, sw) ->
        let switch ppf (sw : Lam.lambda_switch) =
          let spc = ref false in
          List.iter
            ~f:(fun (n, l) ->
              if !spc then fprintf ppf "@ " else spc := true;
              fprintf ppf "@[<hv 1>case int %i %S:@ %a@]" n
                (match sw.sw_names with
                | None -> ""
                | Some x -> x.consts.(n).name)
                lam l)
            sw.sw_consts;
          List.iter
            ~f:(fun (n, l) ->
              if !spc then fprintf ppf "@ " else spc := true;
              fprintf ppf "@[<hv 1>case tag %i %S:@ %a@]" n
                (match sw.sw_names with
                | None -> ""
                | Some x -> x.blocks.(n).cstr_name.name)
                lam l)
            sw.sw_blocks;
          match sw.sw_failaction with
          | None -> ()
          | Some l ->
              if !spc then fprintf ppf "@ " else spc := true;
              fprintf ppf "@[<hv 1>default:@ %a@]" lam l
        in
        fprintf ppf "@[<1>(%s %a@ @[<v 0>%a@])@]"
          (match sw.sw_failaction with None -> "switch*" | _ -> "switch")
          lam larg switch sw
    | Lstringswitch (arg, cases, default) ->
        let switch ppf cases =
          let spc = ref false in
          List.iter
            ~f:(fun (s, l) ->
              if !spc then fprintf ppf "@ " else spc := true;
              fprintf ppf "@[<hv 1>case \"%s\":@ %a@]" (String.escaped s) lam l)
            cases;
          match default with
          | Some default ->
              if !spc then fprintf ppf "@ " else spc := true;
              fprintf ppf "@[<hv 1>default:@ %a@]" lam default
          | None -> ()
        in
        fprintf ppf "@[<1>(stringswitch %a@ @[<v 0>%a@])@]" lam arg switch cases
    | Lstaticraise (i, ls) ->
        let lams ppf largs =
          List.iter ~f:(fun l -> fprintf ppf "@ %a" lam l) largs
        in
        fprintf ppf "@[<2>(exit@ %d%a)@]" i lams ls
    | Lstaticcatch (lbody, (i, vars), lhandler) ->
        fprintf ppf "@[<2>(catch@ %a@;<1 -1>with (%d%a)@ %a)@]" lam lbody i
          (fun ppf vars ->
            match vars with
            | [] -> ()
            | _ -> List.iter ~f:(fun x -> fprintf ppf " %a" Ident.print x) vars)
          vars lam lhandler
    | Ltrywith (lbody, param, lhandler) ->
        fprintf ppf "@[<2>(try@ %a@;<1 -1>with %a@ %a)@]" lam lbody Ident.print
          param lam lhandler
    | Lifthenelse (lcond, lif, lelse) ->
        fprintf ppf "@[<2>(if@ %a@ %a@ %a)@]" lam lcond lam lif lam lelse
    | Lsequence (l1, l2) ->
        fprintf ppf "@[<2>(seq@ %a@ %a)@]" lam l1 sequence l2
    | Lwhile (lcond, lbody) ->
        fprintf ppf "@[<2>(while@ %a@ %a)@]" lam lcond lam lbody
    | Lfor (param, lo, hi, dir, body) ->
        fprintf ppf "@[<2>(for %a@ %a@ %s@ %a@ %a)@]" Ident.print param lam lo
          (match dir with Upto -> "to" | Downto -> "downto")
          lam hi lam body
    | Lassign (id, expr) ->
        fprintf ppf "@[<2>(assign@ %a@ %a)@]" Ident.print id lam expr
    | Lsend (k, met, obj, largs, _) ->
        let args ppf largs =
          List.iter ~f:(fun l -> fprintf ppf "@ %a" lam l) largs
        in
        let kind =
          match k with
          | Self -> "self"
          | Cached -> "cache"
          | Public (Some x) -> x
          | Public None -> ""
        in
        fprintf ppf "@[<2>(send%s@ %a@ %a%a)@]" kind lam obj lam met args largs
    | Lifused (id, expr) ->
        fprintf ppf "@[<2>(ifused@ %a@ %a)@]" Ident.print id lam expr
  and sequence ppf = function
    | Lsequence (l1, l2) -> fprintf ppf "%a@ %a" sequence l1 sequence l2
    | l -> lam ppf l
  in
  lam ppf v

(* let structured_constant = struct_const *)

(* let rec flatten_seq acc (lam : Lam.t) =
   match lam with
   | Lsequence(l1,l2) ->
     flatten_seq (flatten_seq acc l1) l2
   | x -> x :: acc *)

(* exception Not_a_module *)

(* let rec flat (acc : (left * Lam.t) list ) (lam : Lam.t) =
   match lam with
   | Llet (str,id,arg,body) ->
     flat ( (Id {kind = to_print_kind str;  id}, arg) :: acc) body
   | Lletrec (bind_args, body) ->
     flat
       (Ext_list.map_append bind_args acc
         (fun (id, arg ) -> (Id {kind = Recursive;  id}, arg)) )
       body
   | Lsequence (l,r) ->
     flat (flat acc l) r
   | x -> (Nop, x) :: acc *)

(* let lambda_as_module env  ppf (lam : Lam.t) =
   try
     (* match lam with *)
     (* | Lprim {primitive = Psetglobal id ; args =  [biglambda]; _} *)
     (* might be wrong in toplevel *)
     (* -> *)

     begin match flat [] lam  with
       | (Nop, Lprim {primitive = Pmakeblock (_, _, _); args =  toplevels; _})
         :: rest ->
         (* let spc = ref false in *)
         List.iter
           (fun (left, l) ->
              match left with
              | Id { kind = k; id } ->
                fprintf ppf "@[<2>%a =%s@ %a@]@." Ident.print id (kind k) lambda l
              | Nop ->

                fprintf ppf "@[<2>%a@]@."  lambda l
           )

         @@ List.rev rest


       | _ -> raise Not_a_module
     end
   (* | _ -> raise Not_a_module *)
   with _ ->
     lambda ppf lam;
     fprintf ppf "; lambda-failure" *)

let serialize (filename : string) (lam : Lam.t) : (unit, exn) result =
  let buf = Buffer.create 65536 in
  let fmt = Format.formatter_of_buffer buf in
  Format.pp_set_margin fmt 10000;
  (* lambda_as_module env fmt lambda; *)
  lambda fmt lam;
  Format.pp_print_flush fmt ();
  Io.write_file filename (Buffer.contents buf)
