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
      ( "64-bit write and byte swap at an unaligned offset",
        fun () ->
          let b = Bytes.make 10 'x' in
          Bytes.set_int64_be b 1 0xfedcba98f6543210L;
          Eq
            ( (Bytes.to_string b, Bytes.get_int64_le b 1),
              ("x\xfe\xdc\xba\x98\xf6\x54\x32\x10x", 0x103254f698badcfeL) ) );
      ( "fourth code unit crosses the 32-bit boundary",
        fun () ->
          let b = Bytes.of_string {js|abc\u0100\x00\x00\x00\x00|js} in
          Eq (Bytes.get_int64_le b 0, 0x1_00636261L) );
    ]
