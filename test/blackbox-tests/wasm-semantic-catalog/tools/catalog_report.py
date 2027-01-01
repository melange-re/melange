"""Audit and serialize evidence without changing raw process records."""
from collections import Counter
from pathlib import Path
import json
import re


def write_json(path, value):
  Path(path).write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")


def counter_rows(values):
  return {str(key): value for key, value in sorted(values.items())}


def add_rows(counter, inventory, key):
  for row in inventory.get(key, []):
    counter[str(row["name"])] += int(row["count"])


def aggregate(rows, native_rows, identities, metadata, forms, inventory_failures=()):
  expressions, primitives, lambda_primitives = Counter(), Counter(), Counter()
  effects, block_tags, tag_info, block_shapes = Counter(), Counter(), Counter(), Counter()
  fields, calls, arities, call_arities, switches = Counter(), Counter(), Counter(), Counter(), Counter()
  sources = list(rows)
  for row in sources:
    capture = row.get("lambda_inventory") or {}
    expressions.update(capture.get("node_counts", {}))
    primitives.update(capture.get("primitive_counts", {}))
    lambda_primitives.update(capture.get("lambda_primitive_counts", {}))
    effects.update(capture.get("effect_primitives", {}))
    for counter, key in [(block_tags, "block_tags"), (tag_info, "block_tag_info"),
                         (block_shapes, "block_shapes"), (fields, "field_accesses"),
                         (calls, "calls"), (arities, "function_arities"),
                         (call_arities, "call_argument_counts"), (switches, "switch_cases")]:
      add_rows(counter, capture, key)
  for row in rows:
    if row.get("lambda_inventory", {}).get("effect_primitives"):
      row["effect_semantics"] = "skipped"
      row["oracle_status"] = "skipped"
      row["oracle_status_reason"] = "Reachable Lambda effects require a separate effect-semantics oracle."

  hosts = Counter(result.get("status", "unclassified")
                  for row in rows for result in row.get("javascript", {}).values()
                  if isinstance(result, dict))
  frontend = Counter("rejected" if row.get("frontend", {}).get("exit_code") not in (0, None)
                     else "accepted" if row.get("frontend", {}).get("exit_code") == 0
                     else "host-unavailable" for row in rows)
  passed_js = [row["name"] for row in rows if row.get("frontend_accepted") and not row.get("internal")
               and set(row.get("javascript", {})) == {"node", "bun"} and
               all(item.get("status") == "passed-JS" for item in row["javascript"].values())]
  errors = [f"semantic-failure: {row['name']}" for row in rows if row["status"] == "semantic-failure"]
  errors.extend(f"CMI-reader: {entry}" for entry in identities.get("errors", []))
  errors.extend(f"capture-inventory: {name}" for name in inventory_failures)
  for row in rows:
    lower = row.get("private_lowering")
    summary = row.get("artifact_summary", {})
    if lower and lower.get("exit_code") == 0 and not (summary and all(summary.values())):
      errors.append(f"lower exited zero without complete Cmw/Wasm artifacts: {row['name']}")
    if row.get("internal") and row.get("lowering_status") == "semantic-failure":
      errors.append(f"internal provider lowering invariant failed: {row['name']}")
    if row.get("lowering_status") == "valid-unsupported":
      if not row.get("artifacts_unchanged", True) or row.get("spurious_or_missing_artifacts"):
        errors.append(f"valid-unsupported artifact invariant violated: {row['name']}")
    if row.get("lowering_status") == "private-artifact":
      if not all(row.get("wasm_artifacts", {}).get(label, {}).get("both_nonempty")
                 for label in [row["name"], *row.get("dependencies", [])]):
        errors.append(f"private-artifact classification lacks complete target files: {row['name']}")

  manifest_names = set(metadata.get("manifest_scenarios", []))
  row_names = {row["name"] for row in rows}
  missing_manifest = sorted(manifest_names.difference(row_names))
  if "generated" in missing_manifest and any(row.get("generated") for row in rows):
    missing_manifest.remove("generated")
  if metadata.get("selection") == "full-first-corpus":
    errors.extend(f"missing-manifest-case: {name}" for name in missing_manifest)

  practical = [row for row in rows if not row.get("generated") and not row.get("internal")
               and not row.get("expected_bad") and row["name"] != "cmi_substitution"]
  native_not_run = {}
  for row in practical:
    if row["name"] in {"ast_evaluator", "ledger"} or not row.get("frontend_accepted"):
      continue
    native_not_run[row["name"]] = {
      "reason": "JS integer wrapping/expected exception representation differs from tiny native source executable"
      if row["name"] == "integer_target" else
      "only the two handwritten typed full programs enter the small native assertion oracle in this corpus",
      "status": "skipped"
    }
  result = {
    **metadata,
    "schema": "wasm-semantic-catalog-v1",
    "scope": "simplified-Lambda frontier evidence at the exact revision; observed cases are not a permanent language whitelist",
    "raw_summary": dict(sorted(Counter(row["status"] for row in rows).items())),
    "status_definitions": {
      "passed-JS": "ordinary generated CJS and checked host result/trace matched; not a Wasm result",
      "semantic-failure": "unexpected frontend, host, trace, parser or artifact invariant failure",
      "valid-unsupported": "private-lowering stage rejected a frontend-valid program without target artifact leakage; separately reported",
      "skipped": "explicitly justified unrun semantics or dependency-only unit, never a positive pass",
      "frontend-rejected": "expected frontend/parser rejection with a diagnostic and no target artifacts",
      "intentionally-invalid/negative": "negative invariant holds; never a positive feature pass",
      "host-unavailable": "execution tool absent or failed, never a passing result"
    },
    "handwritten_practical_case_count": len(practical),
    "generated_case_count": sum(bool(row.get("generated")) for row in rows),
    "dependency_only_unit_count": sum(bool(row.get("internal")) for row in rows),
    "manifest_scenarios": sorted(manifest_names),
    "missing_manifest_cases": missing_manifest,
    "all22_type_level_forms": [{"constructor": form, "observed_node_count": expressions[form],
                               "observed": bool(expressions[form])} for form in forms],
    "zero_observation_forms": [form for form in forms if not expressions[form]],
    "observed_constructor_total": sum(expressions.values()),
    "observed_primitives": counter_rows(primitives),
    "observed_lambda_primitives": counter_rows(lambda_primitives),
    "printer_ambiguities": {"==": "Pintcomp-or-Pphyscomp", "!=": "Pintcomp-or-Pphyscomp"},
    "observed_effect_primitives": counter_rows(effects),
    "runtime_effect_primitive_counts": {name: effects.get(printer, 0) for name, printer in
      [("Pperform", "perform"), ("Presume", "resume"), ("Preperform", "reperform"), ("Prunstack", "runstack")]},
    "observed_block_tags": counter_rows(block_tags),
    "observed_block_tag_info": counter_rows(tag_info),
    "observed_block_shapes": counter_rows(block_shapes),
    "observed_field_accesses": counter_rows(fields),
    "observed_call_sites": counter_rows(calls),
    "observed_function_arities": counter_rows(arities),
    "observed_call_argument_counts": counter_rows(call_arities),
    "observed_switch_cases": counter_rows(switches),
    "capture_case_count": sum(bool(row.get("lambda_inventory")) for row in sources),
    "frontend_summary": dict(sorted(frontend.items())),
    "passed_js_host_pairs": passed_js,
    "passed_js_case_count": len(passed_js),
    "passed_js_cases": passed_js,
    "js_host_summary": dict(sorted(hosts.items())),
    "case_executable_count": sum(row.get("frontend_accepted", False) and not row.get("internal") for row in rows),
    "native_summary": dict(sorted(Counter(row["status"] for row in native_rows).items())),
    "native_assertion_program_count": sum(len(row.get("programs", [])) for row in native_rows
                                           if row.get("status") == "passed-native"),
    "native_runs": native_rows,
    "native_not_run": native_not_run,
    "lowering_summary": dict(sorted(Counter(row.get("lowering_status", "skipped") for row in rows).items())),
    "lowered_private_artifacts": [row["name"] for row in rows if row.get("lowering_status") == "private-artifact"],
    "remaining_valid_unsupported": [row["name"] for row in rows if row.get("lowering_status") == "valid-unsupported"],
    "semantic_failures": [row["name"] for row in rows if row["status"] == "semantic-failure"],
    "inventory_failures": sorted(inventory_failures),
    "cmi_artifacts": len(identities.get("artifacts", [])),
    "cmi_reader_error_count": len(identities.get("errors", [])),
    "self_check_errors": errors,
    "universal_coverage_percent": None,
    "target_execution_summary": {"wasm_executions": 0, "browser_executions": 0, "four_host_acceptance_runs": 0},
    "acceptance_boundary": "No Wasm execution, browser, four-host, universal OCaml or public acceptance claim. Captain must integrate and independently revalidate the exact revision.",
    "cases": rows,
  }
  assert len(result["all22_type_level_forms"]) == 22
  return result


