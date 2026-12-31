let constants = [|
  0x428a2f98l; 0x71374491l; 0xb5c0fbcfl; 0xe9b5dba5l; 0x3956c25bl; 0x59f111f1l; 0x923f82a4l; 0xab1c5ed5l;
  0xd807aa98l; 0x12835b01l; 0x243185bel; 0x550c7dc3l; 0x72be5d74l; 0x80deb1fel; 0x9bdc06a7l; 0xc19bf174l;
  0xe49b69c1l; 0xefbe4786l; 0x0fc19dc6l; 0x240ca1ccl; 0x2de92c6fl; 0x4a7484aal; 0x5cb0a9dcl; 0x76f988dal;
  0x983e5152l; 0xa831c66dl; 0xb00327c8l; 0xbf597fc7l; 0xc6e00bf3l; 0xd5a79147l; 0x06ca6351l; 0x14292967l;
  0x27b70a85l; 0x2e1b2138l; 0x4d2c6dfcl; 0x53380d13l; 0x650a7354l; 0x766a0abbl; 0x81c2c92el; 0x92722c85l;
  0xa2bfe8a1l; 0xa81a664bl; 0xc24b8b70l; 0xc76c51a3l; 0xd192e819l; 0xd6990624l; 0xf40e3585l; 0x106aa070l;
  0x19a4c116l; 0x1e376c08l; 0x2748774cl; 0x34b0bcb5l; 0x391c0cb3l; 0x4ed8aa4al; 0x5b9cca4fl; 0x682e6ff3l;
  0x748f82eel; 0x78a5636fl; 0x84c87814l; 0x8cc70208l; 0x90befffal; 0xa4506cebl; 0xbef9a3f7l; 0xc67178f2l |]

let rotate value count =
  Int32.logor (Int32.shift_right_logical value count) (Int32.shift_left value (32 - count))

let u32 bytes offset =
  let byte index = Int32.of_int (Char.code (Bytes.get bytes index)) in
  let open Int32 in
  logor (shift_left (byte offset) 24)
    (logor (shift_left (byte (offset + 1)) 16)
       (logor (shift_left (byte (offset + 2)) 8) (byte (offset + 3))))

let hex message =
  let length = String.length message in
  let bit_length = Int64.mul (Int64.of_int length) 8L in
  let padded_length = ((length + 9 + 63) / 64) * 64 in
  let padded = Bytes.make padded_length '\000' in
  Bytes.blit_string message 0 padded 0 length;
  Bytes.set padded length '\x80';
  for index = 0 to 7 do
    Bytes.set padded (padded_length - 1 - index)
      (Char.chr (Int64.to_int (Int64.logand (Int64.shift_right_logical bit_length (index * 8)) 0xffL)))
  done;
  let state = [| 0x6a09e667l; 0xbb67ae85l; 0x3c6ef372l; 0xa54ff53al;
    0x510e527fl; 0x9b05688cl; 0x1f83d9abl; 0x5be0cd19l |]
  in
  let schedule = Array.make 64 0l in
  let open Int32 in
  for block = 0 to padded_length / 64 - 1 do
    let base = block * 64 in
    for index = 0 to 15 do schedule.(index) <- u32 padded (base + (index * 4)) done;
    for index = 16 to 63 do
      let previous = schedule.(index - 15) in
      let sigma0 = logxor (rotate previous 7) (logxor (rotate previous 18) (shift_right_logical previous 3)) in
      let previous = schedule.(index - 2) in
      let sigma1 = logxor (rotate previous 17) (logxor (rotate previous 19) (shift_right_logical previous 10)) in
      schedule.(index) <- add schedule.(index - 16) (add sigma0 (add schedule.(index - 7) sigma1))
    done;
    let a = ref state.(0) and b = ref state.(1) and c = ref state.(2) and d = ref state.(3) in
    let e = ref state.(4) and f = ref state.(5) and g = ref state.(6) and h = ref state.(7) in
    for index = 0 to 63 do
      let big1 = logxor (rotate !e 6) (logxor (rotate !e 11) (rotate !e 25)) in
      let choose = logxor (logand !e !f) (logand (lognot !e) !g) in
      let temp1 = List.fold_left add big1 [ !h; choose; constants.(index); schedule.(index) ] in
      let big0 = logxor (rotate !a 2) (logxor (rotate !a 13) (rotate !a 22)) in
      let majority = logxor (logand !a !b) (logxor (logand !a !c) (logand !b !c)) in
      let temp2 = add big0 majority in
      h := !g; g := !f; f := !e; e := add !d temp1;
      d := !c; c := !b; b := !a; a := add temp1 temp2
    done;
    state.(0) <- add state.(0) !a; state.(1) <- add state.(1) !b;
    state.(2) <- add state.(2) !c; state.(3) <- add state.(3) !d;
    state.(4) <- add state.(4) !e; state.(5) <- add state.(5) !f;
    state.(6) <- add state.(6) !g; state.(7) <- add state.(7) !h
  done;
  let output = Bytes.create 32 in
  Array.iteri (fun index word ->
    for byte = 0 to 3 do
      Bytes.set output ((index * 4) + byte)
        (Char.chr (Int32.to_int (Int32.logand (Int32.shift_right_logical word (24 - (byte * 8))) 0xffl)))
    done) state;
  let digits = "0123456789abcdef" in
  String.init 64 (fun index ->
    let code = Char.code (Bytes.get output (index / 2)) in
    if index mod 2 = 0 then digits.[code lsr 4] else digits.[code land 15])

let file ?(max_bytes = 16 * 1024 * 1024) path =
  if max_bytes <= 0 then invalid_arg "SHA-256 byte cap must be positive";
  let channel = open_in_bin path in
  Fun.protect ~finally:(fun () -> close_in_noerr channel) (fun () ->
    let length = in_channel_length channel in
    if length < 0 || length > max_bytes then invalid_arg (path ^ ": artifact exceeds SHA-256 byte cap");
    let contents = really_input_string channel length in
    if String.length contents <> length then invalid_arg (path ^ ": truncated artifact while hashing");
    hex contents)
