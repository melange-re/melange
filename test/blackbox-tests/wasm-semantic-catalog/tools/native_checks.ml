let () =
  assert (Ast_evaluator.trace = [| 3; 1 |]);
  (match Ast_evaluator.result with
   | Ok (Ast_evaluator.VPair (Ast_evaluator.VInt 3, Ast_evaluator.VBool true)) -> ()
   | _ -> assert false);
  (match Ast_evaluator.error_case with Error _ -> () | _ -> assert false)

let () =
  assert (Ledger.trace = [| 1; 10; 40; 35; 40; 6; 3; 21 |]);
  assert (Ledger.original_balance = 1);
  assert (Ledger.persistent_balance = 10);
  print_string "native typed AST/ledger assertions passed\n"
