When zero is on the left, reverse the comparison without swapping its
operands. Floats and generic values still need compare's ordering of NaN.

  $ . ./setup.sh
  $ cat > reversed.ml << EOF
  > let before (x : bool) y = 0 > compare x y
  > let same (x : bool) y = 0 = compare x y
  > let at_least (x : int) y = 0 <= compare x y
  > let different (x : int) y = 0 <> compare x y
  > let ordered x y = 0 >= compare (x () : int) (y ())
  > let floats (x : float) y = 0 > compare x y
  > let generic x y = 0 > compare x y
  > EOF
  $ melc -o reversed.js reversed.ml
  $ grep 'return' reversed.js
    return 0 > Caml.caml_bool_compare(x, y);
    return 0 === Caml.caml_bool_compare(x, y);
    return 0 <= Caml.caml_int_compare(x, y);
    return 0 !== Caml.caml_int_compare(x, y);
    return 0 >= Caml.caml_int_compare(Curry._1(x, undefined), Curry._1(y, undefined));
    return 0 > Caml.caml_float_compare(x, y);
    return 0 > Caml_obj.caml_compare(x, y);
