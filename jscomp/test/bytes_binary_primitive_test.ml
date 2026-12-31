external get32u : bytes -> int -> int32 = "%caml_bytes_get32u"
external get64u : bytes -> int -> int64 = "%caml_bytes_get64u"

let () =
  Mt.from_pair_suites __MODULE__
    Mt.[
      ( "unchecked 32-bit read at the last valid offset",
        fun () ->
          let b = Bytes.of_string "x\x98\xba\xdc\xfe" in
          Eq (get32u b 1, 0xfedcba98l) );
      ( "unchecked 64-bit read with both sign bits set",
        fun () ->
          let b = Bytes.of_string "x\x10\x32\x54\xf6\x98\xba\xdc\xfe" in
          Eq (get64u b 1, 0xfedcba98f6543210L) );
    ]
