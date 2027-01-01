type unary = Neg | Not
type binary = Add | Sub | Mul | Eq | Lt | And | Or
type expr =
  | Int of int
  | Bool of bool
  | Pair of expr * expr
  | Var of string
  | Let of string * expr * expr
  | If of expr * expr * expr
  | Unary of unary * expr
  | Binary of binary * expr * expr
  | Fun of string * expr
  | Call of expr * expr

type value =
  | VInt of int
  | VBool of bool
  | VPair of value * value
  | VClosure of string * expr * (string * value) list

let rec lookup name = function
  | [] -> Error ("unbound:" ^ name)
  | (bound, value) :: _ when bound = name -> Ok value
  | _ :: rest -> lookup name rest

let map_result f = function Ok value -> Ok (f value) | Error _ as error -> error
let bind_result f = function Ok value -> f value | Error _ as error -> error
let ( let* ) value f = bind_result f value

let truth = function VBool b -> Ok b | VInt n -> Ok (n <> 0) | _ -> Error "condition"

let binary op left right =
  match op, left, right with
  | Add, VInt a, VInt b -> Ok (VInt (a + b))
  | Sub, VInt a, VInt b -> Ok (VInt (a - b))
  | Mul, VInt a, VInt b -> Ok (VInt (a * b))
  | Eq, VInt a, VInt b -> Ok (VBool (a = b))
  | Eq, VBool a, VBool b -> Ok (VBool (a = b))
  | Lt, VInt a, VInt b -> Ok (VBool (a < b))
  | And, VBool a, VBool b -> Ok (VBool (a && b))
  | Or, VBool a, VBool b -> Ok (VBool (a || b))
  | (Add | Sub | Mul | Eq | Lt | And | Or), _, _ -> Error "arguments"

let rec eval environment expression =
  match expression with
  | Int n -> Ok (VInt n)
  | Bool b -> Ok (VBool b)
  | Pair (left, right) ->
      let* left = eval environment left in
      let* right = eval environment right in
      Ok (VPair (left, right))
  | Var name -> lookup name environment
  | Let (name, bound, body) ->
      let* value = eval environment bound in
      eval ((name, value) :: environment) body
  | If (condition, if_true, if_false) ->
      let* condition = eval environment condition in
      let* condition = truth condition in
      eval environment (if condition then if_true else if_false)
  | Unary (Neg, operand) ->
      let* operand = eval environment operand in
      (match operand with VInt n -> Ok (VInt (-n)) | _ -> Error "integer")
  | Unary (Not, operand) ->
      let* operand = eval environment operand in
      let* operand = truth operand in
      Ok (VBool (not operand))
  | Binary (op, left, right) ->
      let* left = eval environment left in
      let* right = eval environment right in
      binary op left right
  | Fun (parameter, body) -> Ok (VClosure (parameter, body, environment))
  | Call (callee, argument) ->
      let* callee = eval environment callee in
      let* argument = eval environment argument in
      (match callee with
       | VClosure (parameter, body, captured) -> eval ((parameter, argument) :: captured) body
       | _ -> Error "not-a-function")

let program =
  Let ("base", Int 40,
    Let ("bump", Fun ("n", Binary (Add, Var "n", Int 2)),
      If (Binary (Eq, Call (Var "bump", Var "base"), Int 42),
        Pair (Call (Var "bump", Int 1), Unary (Not, Bool false)),
        Binary (Or, Bool false, Bool true))))

let result = eval [] program
let error_case = eval [] (Binary (Add, Bool true, Int 1))
let trace =
  match result, error_case with
  | Ok (VPair (VInt n, VBool b)), Error _ -> [| n; if b then 1 else 0 |]
  | Ok _, _ -> [| -1; -1 |]
  | Error _, _ -> [| -2; -2 |]
