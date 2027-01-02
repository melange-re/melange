(* Backtrace slots are normally constructed by the runtime. *)
let known : bool -> bool -> int -> Printexc.Slot.t =
  [%raw
    {|function (is_raise, is_inline, end_lnum) {
      return {TAG: 0, is_raise, is_inline, defname: "M.f", filename: "m.ml",
              start_lnum: 2, end_lnum, start_char: 3, end_char: 7, end_offset: 7};
    }|}]

let unknown : bool -> Printexc.Slot.t =
  [%raw {|function (is_raise) { return {TAG: 1, is_raise}; }|}]

let check pos slot message =
  Mt.Eq (Some message, Printexc.Slot.format pos slot)

let () =
  Mt.from_pair_suites __MODULE__
    [
      ( "raise",
        fun () ->
          check 0 (known true false 2)
            {|Raised at M.f in file "m.ml", line 2, characters 3-7|} );
      ( "inline re-raise",
        fun () ->
          check 1 (known true true 5)
            {|Re-raised at M.f in file "m.ml" (inlined), lines 2-5, characters 3-7|} );
      ( "call",
        fun () ->
          check 1 (known false false 2)
            {|Called from M.f in file "m.ml", line 2, characters 3-7|} );
      ( "unknown",
        fun () ->
          check 0 (unknown false) "Raised by primitive operation at unknown location" );
      ( "compiler re-raise",
        fun () -> Mt.Eq (None, Printexc.Slot.format 1 (unknown true)) );
    ]
