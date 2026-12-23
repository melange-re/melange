Only the root of a global path is emitted as a JavaScript expression.

  $ . ./setup.sh
  $ cat > invalid.ml <<'EOF'
  > external value : int = "value" [@@mel.scope "foo-bar"]
  > let () = Js.log value
  > EOF
  $ melc -alert -unprocessed -ppx melppx invalid.ml -o invalid.js && cat invalid.js
  File "invalid.ml", line 1, characters 0-54:
  1 | external value : int = "value" [@@mel.scope "foo-bar"]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "foo-bar"
  [2]

  $ for decl in 'int = "class"' 'unit -> int = "class.f"' \
  >             'unit -> int = "class" [@@mel.new]' 'int = "x" [@@mel.module ""]'; do
  >   echo "external x : $decl" > invalid.ml
  >   melc -alert -unprocessed -ppx melppx --mel-cmi-only invalid.ml
  > done
  File "invalid.ml", line 1, characters 0-26:
  1 | external x : int = "class"
      ^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "class"
  File "invalid.ml", line 1, characters 0-36:
  1 | external x : unit -> int = "class.f"
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "class.f"
  File "invalid.ml", line 1, characters 0-46:
  1 | external x : unit -> int = "class" [@@mel.new]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "class"
  File "invalid.ml", line 1, characters 0-40:
  1 | external x : int = "x" [@@mel.module ""]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: `@mel.module' name cannot be empty
  [2]
  $ for root in class 'a b' 1foo await '\u0063lass' '\u0031foo'; do
  >   printf 'external x : int = "x" [@@mel.scope {|%s|}]\n' "$root" > invalid.ml
  >   melc -alert -unprocessed -ppx melppx --mel-cmi-only invalid.ml
  > done
  File "invalid.ml", line 1, characters 0-46:
  1 | external x : int = "x" [@@mel.scope {|class|}]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "class"
  File "invalid.ml", line 1, characters 0-44:
  1 | external x : int = "x" [@@mel.scope {|a b|}]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "a b"
  File "invalid.ml", line 1, characters 0-45:
  1 | external x : int = "x" [@@mel.scope {|1foo|}]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "1foo"
  File "invalid.ml", line 1, characters 0-46:
  1 | external x : int = "x" [@@mel.scope {|await|}]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "await"
  File "invalid.ml", line 1, characters 0-51:
  1 | external x : int = "x" [@@mel.scope {|\u0063lass|}]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "\\u0063lass"
  File "invalid.ml", line 1, characters 0-50:
  1 | external x : int = "x" [@@mel.scope {|\u0031foo|}]
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
  Error: Invalid JavaScript global name "\\u0031foo"
  [2]

Module exports, receiver properties and later path components are literal keys.

  $ cat > fixture.cjs <<'EOF'
  > exports["foo-bar"] = {class: 42, f() { return this.class }, C: class { x = 43 }};
  > EOF
  $ cat > property.ml <<'EOF'
  > external obj : 'a = "foo-bar" [@@mel.module "./fixture.cjs"]
  > external get : 'a -> int = "class" [@@mel.get]
  > let () = Js.log (get obj)
  > EOF
  $ melc -alert -unprocessed -ppx melppx property.ml -o property.js && node property.js
  42

  $ cat > valid.ml <<'EOF'
  > external imported : int = "class" [@@mel.scope "foo-bar"] [@@mel.module "./fixture.cjs"]
  > external make : unit -> 'a = "C" [@@mel.new] [@@mel.module "./fixture.cjs"] [@@mel.scope "foo-bar"]
  > external call : 'a -> int = "f" [@@mel.send] [@@mel.scope "foo-bar"]
  > external get : 'a -> int = "class" [@@mel.get] [@@mel.scope "foo-bar"]
  > external global : int = "class" [@@mel.scope "globalThis", "fixture", "foo-bar"]
  > external dotted : int = "class" [@@mel.scope {|λ.\u006eested|}, "1st", "a b", "λ"]
  > external nil : 'a = "null"
  > external yes : bool = "true"
  > let read obj = imported, call obj, get obj, global, dotted, nil, yes
  > let make () = make ()
  > EOF
  $ melc -ppx melppx valid.ml -o valid.js
  $ melc -ppx melppx -bs-module-type es6 valid.ml -o valid.mjs
  $ node --input-type=module <<'EOF'
  > import fixture from './fixture.cjs';
  > globalThis.fixture = fixture;
  > globalThis.λ = {nested: {'1st': {'a b': {'\xce\xbb': {class: 44}}}}};
  > for (const ext of ['js', 'mjs']) {
  >   const m = await import('./valid.' + ext);
  >   console.log(...m.read(fixture), m.make().x);
  > }
  > EOF
  42 42 42 42 44 null true 43
  42 42 42 42 44 null true 43

All spellings of import.meta must refer to the current module.

  $ cat > meta.ml <<'EOF'
  > external direct : string = "import.meta.url"
  > external dotted : string = "url" [@@mel.scope "import.meta"]
  > external split : string = "url" [@@mel.scope "import", "meta"]
  > external meta : 'a = "meta" [@@mel.scope "import"]
  > external url : 'a -> string = "url" [@@mel.get]
  > let urls = [|direct; dotted; split; url meta|]
  > EOF
  $ melc -ppx melppx -bs-module-type es6 meta.ml -o meta.mjs
  $ node --input-type=module <<'EOF'
  > import {urls} from './meta.mjs';
  > const expected = new URL('./meta.mjs', import.meta.url).href;
  > console.log(urls.every(url => url === expected));
  > EOF
  true
