external format_int : string -> int -> string = "caml_format_int"
external format_int64 : string -> int64 -> string = "caml_int64_format"

let octal x expected =
  (Int64.to_string x, fun () -> Mt.Eq (format_int64 "%Lo" x, expected))

let padding fmt expected =
  (fmt, fun () -> Mt.Eq (format_int fmt 123, expected))

let () =
  Mt.from_pair_suites __MODULE__
    [
      octal 0L "0";
      octal 0x3fff_ffffL "7777777777";
      octal 0x4000_0000L "10000000000";
      octal 0x1_0000_0001L "40000000001";
      octal Int64.min_int "1000000000000000000000";
      octal Int64.max_int "777777777777777777777";
      octal (-1L) "1777777777777777777777";
      ( "alternate octal with zero padding",
        fun () ->
          Mt.Eq (format_int64 "%#016Lo" 0x4000_0001L, "0000010000000001") );
      padding "%+08d" "+0000123";
      padding "%-8d" "123     ";
      padding "%8d" "     123";
      padding "%2d" "123";
      padding "%8.4d" "    0123";
      padding "%#08x" "0x00007b";
    ]
