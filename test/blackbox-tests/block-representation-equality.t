Only X and Z share a representation. The Y arm must keep its own fields,
constructor tag and remapped payload, even when the fields are variables.

  $ . ./setup.sh
  $ cat > input.ml <<'EOF'
  > type source = X | Y | Z
  > type xy = { x : int; y : int }
  > type yx = { y : int; x : int }
  > type first = First of int [@mel.as "first"] | Other_first of int
  > type second = Second of int [@mel.as "second"] | Other_second of int
  > type left = Left of { x : int; y : int } [@mel.as "left"] | Other_left of int
  > type right = Right of { y : int; x : int } [@mel.as "right"] | Other_right of int
  > type a = A [@mel.as 7]
  > type b = B [@mel.as 8]
  > type box = { value : int }
  > external a_int : a -> int = "%identity"
  > external b_int : b -> int = "%identity"
  > external emit : 'a -> unit = "emit"
  > let records = function
  >   | X | Z -> emit ({x = 1; y = 2} : xy)
  >   | Y -> emit ({y = 1; x = 2} : yx)
  > let variants = function
  >   | X | Z -> emit (First 1)
  >   | Y -> emit (Second 1)
  > let record_if b n =
  >   if b then emit ({x = n; y = 2} : xy) else emit ({y = n; x = 2} : yx)
  > let variant_if b n = if b then emit (First n) else emit (Second n)
  > let inline_if b n =
  >   if b then emit (Left {x = n; y = 2}) else emit (Right {y = n; x = 2})
  > let nested = function
  >   | X | Z -> emit (Some (Some ({x = 1; y = 2} : xy)))
  >   | Y -> emit (Some (Some ({y = 1; x = 2} : yx)))
  > let payloads = function
  >   | X | Z -> emit {value = a_int A}
  >   | Y -> emit {value = b_int B}
  > let folded () = records Y; variants Y; nested Y; payloads Y
  > EOF
  $ melc -ppx melppx -o input.js input.ml
  $ node <<'JS'
  > const t = require('./input.js');
  > const values = [];
  > global.emit = x => values.push(x);
  > const show = label => console.log(label, JSON.stringify(values.splice(0)));
  > t.folded();
  > show('folded Y');
  > for (const tag of [0, 1, 2]) {
  >   t.records(tag); t.variants(tag); t.nested(tag); t.payloads(tag);
  >   show('XYZ'[tag]);
  > }
  > for (const b of [true, false]) {
  >   t.record_if(b, 1); t.variant_if(b, 1); t.inline_if(b, 1);
  >   show(b);
  > }
  > JS
  folded Y [{"y":1,"x":2},{"TAG":"second","_0":1},{"y":1,"x":2},{"value":8}]
  X [{"x":1,"y":2},{"TAG":"first","_0":1},{"x":1,"y":2},{"value":7}]
  Y [{"y":1,"x":2},{"TAG":"second","_0":1},{"y":1,"x":2},{"value":8}]
  Z [{"x":1,"y":2},{"TAG":"first","_0":1},{"x":1,"y":2},{"value":7}]
  true [{"x":1,"y":2},{"TAG":"first","_0":1},{"TAG":"left","x":1,"y":2}]
  false [{"y":1,"x":2},{"TAG":"second","_0":1},{"TAG":"right","y":1,"x":2}]