# The compact report omits duplicated per-case command logs; catalog-results keeps them.
def summary_markdown(report):
  lines = [
    "# Wasm semantic catalog — private evidence", "",
    "This is ordinary-JS/Lambda/private-lowering evidence, not public Wasm acceptance.",
    "No Wasm, browser or four-host execution was performed in this tool.", "",
    "- Base: `" + str(report.get("base_revision")) + "`",
    "- Head: `" + str(report.get("head")) + "`",
    "- Branch: `" + str(report.get("branch")) + "`",
    "- Handwritten cases: " + str(report.get("handwritten_practical_case_count")),
    "- Seeded cases: " + str(report.get("generated_case_count")),
    "- Dependency-only units (not behavioral cases): " + str(report.get("dependency_only_unit_count")),
    "- Cases with matching Node and Bun oracles: " + str(report.get("passed_js_case_count")),
    "- Captures inventoried: " + str(report.get("capture_case_count")),
    "- Actual CMIs read: " + str(report.get("cmi_artifacts")), "- CMI reader errors: " + str(report.get("cmi_reader_error_count")),
    "- Observed Lambda nodes: " + str(report.get("observed_constructor_total")), "",
    "## Raw stage summaries (no percentages)", "", "```json",
    json.dumps({key: report.get(key) for key in
                ["raw_summary", "frontend_summary", "js_host_summary", "lowering_summary",
                 "native_summary", "target_execution_summary"]}, indent=2, sort_keys=True),
    "```", "", "## Unobserved Lambda constructors", "",
    ", ".join("`" + name + "`" for name in report.get("zero_observation_forms", [])) or "None", "",
    "Runtime effect primitive counts:", "", "```json",
    json.dumps(report.get("runtime_effect_primitive_counts"), indent=2, sort_keys=True), "```", "",
    "## Private artifacts generated (not executed)", "",
    ", ".join("`" + name + "`" for name in report.get("lowered_private_artifacts", [])) or "None", "",
    "## Valid but unsupported by the private lowerer", "",
    ", ".join("`" + name + "`" for name in report.get("remaining_valid_unsupported", [])) or "None", "",
    "## Semantic and self-check failures", "",
    json.dumps({"semantic_failures": report.get("semantic_failures"),
                "self_check_errors": report.get("self_check_errors")}, indent=2, sort_keys=True), "",
    "No universal coverage percentage is inferred. Dependency-only, host-unavailable, "
    "frontend-rejected, intentionally-invalid and valid-unsupported cases are not passing language results."
  ]
  return "\n".join(lines) + "\n"


