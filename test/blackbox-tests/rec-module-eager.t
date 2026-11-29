  $ . ./setup.sh
  $ cat > dune-project <<EOF
  > (lang dune 3.8)
  > (using melange 0.1)
  > EOF

  $ cat > dune <<EOF
  > (melange.emit
  >  (target out)
  >  (emit_stdlib false)
  >  (libraries melange.js))
  > EOF

  $ cat > x.ml <<EOF
  > module type Message = sig
  >   val f : unit -> unit
  > end
  > module rec X : sig
  >   val make : unit -> unit
  >   val serialize : unit -> string
  > end = struct
  >   let make x = x
  >   let serialize =
  >     let f =
  >       let (module Msg) = (module Y : Message) in
  >       Msg.f
  >     in
  >     fun () ->
  >       f ();
  >       "x"
  > end
  > and Y : sig
  >   val f : unit -> unit
  > end = struct
  >   let f = fun () -> ()
  > end
  > let () = X.make () |> X.serialize |> print_endline
  > EOF

  $ dune build @melange
  $ node _build/default/out/x.js
  x
