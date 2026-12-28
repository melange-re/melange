(* Melange leaves caml_gc_stat to the host. Supply counters with different
   widths and capture the text written to the output channel. *)
let capture : (out_channel -> unit) -> string =
  [%raw
    {|function (print) {
      const saved = globalThis.caml_gc_stat;
      globalThis.caml_gc_stat = () => ({
        minor_collections: 3, major_collections: 2, compactions: 1,
        forced_major_collections: 0, minor_words: 1234.6,
        promoted_words: 1.4, major_words: 12345, top_heap_words: 1000,
        heap_words: 987, live_words: 12, free_words: 975, largest_free: 64,
        fragments: 0, live_blocks: 1, free_blocks: 2, heap_chunks: 3
      });
      try {
        let text = "";
        print({buffer: "", output: (_, s) => {text += s}});
        return text;
      } finally {
        if (saved === undefined) delete globalThis.caml_gc_stat;
        else globalThis.caml_gc_stat = saved;
      }
    }|}]

let expected =
  {|minor_collections:      3
major_collections:      2
compactions:            1
forced_major_collections: 0

minor_words:    1235
promoted_words:    1
major_words:    12345

top_heap_words: 1000
heap_words:      987
live_words:       12
free_words:      975
largest_free:     64
fragments:         0

live_blocks: 1
free_blocks: 2
heap_chunks: 3
|}

let () =
  Mt.from_pair_suites __MODULE__
    [ ("rounding and alignment", fun () -> Mt.Eq (expected, capture Gc.print_stat)) ]
