(* Exercise the public API with deterministic random bits and no file I/O. *)
let with_bits : int -> (unit -> string) -> string =
  [%raw
    {|function (bits, create) {
      const state = require("melange/random.js").State;
      const savedBits = state.bits;
      const savedOpen = globalThis.caml_sys_open;
      const savedClose = globalThis.caml_sys_close;
      state.bits = () => bits;
      globalThis.caml_sys_open = () => 42;
      globalThis.caml_sys_close = () => {};
      try {
        return create();
      } finally {
        state.bits = savedBits;
        if (savedOpen === undefined) delete globalThis.caml_sys_open;
        else globalThis.caml_sys_open = savedOpen;
        if (savedClose === undefined) delete globalThis.caml_sys_close;
        else globalThis.caml_sys_close = savedClose;
      }
    }|}]

let check bits expected =
  let name =
    with_bits bits (fun () -> Filename.temp_file ~temp_dir:"dir" "pre" ".tmp")
  in
  Mt.Eq (Filename.concat "dir" expected, name)

let () =
  Mt.from_pair_suites __MODULE__
    [
      ("zero", fun () -> check 0 "pre000000.tmp");
      ("leading zeros", fun () -> check 0xabc "pre000abc.tmp");
      ("low 24 bits", fun () -> check 0x3fffffff "preffffff.tmp");
    ]
