Malformed attribute strings must retain their source locations in diagnostics.

  $ . ./setup.sh
  $ cat > field.ml <<'EOF'
  > type t = { x : int [@mel.as "\u{110000}"] }
  > EOF
  $ melc --color=never -c field.ml
  melc: System error: Illegal backslash escape in string or character
        (\u{110000}): 110000 is not a Unicode scalar value
  [124]
  $ cat > module.mli <<'EOF'
  > external value : int = "value" [@@mel.module "\999"]
  > EOF
  $ melc --color=never -c module.mli
  melc: System error: Illegal backslash escape in string or character (\999):
        999 is outside the range of legal characters (0-255).
  [124]
