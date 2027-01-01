Only aliases after the marker get a prefix. The canonical path uses the
public name even when it differs from the compilation unit.

  $ printf 'module Local = Other\r\n(*MODULE_ALIASES*)\r\n' > node.pre.ml
  $ printf '  module\tPath  = Node_path\r\n(** Paths *)\r\n' >> node.pre.ml
  $ ./expand_module_aliases.exe Node node.pre.ml
  # 1 "node.pre.ml"
  module Local = Other
  
  (** @canonical Node.Path *)
  module Path = Node__Node_path
  (** Paths *)
