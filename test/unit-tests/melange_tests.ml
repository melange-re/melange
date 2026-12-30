let () =
  Alcotest.run "Melange unit tests"
    [
      ("array", Test_array.suite);
      ("ident", Test_ident.suite);
      ("ident mask", Test_ident_mask.suite);
      ("local JS bindings", Test_local_js_bindings.suite);
      ("vec", Test_vec.suite);
      ("path", Test_path.suite);
      ("list", Test_list.suite);
      ("nonempty list", Test_nonempty_list.suite);
      ("string", Test_string.suite);
      ("filename", Test_filename.suite);
      ("modulename", Test_modulename.suite);
      ("unicode", Test_unicode.suite);
      ("scc", Test_scc.suite);
      ("io", Test_io.suite);
      ("ppx locations", Test_ppx_locations.suite);
      ("lambda arity", Test_lambda_arity.suite);
      ("record captures", Test_record_captures.suite);
      ("arity inference", Test_arity_inference.suite);
      ("branch arity inference", Test_branch_arity_inference.suite);
      ("returned branch arity", Test_returned_branch_arity.suite);
      ("callback normalization", Test_callback_normalization.suite);
    ]