def write_report(output, report):
  output = Path(output)
  write_json(output / "catalog-report.json", {key: value for key, value in report.items() if key != "cases"})
  (output / "catalog-summary.md").write_text(summary_markdown(report))


def check_existing(output, forms, inventory=None, root=None):
  """Read-only, independent consistency and invariant audit of an external run."""
  output = Path(output).resolve()
  file = output / "catalog-results.json"
  if not file.is_file():
    raise ValueError("--check-existing-output requires catalog-results.json in the output")
  report = json.loads(file.read_text())
  rows = report.get("cases", [])
  errors = list(report.get("self_check_errors", []))
  if len(report.get("all22_type_level_forms", [])) != 22 or len(forms) != 22:
    errors.append("incomplete all22 type-level inventory")
  if any(row.get("observed_node_count") is None for row in report.get("all22_type_level_forms", [])):
    errors.append("missing raw constructor total")
  from hashlib import sha256
  observed_nodes, observed_primitives, observed_lambda = Counter(), Counter(), Counter()
  seen_names = Counter(row["name"] for row in rows)
  errors.extend(f"duplicate case: {name}" for name, count in seen_names.items() if count != 1)
  for row in rows:
    for host, evidence in row.get("javascript", {}).items():
      observed = evidence.get("observed", {})
      process = evidence.get("process", {})
      passed = (process.get("exit_code") == 0 and not observed.get("fatal") and
                evidence.get("expected") is not None and observed.get("trace") == evidence.get("expected"))
      expected_status = "passed-JS" if passed else "semantic-failure"
      if evidence.get("status") == "host-unavailable" and process:
        errors.append(f"host status has a process: {row['name']}:{host}")
      elif evidence.get("status") != "host-unavailable" and evidence.get("status") != expected_status:
        errors.append(f"JS status mismatch: {row['name']}:{host}")
    for suffix, original in row.get("original_artifact_digests", {}).items():
      path = Path(original.get("path", ""))
      try:
        digest = {"path": str(path), "bytes": path.stat().st_size,
                  "sha256": sha256(path.read_bytes()).hexdigest()}
      except OSError:
        errors.append(f"missing ordinary artifact: {row['name']}:{suffix}")
      else:
        if digest != original:
          errors.append(f"ordinary artifact differs after run: {row['name']}:{suffix}")
    if row.get("lowering_status"):
      paths = [str(path) for path in Path(output, row["name"], "lower").rglob("*.cmw")]
      paths += [str(path) for path in Path(output, row["name"], "lower").rglob("*.wasm")]
      if set(str(Path(path).resolve()) for path in paths) != set(
          str(Path(path).resolve()) for path in row.get("target_artifact_paths", [])):
        errors.append(f"target artifact list differs: {row['name']}")
      artifacts = row.get("wasm_artifacts", {})
      nonempty = bool(artifacts) and all(
        Path(item[key]).is_file() and Path(item[key]).stat().st_size > 0
        for item in artifacts.values() for key in ("cmw_path", "wasm_path"))
      lower_exit = row.get("private_lowering", {}).get("exit_code")
      actual = ("private-artifact" if lower_exit == 0 and nonempty else
                "valid-unsupported" if lower_exit not in (0, None) and not paths else
                "host-unavailable" if lower_exit is None else "semantic-failure")
      if row["lowering_status"] != actual:
        errors.append(f"lower status mismatch: {row['name']}")
      for artifact in artifacts.values():
        if artifact.get("both_nonempty") != (Path(artifact["cmw_path"]).is_file() and
            Path(artifact["wasm_path"]).is_file() and Path(artifact["cmw_path"]).stat().st_size > 0 and
            Path(artifact["wasm_path"]).stat().st_size > 0):
          errors.append(f"stored target artifact summary differs: {row['name']}")
  summaries = {
    "raw_summary": Counter(row["status"] for row in rows),
    "frontend_summary": Counter("rejected" if row.get("frontend", {}).get("exit_code") not in (0, None)
                                else "accepted" if row.get("frontend", {}).get("exit_code") == 0
                                else "host-unavailable" for row in rows),
    "lowering_summary": Counter(row.get("lowering_status", "skipped") for row in rows),
    "js_host_summary": Counter(result.get("status", "unclassified")
                               for row in rows for result in row.get("javascript", {}).values()
                               if isinstance(result, dict)),
    "native_summary": Counter(row["status"] for row in report.get("native_runs", [])),
    "capture_case_count": sum(bool(row.get("lambda_inventory")) for row in rows),
    "generated_case_count": sum(bool(row.get("generated")) for row in rows),
    "dependency_only_unit_count": sum(bool(row.get("internal")) for row in rows),
    "native_assertion_program_count": sum(len(row.get("programs", [])) for row in report.get("native_runs", [])
                                           if row.get("status") == "passed-native"),
  }
  for key, actual in summaries.items():
    actual_value = dict(sorted(actual.items())) if isinstance(actual, Counter) else actual
    if report.get(key) != actual_value:
      errors.append(f"summary mismatch: {key}")
  for row in rows:
    capture = row.get("lambda_inventory")
    if not capture:
      if row.get("frontend", {}).get("exit_code") == 0:
        errors.append(f"missing Lambda inventory: {row['name']}")
      continue
    source = Path(capture.get("source", ""))
    saved = output / row["name"] / "lambda-inventory.json"
    if not source.is_file() or not saved.is_file():
      errors.append(f"missing capture or per-unit inventory: {row['name']}")
    elif json.loads(saved.read_text()) != capture:
      errors.append(f"per-unit inventory differs from report: {row['name']}")
    else:
      if inventory is not None:
        try:
          fresh = inventory(source, output)
        except (OSError, ValueError, TypeError, IndexError) as error:
          errors.append(f"capture reparse failed: {row['name']}: {error}")
        else:
          if fresh != capture:
            errors.append(f"capture reparse differs: {row['name']}")
      observed_nodes.update(capture.get("node_counts", {}))
      observed_primitives.update(capture.get("primitive_counts", {}))
      observed_lambda.update(capture.get("lambda_primitive_counts", {}))

  # Independently derive expected negative outcomes from the raw compiler
  # diagnostics and actual files, not from the stored status or boolean flags.
  for row in rows:
    frontend = row.get("frontend", {})
    if row.get("status") == "semantic-failure":
      errors.append(f"stored semantic-failure: {row['name']}")
    diagnostic = re.sub(r"\x1b\[[0-9;]*m", "", frontend.get("stderr", ""))
    if row.get("expected_bad"):
      if row["name"] == "cmi_substitution":
        base = output / "cmi-substitution-negative"
        leaks = [str(path.resolve()) for pattern in ("*.cmw", "*.wasm", "*.lambda-capture")
                 for path in base.rglob(pattern)]
        nested = row.get("provider_cmi_identities", {})
        identities = {item.get("scenario"): item for item in nested.get("artifacts", [])}
        good = (row.get("valid_frontend", {}).get("exit_code") == 0 and
                frontend.get("exit_code") not in (0, None) and
                row.get("negative_process", {}).get("exit_code") not in (0, None) and
                "The constant" in diagnostic and "float" in diagnostic and
                {"v1", "v2", "mixed"} <= set(identities) and
                identities["v1"].get("signature_crc") != identities["v2"].get("signature_crc") and
                identities["mixed"].get("signature_crc") == identities["v2"].get("signature_crc") and
                not nested.get("errors") and not leaks and
                row.get("provider_artifacts_unchanged") is True and
                row.get("ordinary_js_cmj_cmi_unchanged") is True)
        expected_status = "intentionally-invalid/negative" if good else "semantic-failure"
      else:
        marker = row.get("expected_diagnostic")
        files = [str(path.resolve()) for pattern in ("*.cmw", "*.wasm", "*.lambda-capture")
                 for path in (output / row["name"]).rglob(pattern)]
        expected_class = {"frontend-rejected", "intentionally-invalid/negative"}
        good = (row.get("expected_status") in expected_class and
                frontend.get("exit_code") not in (0, None) and marker and marker in diagnostic and not files)
        expected_status = row.get("expected_status") if good else "semantic-failure"
      if row.get("status") != expected_status:
        errors.append(f"negative status mismatch: {row['name']}")
      continue
    if row.get("internal"):
      provider_failed = (frontend.get("exit_code") != 0 or
                         row.get("capture_process", {}).get("exit_code") != 0 or
                         row.get("inventory_error") or row.get("lowering_status") == "semantic-failure")
      if row.get("status") != ("semantic-failure" if provider_failed else "skipped"):
        errors.append(f"provider-only unit has incorrect raw status: {row['name']}")
    elif row.get("frontend_accepted"):
      if frontend.get("exit_code") != 0 or set(row.get("original_artifact_digests", {})) != {".js", ".cmi", ".cmj"}:
        errors.append(f"accepted frontend artifacts are incomplete: {row['name']}")
      if row.get("capture_process", {}).get("exit_code") != 0 or row.get("inventory_error"):
        errors.append(f"capture was not successfully inventoried: {row['name']}")
      host_statuses = {item.get("status") for item in row.get("javascript", {}).values()}
      lowering = row.get("lowering_status")
      actual = ("semantic-failure" if "semantic-failure" in host_statuses else
                "host-unavailable" if "host-unavailable" in host_statuses or lowering == "host-unavailable" else
                "semantic-failure" if lowering == "semantic-failure" or not row.get("artifacts_unchanged") or
                not row.get("ordinary_unchanged_after_capture") else
                "valid-unsupported" if lowering == "valid-unsupported" else "passed-JS")
      if row.get("status") != actual:
        errors.append(f"case status mismatch: {row['name']}")
    elif row.get("status") not in {"semantic-failure", "host-unavailable"}:
      errors.append(f"unexpected accepted or skipped case without frontend capture: {row['name']}")
    for host, evidence in row.get("javascript", {}).items():
      if evidence.get("status") == "semantic-failure":
        errors.append(f"host semantic failure: {row['name']}:{host}")
  actual_forms = [{"constructor": form, "observed": bool(observed_nodes[form]),
                   "observed_node_count": observed_nodes[form]} for form in forms]
  if report.get("zero_observation_forms") != [form for form in forms if not observed_nodes[form]]:
    errors.append("recomputed zero-observation form list differs")
  if report.get("all22_type_level_forms") != actual_forms:
    errors.append("recomputed all22 constructor totals differ")
  if report.get("observed_constructor_total") != sum(observed_nodes.values()):
    errors.append("recomputed constructor total differs")
  for key, actual in [("observed_primitives", observed_primitives),
                      ("observed_lambda_primitives", observed_lambda)]:
    if report.get(key) != dict(sorted(actual.items())):
      errors.append(f"recomputed primitive totals differ: {key}")
  other_counters = {name: Counter() for name in
                    ["effects", "block_tags", "tag_info", "block_shapes", "fields", "calls",
                     "arities", "call_arities", "switches"]}
  for row in rows:
    capture = row.get("lambda_inventory", {})
    other_counters["effects"].update(capture.get("effect_primitives", {}))
    for counter_name, capture_key in [("block_tags", "block_tags"), ("tag_info", "block_tag_info"),
                                      ("block_shapes", "block_shapes"), ("fields", "field_accesses"),
                                      ("calls", "calls"), ("arities", "function_arities"),
                                      ("call_arities", "call_argument_counts"), ("switches", "switch_cases")]:
      add_rows(other_counters[counter_name], capture, capture_key)
  for report_key, counter_name in [("observed_effect_primitives", "effects"), ("observed_block_tags", "block_tags"),
                                   ("observed_block_tag_info", "tag_info"), ("observed_block_shapes", "block_shapes"),
                                   ("observed_field_accesses", "fields"), ("observed_call_sites", "calls"),
                                   ("observed_function_arities", "arities"),
                                   ("observed_call_argument_counts", "call_arities"),
                                   ("observed_switch_cases", "switches")]:
    if report.get(report_key) != counter_rows(other_counters[counter_name]):
      errors.append(f"recomputed metadata totals differ: {report_key}")
  effect_counts = {name: other_counters["effects"].get(printer, 0) for name, printer in
                   [("Pperform", "perform"), ("Presume", "resume"),
                    ("Preperform", "reperform"), ("Prunstack", "runstack")]}
  if report.get("runtime_effect_primitive_counts") != effect_counts:
    errors.append("recomputed runtime effect primitive totals differ")
  passed_cases = [row["name"] for row in rows if row.get("frontend_accepted") and not row.get("internal") and
                  set(row.get("javascript", {})) == {"node", "bun"} and
                  all(item.get("status") == "passed-JS" for item in row["javascript"].values())]
  if report.get("passed_js_cases") != passed_cases or report.get("passed_js_case_count") != len(passed_cases):
    errors.append("recomputed passing JS case list differs")
  raw = output / "raw-primitive-counts.json"
  if raw.is_file():
    values = json.loads(raw.read_text())
    if values.get("printer_primitive_counts") != dict(sorted(observed_primitives.items())):
      errors.append("raw primitive file differs from recomputation")
    if values.get("lambda_primitive_counts") != dict(sorted(observed_lambda.items())):
      errors.append("raw Lambda primitive file differs from recomputation")
  if report.get("selection") == "full-first-corpus":
    missing = sorted(set(report.get("manifest_scenarios", [])) - set(seen_names))
    if "generated" in missing and any(row.get("generated") for row in rows):
      missing.remove("generated")
    errors.extend(f"missing manifest scenario: {name}" for name in missing)
  if report.get("selection") == "full-first-corpus":
    manifest_file = output / "catalog-manifest.json"
    if manifest_file.is_file():
      manifest = json.loads(manifest_file.read_text())
      scenarios = manifest.get("scenarios", [])
      manifest_names = [item.get("name") for item in scenarios]
      by_name = {item["name"]: item for item in scenarios}
      expected_missing = sorted(set(manifest_names) - set(seen_names))
      if "generated" in expected_missing and any(row.get("generated") for row in rows):
        expected_missing.remove("generated")
      if sorted(report.get("manifest_scenarios", [])) != sorted(manifest_names):
        errors.append("manifest snapshot names differ from report")
      if {row["name"] for row in rows if row.get("internal")} - set(manifest.get("dependency_only_units", [])):
        errors.append("manifest provider topology differs from rows")
      if report.get("dependency_only_units") != manifest.get("dependency_only_units"):
        errors.append("report dependency-only unit list differs from manifest")
      for row in rows:
        if row["name"] not in by_name:
          registered_provider = row.get("internal") and row["name"] in manifest.get("dependency_only_units", [])
          if not row.get("generated") and row["name"] != "cmi_substitution" and not registered_provider:
            errors.append(f"unregistered behavioral case: {row['name']}")
          continue
        scenario = by_name[row["name"]]
        if row.get("dependencies", []) != scenario.get("dependencies", []):
          errors.append(f"manifest dependency mismatch: {row['name']}")
        expected_negative = scenario.get("status") == "intentionally-invalid"
        declared_status = ("intentionally-invalid/negative" if expected_negative else
                           scenario.get("status"))
        if scenario.get("status") not in {"accepted", "frontend-rejected", "intentionally-invalid"}:
          errors.append(f"unknown manifest status: {row['name']}")
        if row.get("expected_bad"):
          if scenario.get("status") == "accepted":
            errors.append(f"valid manifest case wrongly marked negative: {row['name']}")
          elif row.get("expected_status") != declared_status:
            errors.append(f"negative manifest classification differs: {row['name']}")
      if missing != expected_missing:
        errors.append("recomputed missing manifest list differs")
    if (output / "random-source-list.jsonl").is_file():
      generated_rows = [json.loads(line) for line in (output / "random-source-list.jsonl").read_text().splitlines()
                        if line.strip()]
      expected_generated = [row for row in rows if row.get("generated")]
      if [item.get("name") for item in generated_rows] != [row["name"] for row in expected_generated]:
        errors.append("generated source list differs from generated cases")
      for item, row in zip(generated_rows, expected_generated):
        source = Path(item.get("path", ""))
        if (not source.is_file() or item.get("source_sha256") != sha256(source.read_bytes()).hexdigest() or
            row.get("source") != str(source) or not isinstance(item.get("seed"), int)):
          errors.append(f"generated seed/source identity differs: {row['name']}")
    elif report.get("generated_count_requested", 0) != 0:
      errors.append("missing generated seed/source list")
  for native in report.get("native_runs", []):
    run = native.get("run", {})
    expected_native = (native.get("compile", {}).get("exit_code") == 0 and run.get("exit_code") == 0 and
                       native.get("trace") == native.get("expected") and run.get("stdout") == native.get("expected") and
                       set(native.get("programs", [])) == {"ast_evaluator", "ledger"})
    if native.get("status") != ("passed-native" if expected_native else "semantic-failure"):
      errors.append("native result is inconsistent with its actual process")
  for required in ["commands.json", "unaggregated-cases.json", "raw-primitive-counts.json", "cmi-identities.json",
                   "cmi-owner-map.json", "lambda-inventory.json", "lambda-primitives.json", "catalog-manifest.json",
                   "catalog-report.json", "catalog-summary.md"]:
    if not (output / required).is_file():
      errors.append(f"missing report input: {required}")
  required_summary = output / "catalog-summary.md"
  if required_summary.is_file() and required_summary.read_text() != summary_markdown(report):
    errors.append("summary does not match recomputation")
  if (output / "unaggregated-cases.json").is_file():
    if json.loads((output / "unaggregated-cases.json").read_text()) != rows:
      errors.append("unaggregated case rows differ from final report")
  identities_file = output / "cmi-identities.json"
  if identities_file.is_file():
    identities = json.loads(identities_file.read_text())
    errors.extend(f"CMI-reader evidence: {entry}" for entry in identities.get("errors", []))
    if report.get("cmi_artifacts") != len(identities.get("artifacts", [])):
      errors.append("reported CMI artifact count differs")
    if report.get("cmi_reader_error_count") != len(identities.get("errors", [])):
      errors.append("reported CMI reader error count differs")
    by_path = {}
    for artifact in identities.get("artifacts", []):
      path = Path(artifact.get("path", ""))
      by_path[str(path.resolve())] = artifact
      expected_sha = sha256(path.read_bytes()).hexdigest() if path.is_file() else None
      good = (path.is_file() and artifact.get("signature_reader") == "Env.read_signature" and
              artifact.get("owner_file_sha256") == expected_sha and
              re.fullmatch(r"[0-9a-f]{64}", artifact.get("owner_file_sha256", "")) and
              re.fullmatch(r"[0-9a-f]{32}", artifact.get("signature_crc", "")) and
              all(item.get("uid") for item in artifact.get("declarations", [])))
      if not good:
        errors.append(f"invalid CMI identity, digest or UID: {artifact.get('path')}")
      for imported in artifact.get("imports", []):
        if imported.get("signature_crc_matches") is False:
          errors.append(f"CMI signature CRC mismatch: {artifact.get('path')}:{imported.get('name')}")
        if imported.get("resolution") == "matched":
          owner = by_path.get(str(Path(imported.get("resolved_owner_path", "")).resolve()))
          # A self-import may be the first artifact, so use the current exact
          # artifact too; unlike module-name matching this rejects forged owners.
          if imported.get("name") == artifact.get("name") and artifact.get("path") == imported.get("resolved_owner_path"):
            owner = artifact
          if not owner or imported.get("crc") != owner.get("signature_crc"):
            errors.append(f"invalid CMI import ownership: {artifact.get('path')}:{imported.get('name')}")
    owner_file = output / "cmi-owner-map.json"
    if owner_file.is_file():
      expected_owner_map = {
        "schema": "wasm-semantic-catalog-cmi-owners-v1",
        "owners": [{key: artifact.get(key) for key in ["scenario", "name", "path", "owner_file_sha256",
                     "owner_crc", "signature_crc", "signature_reader", "declarations"]}
                   for artifact in identities.get("artifacts", [])],
        "resolved_imports": [{"consumer_path": artifact.get("path"), **imported}
                             for artifact in identities.get("artifacts", [])
                             for imported in artifact.get("imports", []) if imported.get("resolved_owner_path")]
      }
      if json.loads(owner_file.read_text()) != expected_owner_map:
        errors.append("CMI owner map differs from independent recomputation")
  if (output / "catalog-report.json").is_file():
    expected_snapshot = {key: value for key, value in report.items() if key != "cases"}
    if json.loads((output / "catalog-report.json").read_text()) != expected_snapshot:
      errors.append("catalog-report.json differs from catalog-results.json")
  aggregate_file = output / "lambda-inventory.json"
  if aggregate_file.is_file():
    expected_inventory = {
      "schema": "wasm-semantic-catalog-lambda-v1", "forms": actual_forms,
      "zero_observation_forms": [form for form in forms if not observed_nodes[form]],
      "observed_constructor_total": sum(observed_nodes.values()),
      "capture_case_count": sum(bool(row.get("lambda_inventory")) for row in rows),
      "units": [{"name": row["name"], "capture": row.get("lambda_capture_path"),
                 "inventory": str(output / row["name"] / "lambda-inventory.json")}
                for row in rows if row.get("lambda_inventory")]
    }
    if json.loads(aggregate_file.read_text()) != expected_inventory:
      errors.append("aggregate Lambda inventory differs from per-unit evidence")
  primitive_file = output / "lambda-primitives.json"
  if primitive_file.is_file():
    expected_primitives = {"printer_primitive_counts": dict(sorted(observed_primitives.items())),
                           "lambda_primitive_counts": dict(sorted(observed_lambda.items())),
                           "printer_ambiguities": {"==": "Pintcomp-or-Pphyscomp", "!=": "Pintcomp-or-Pphyscomp"},
                           "runtime_effect_primitive_counts": effect_counts}
    if json.loads(primitive_file.read_text()) != expected_primitives:
      errors.append("aggregate primitive inventory differs from recomputation")
  if report.get("universal_coverage_percent") is not None or any(
      report.get("target_execution_summary", {}).get(key) != 0
      for key in ["wasm_executions", "browser_executions", "four_host_acceptance_runs"]):
    errors.append("unsupported universal or target execution claim")
  if root is not None:
    catalog_directory = Path(root).resolve() / "test/blackbox-tests/wasm-semantic-catalog"
    source_hashes = {str(path.relative_to(catalog_directory)): sha256(path.read_bytes()).hexdigest()
                     for path in sorted(catalog_directory.rglob("*"))
                     if path.is_file() and "__pycache__" not in path.parts}
    if report.get("catalog_source_sha256") != source_hashes:
      errors.append("catalog source snapshot differs from current owned files")
    # Compare the serialized manifest with the actual current source as well as
    # the report. JSON normalization handles the manifest's Python tuples.
    from importlib.util import module_from_spec, spec_from_file_location
    def load_source(name, path):
      spec = spec_from_file_location(name, path)
      loaded = module_from_spec(spec)
      spec.loader.exec_module(loaded)
      return loaded
    try:
      source_catalog = load_source("semantic_audit_catalog", catalog_directory / "catalog.py")
      current_manifest = json.loads(json.dumps(source_catalog.manifest()))
    except (OSError, ValueError, TypeError, AttributeError) as error:
      errors.append(f"current catalog manifest cannot be loaded: {error}")
    else:
      manifest_path = output / "catalog-manifest.json"
      if not manifest_path.is_file() or json.loads(manifest_path.read_text()) != current_manifest:
        errors.append("catalog manifest snapshot differs from current catalog.py")
    checked_oracles = {}
    for oracle_path in sorted((catalog_directory / "oracles").glob("*.jsonl")):
      for line in oracle_path.read_text().splitlines():
        if line.strip():
          oracle = json.loads(line)
          if oracle["scenario"] in checked_oracles:
            errors.append(f"duplicate checked oracle: {oracle['scenario']}")
          checked_oracles[oracle["scenario"]] = oracle.get("expected", oracle.get("trace"))
    for row in rows:
      if not row.get("generated"):
        for host, evidence in row.get("javascript", {}).items():
          if evidence.get("status") == "host-unavailable":
            continue
          if row["name"] not in checked_oracles:
            errors.append(f"missing checked source oracle: {row['name']}:{host}")
          elif evidence.get("expected") != checked_oracles[row["name"]]:
            errors.append(f"stored oracle differs from checked source: {row['name']}:{host}")
    generated_rows = [row for row in rows if row.get("generated")]
    if generated_rows or report.get("generated_count_requested", 0):
      try:
        generator = load_source("semantic_audit_generator", catalog_directory / "tools/random_fixture_generator.py")
        seed = report.get("random_base_seed")
        if not isinstance(seed, int):
          raise ValueError("random base seed is not an integer")
        regenerated = generator.generate(seed, report.get("generated_count_requested", 0))
      except (OSError, ValueError, TypeError, AttributeError) as error:
        errors.append(f"generated fixtures cannot be reproduced: {error}")
      else:
        if {row["name"] for row in generated_rows} != set(regenerated):
          errors.append("generated fixture names differ from deterministic regeneration")
        for row in generated_rows:
          generated = regenerated.get(row["name"])
          if not generated:
            continue
          source = Path(row.get("source", ""))
          if not source.is_file() or source.read_text() != generated["source"]:
            errors.append(f"generated source differs from deterministic regeneration: {row['name']}")
          for host, evidence in row.get("javascript", {}).items():
            if evidence.get("status") != "host-unavailable" and evidence.get("expected") != generated["trace"]:
              errors.append(f"generated oracle differs from independent evaluator: {row['name']}:{host}")
  result = {key: report.get(key) for key in
            ("schema", "head", "branch", "raw_summary", "frontend_summary",
             "js_host_summary", "lowering_summary", "all22_type_level_forms",
             "observed_primitives", "observed_lambda_primitives", "target_execution_summary")}
  result["per_unit_inventory_files"] = sorted(str(path) for path in output.rglob("lambda-inventory.json"))
  result["errors"] = sorted(set(errors))
  result["valid"] = not result["errors"]
  if not result["valid"]:
    result["status"] = "invalid"
  return result
