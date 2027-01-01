type operation =
  | Open of string * int
  | Deposit of string * int
  | Withdraw of string * int
  | Transfer of string * string * int

type account = { name : string; mutable balance : int }
type ledger = {
  mutable accounts : (string * account) list;
  mutable applied : int;
  mutable rejected : int;
  mutable audit : int list;
}

let rec find_account name = function
  | [] -> None
  | (bound, account) :: _ when bound = name -> Some account
  | _ :: rest -> find_account name rest

let rec replace_balance name amount = function
  | [] -> []
  | (bound, account) :: rest when bound = name ->
      (bound, { account with balance = account.balance + amount }) :: rest
  | entry :: rest -> entry :: replace_balance name amount rest

let persistent_snapshot accounts name amount =
  replace_balance name amount accounts

let record ledger accepted =
  if accepted then begin
    ledger.applied <- ledger.applied + 1;
    ledger.audit <- ledger.applied :: ledger.audit
  end else ledger.rejected <- ledger.rejected + 1

let apply ledger operation =
  let apply_delta name amount =
    match find_account name ledger.accounts with
    | Some account when account.balance + amount >= 0 ->
        account.balance <- account.balance + amount;
        record ledger true
    | Some _ | None -> record ledger false
  in
  match operation with
  | Open (name, opening) ->
      (match find_account name ledger.accounts with
       | None when opening >= 0 ->
           ledger.accounts <- (name, { name; balance = opening }) :: ledger.accounts;
           record ledger true
       | None | Some _ -> record ledger false)
  | Deposit (name, amount) when amount >= 0 -> apply_delta name amount
  | Withdraw (name, amount) when amount >= 0 -> apply_delta name (-amount)
  | Transfer (from_, to_, amount) when amount >= 0 ->
      (match find_account from_ ledger.accounts, find_account to_ ledger.accounts with
       | Some source, Some destination when source.balance >= amount ->
           let source_before = source.balance in
           let destination_before = destination.balance in
           source.balance <- source_before - amount;
           destination.balance <- destination_before + amount;
           record ledger true
       | _ -> record ledger false)
  | Deposit _ | Withdraw _ | Transfer _ -> record ledger false

let balance ledger name =
  match find_account name ledger.accounts with Some account -> account.balance | None -> -999

let rec audit_sum = function [] -> 0 | n :: rest -> n + audit_sum rest

let operations = [|
  Open ("alice", 50); Open ("bob", 10); Deposit ("alice", 20);
  Withdraw ("bob", 5); Transfer ("alice", "bob", 30);
  Transfer ("alice", "bob", 100); Open ("alice", 1); Withdraw ("nobody", 1)
|]

let initial_accounts = ["alice", { name = "alice"; balance = 1 }]
let persistent = persistent_snapshot initial_accounts "alice" 9
let original_balance = (List.hd initial_accounts |> snd).balance
let persistent_balance = (List.hd persistent |> snd).balance

let run () =
  let ledger = { accounts = []; applied = 0; rejected = 0; audit = [] } in
  for index = 0 to Array.length operations - 1 do apply ledger operations.(index) done;
  let before = balance ledger "alice" in
  apply ledger (Transfer ("alice", "bob", 5));
  [| before; balance ledger "alice"; balance ledger "bob"; ledger.applied; ledger.rejected; audit_sum (List.rev ledger.audit) |]

let trace = Array.append [| original_balance; persistent_balance |] (run ())
