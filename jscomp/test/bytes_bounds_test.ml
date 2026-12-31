let rejects f =
  match f () with
  | () -> false
  | exception Invalid_argument msg -> msg = "index out of bounds"

let check width get set =
  let b = Bytes.make (width + 1) '\x00' in
  (* The last complete word fits at offset 1. *)
  set b 1;
  ignore (get b 1);
  let before = Bytes.to_string b in
  List.for_all
    (fun i ->
      rejects (fun () -> ignore (get b i))
      && rejects (fun () -> set b i))
    [ min_int; -1; 2; max_int - 1; max_int ]
  && Bytes.to_string b = before
  && rejects (fun () -> ignore (get Bytes.empty 0))
  && rejects (fun () -> set Bytes.empty 0)

let () =
  Mt.from_pair_suites __MODULE__
    Mt.[
      ( "16-bit bounds",
        fun () ->
          Ok (check 2 Bytes.get_uint16_ne (fun b i -> Bytes.set_int16_ne b i 1)) );
      ( "32-bit bounds",
        fun () ->
          Ok (check 4 Bytes.get_int32_ne (fun b i -> Bytes.set_int32_ne b i 1l)) );
      ( "64-bit bounds",
        fun () ->
          Ok (check 8 Bytes.get_int64_ne (fun b i -> Bytes.set_int64_ne b i 1L)) );
    ]
