"""Machine-readable topology for this deliberately non-exhaustive corpus.

The source manifest, not handwritten categories, supplies outcome expectations.
Dependencies are topologically ordered. Internal units build only through their
owning group and do not inflate case totals. The runner records actual Lambda
and JS execution evidence separately from the pilot lowerer's outcome.
"""
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent

SCENARIOS = [
  {"name":"variant_rec","status":"accepted","description":"Token variant and list recursion; constant and constructor dispatch."},
  {"name":"list_rec","status":"accepted","description":"Recursive list append and length."},
  {"name":"patterns","status":"accepted","description":"OR patterns, guards, nested lists and constructor aliases."},
  {"name":"record_patterns","status":"accepted","description":"Large immutable record; nested record/constructor pattern, aliases, guards and OR."},
  {"name":"record16","status":"accepted","description":"16-field immutable record, at the prior pilot field bound."},
  {"name":"record17","status":"accepted","description":"17-field immutable record through field 16; records a future-bound gap, not a required implementation rule."},
  {"name":"gadt","status":"accepted","description":"Permitted non-existential GADT constructors in ordinary branching."},
  {"name":"closures","status":"accepted","description":"0/1/many arguments; full, partial, overapplication and returned closure."},
  {"name":"labels","status":"accepted","description":"Optional/default/optional-erasure, labelled order and optional-default partial calls."},
  {"name":"high_arity17","status":"accepted","description":"17-argument definition and call subject; higher than old multi16."},
  {"name":"scalars","status":"accepted","description":"Integer/character arithmetic, floats, comparisons, literal strings."},
  {"name":"integer_target","status":"accepted","description":"Deliberate JS/OCaml integer-wrap mismatch; target semantics stay distinct."},
  {"name":"strings_bytes","status":"accepted","description":"String/bytes length/access, safe/unsafe access and mutation."},
  {"name":"string_switch","status":"accepted","description":"Runtime string switch distinct from compiled integer Lswitch."},
  {"name":"mutation_arrays","status":"accepted","description":"Mutable ref/field/array, alias/computed access, snapshot and identity."},
  {"name":"bounds_traps","status":"accepted","description":"Expected array/string bounds exceptions, not Wasm traps."},
  {"name":"evaluation_order","status":"accepted","description":"Observed constructor, nested/call and conditional order; no invented universal order contract."},
  {"name":"loops","status":"accepted","description":"for/up/down and while with mutations."},
  {"name":"switch_static","status":"accepted","description":"Compiled integer switch and pattern-generated static exits."},
  {"name":"lazy_semantics","status":"accepted","description":"Ordinary forcing, forward-like forcing, reentrancy and physical identity tagging."},
  {"name":"modules_local","status":"accepted","description":"Named/local, first-class unpacking/coercion and calls."},
  {"name":"modules_functors","status":"accepted","description":"Functor application, result ascription and independently applied initialization."},
  {"name":"module_init_consumer","status":"accepted","dependencies":["module_init_provider"],"description":"Cross-unit mutable/string initialization and subsequent mutation."},
  {"name":"exceptions","status":"accepted","description":"Local generative and payload exception patterns, try/with and fallthrough."},
  {"name":"objects_classes","status":"accepted","description":"Objects/classes, immediate objects, method mutation and Lambda Lsend."},
  {"name":"poly_variants","status":"accepted","description":"Polymorphic variant constructors, payload dispatch and pattern matching."},
  {"name":"unboxed_records","status":"accepted","description":"Unboxed records and variants; float record construction/access."},
  {"name":"global_category_step","status":"accepted","dependencies":["global_categories"],"description":"Global-of-categories float/pointer/int cross-unit initialization and mutation."},
  {"name":"generic_equality","status":"accepted","description":"Generic structural/string/list/tree equality and physical ref identity."},
  {"name":"ast_evaluator","status":"accepted","description":"Complete typed self-referential/closured AST evaluator and with expressions."},
  {"name":"ledger","status":"accepted","description":"Complete two-stage immutable then mutable ledger with throw/static exits/loops."},
  {"name":"effect_syntax","status":"frontend-rejected","description":"Direct effect syntax traditionally rejected by parser; other Lambda effect primitives are not counted as reachable."},
  {"name":"effect_match_frontend","status":"frontend-rejected","description":"Legacy percent-match external; separately classified from reachable effect runtime primitives."},
  {"name":"effect_resume_frontend","status":"frontend-rejected","description":"Effect continuation syntax/environment; expected frontend result is checked from the actual diagnostic."},
  {"name":"effect_reperform_frontend","status":"frontend-rejected","description":"Separate reperform continuation external; missing Effect interface is not a Lambda effect success."},
  {"name":"frontend_type_error","status":"intentionally-invalid","description":"Ordinary typed frontend rejection with no capture, JS, Wasm or CMW."},
  {"name":"owner_aliases","status":"accepted","dependencies":["owner_provider"],"description":"Real owner, alias/shadow references and stable typed projections."},
  {"name":"generated","status":"accepted","generated":True,"description":"Optional seeded typed arithmetic/closure/record/list programs."},
]

# These units are inputs to cases above, not independent passing cases.
INTERNAL_UNITS = ["module_init_provider", "global_categories", "owner_provider",
                  "cmi_provider_v1", "cmi_provider_v2", "cmi_substitution_consumer"]
PUBLIC = tuple(row["name"] for row in SCENARIOS if not row.get("generated"))
VALID = tuple(row["name"] for row in SCENARIOS
              if row["status"] == "accepted" and not row.get("generated"))
FRONTEND_EXPECTED = tuple(row["name"] for row in SCENARIOS if row["status"] != "accepted")
CROSS_UNIT = tuple(row["name"] for row in SCENARIOS if row.get("dependencies"))
SCENARIO_OVERRIDES = {
  name: {"dependencies": row.get("dependencies", []), "status": row["status"],
         "expected": row["status"]}
  for row in SCENARIOS for name in [row["name"]]
}


def manifest():
  names = [row["name"] for row in SCENARIOS]
  if len(names) != len(set(names)):
    raise ValueError("duplicate scenario name")
  for row in SCENARIOS:
    if row.get("dependencies") and any(dep not in INTERNAL_UNITS for dep in row["dependencies"]):
      raise ValueError("unregistered dependency: " + row["name"])
  return {"schema": "wasm-semantic-catalog-manifest-v1", "scenarios": SCENARIOS,
          "public": PUBLIC, "valid": VALID, "frontend_expected": FRONTEND_EXPECTED,
          "cross_unit": CROSS_UNIT, "dependency_only_units": INTERNAL_UNITS}


if __name__ == "__main__":
  print(json.dumps(manifest(), indent=2, sort_keys=True))
