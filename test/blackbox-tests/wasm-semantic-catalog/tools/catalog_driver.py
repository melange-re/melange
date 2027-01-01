#!/usr/bin/env python3
"""Non-integrated executable language-family catalog; outputs are external to git."""
import argparse
from collections import Counter
from hashlib import sha256
from importlib.util import spec_from_file_location, module_from_spec
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

sys.dont_write_bytecode = True

HERE = Path(__file__).resolve().parent.parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE / "tools"))
from cmi_inventory import read_inventory
from lambda_inventory import FORMS, inventory_file
from catalog_report import aggregate, check_existing, write_report

PIN = "dbdb2cbfdd72766e734a46c3bbdaaee9a3a6b912"
MCL = "c5a808411bd933bf42c0c0a804563452f2c193ad"
NIX = ["nix", "--offline", "develop", "--no-write-lock-file", ".?submodules=1#", "--command"]
REJECTED = {"effect_syntax", "effect_match_frontend", "effect_resume_frontend",
            "effect_reperform_frontend", "frontend_type_error"}


def module(relative):
    spec = spec_from_file_location("semantic_" + relative.replace("/", "_").replace(".", "_"), HERE / relative)
    result = module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


def save(path, value):
    Path(path).write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")


def digests(prefix):
    result = {}
    for suffix in [".js", ".cmi", ".cmj"]:
        path = prefix.with_suffix(suffix)
        if path.is_file():
            result[suffix] = {"path": str(path), "bytes": path.stat().st_size,
                              "sha256": sha256(path.read_bytes()).hexdigest()}
    return result


def title(name):
    return name[0].upper() + name[1:]


class Driver:
    def __init__(self, root, output):
        self.root, self.output = Path(root).resolve(), Path(output).resolve()
        if self.root != ROOT or not (self.root / ".git").exists():
            raise ValueError("use the exact bound checkout")
        if self.root == self.output or self.root in self.output.parents or self.output.is_symlink():
            raise ValueError("an external non-symlink output path is required")
        if self.output.exists() and any(self.output.iterdir()):
            raise ValueError("output must be empty")
        self.output.mkdir(parents=True, exist_ok=True)
        self.catalog = module("catalog.py")
        self.records = {row["name"]: row for row in self.catalog.SCENARIOS}
        self.units, self.rows, self.native = {}, [], []
        self.journal = []
        self.invocations = []
        self.inventory_failures, self.check_errors = [], []
        self.oracles = {}
        for oracle_file in sorted((HERE / "oracles").glob("*.jsonl")):
          for line in oracle_file.read_text().splitlines():
            if line.strip():
                row = json.loads(line)
                if row["scenario"] in self.oracles: raise ValueError("duplicate JS oracle")
                self.oracles[row["scenario"]] = {"trace": row}
        self.env = os.environ.copy()
        self.env["MELANGELIB"] = ":".join(str(self.root / item) for item in [
            "_build/default/jscomp/stdlib/.stdlib.objs/melange",
            "_build/default/jscomp/runtime/.js.objs/melange"])
        self.env["NODE_PATH"] = str(self.root / "node_modules")
        self.env["MELANGE_RUNTIME_ROOT"] = str(self.root)
        self.env["PYTHONDONTWRITEBYTECODE"] = "1"
        self.metadata = {"schema": "wasm-semantic-catalog-v1", "base_revision": PIN,
                         "mcl_revision": MCL, "compiler": str(self.root / "_build/default/bin/melc.exe"),
                         "catalog_source_sha256": {str(path.relative_to(HERE)): sha256(path.read_bytes()).hexdigest()
                           for path in sorted(HERE.rglob("*")) if path.is_file() and "__pycache__" not in path.parts}}
        self.compiler = Path(self.metadata["compiler"])
        self.cmi_reader = None

    def run(self, case, argv, cwd=None, timeout=120):
        argv = [str(part) for part in argv]
        cwd = self.root if argv[0] in {"nix", "git"} else Path(cwd or self.output)
        record = {"case": case, "argv": argv, "cwd": str(cwd)}
        print(case, " ".join(argv), flush=True)
        try:
            process = subprocess.run(argv, cwd=cwd, env=self.env, stdout=subprocess.PIPE,
                                     stderr=subprocess.PIPE, text=True, timeout=timeout)
            record.update(exit_code=process.returncode, stdout=process.stdout, stderr=process.stderr)
        except FileNotFoundError as error:
            record.update(exit_code=None, host_unavailable=True, error=str(error))
        except subprocess.TimeoutExpired as error:
            record.update(exit_code=None, timed_out=True, error=str(error))
        self.invocations.append(record)
        if record.get("exit_code") != 0 and case not in {"lower", "invalid"}:
            print("diagnostic:", json.dumps(record)[-1800:], flush=True)
        return record

    def prepare(self, no_build):
        for key, argv in [("head", ["git", "rev-parse", "HEAD"]),
                          ("branch", ["git", "branch", "--show-current"]),
                          ("submodule", ["git", "submodule", "status"]),
                          ("ocamlc_version", [*NIX, "ocamlc", "-version"])]:
            row = self.run("prepare-" + key, argv)
            if row.get("exit_code") != 0: raise RuntimeError("cannot verify cached environment: " + key)
            self.metadata[key] = row["stdout"].strip()
        if MCL not in self.metadata["submodule"]:
            raise RuntimeError("wrong pinned MCL")
        if "5.6.0~alpha1" not in self.metadata["ocamlc_version"]:
            raise RuntimeError("wrong OCaml version")
        ancestor = self.run("prepare-base-ancestry", ["git", "merge-base", "--is-ancestor", PIN, "HEAD"])
        if ancestor.get("exit_code") != 0:
            raise RuntimeError("HEAD is not a descendant of the pinned compiler base")
        if not no_build:
            built_toolchain = self.run("build-toolchain", [*NIX, "dune", "build", "bin/melc.exe",
                "jscomp/wasm/link/melange_wasm_link.exe", "@jscomp/stdlib/all"], timeout=600)
            if built_toolchain.get("exit_code") != 0:
                raise RuntimeError("offline compiler build failed: " + str(built_toolchain))
        if not self.compiler.is_file() or not (self.root / "node_modules/melange.js/curry.js").is_file():
            raise RuntimeError("exact cached compiler or generated JS runtime missing")
        self.metadata["hosts"] = {}
        for host in ["node", "bun"]:
            executable = shutil.which(host, path=self.env.get("PATH"))
            if executable:
                row = self.run("host-" + host, [executable, "--version"])
                self.metadata["hosts"][host] = {"path": executable, "available": row.get("exit_code") == 0,
                                                 "version": row.get("stdout", "").strip()}
            else:
                self.metadata["hosts"][host] = {"path": None, "available": False}
        tools = self.output / "tools"
        tools.mkdir()
        source = tools / "Cmi_reader.ml"
        destination = tools / "Cmi_reader.exe"
        shutil.copyfile(HERE / "tools/cmi_reader.ml", source)
        vendor = self.root / "_build/default/vendor/melange-compiler-libs"
        built = self.run("build-cmi-reader", [*NIX, "ocamlfind", "ocamlopt", "-linkpkg",
            "-package", "compiler-libs.common", "-I", str(vendor / ".melange_wrapper.objs/native"),
            "-I", str(vendor / ".melange_compiler_libs.objs/native"), str(vendor / "melange_wrapper.cmxa"),
            str(vendor / "melange_compiler_libs.cmxa"), "-o", str(destination), str(source)], timeout=180)
        if built.get("exit_code") != 0 or not destination.is_file():
            raise RuntimeError("CMI reader unavailable: " + str(built))
        self.cmi_reader = destination

    def compile_case(self, name, sources, deps=(), mode="js", extra=()):
        directory = self.output / name / mode
        directory.mkdir(parents=True, exist_ok=True)
        includes = [self.output / dep / "js" for dep in deps]
        if mode == "capture":
            (self.output / name / "capture-only").mkdir(parents=True, exist_ok=True)
        # The source basename, rather than the scenario label, is the OCaml
        # compilation-unit prefix. Keeping its case also matches generated
        # CommonJS imports on case-sensitive filesystems.
        prefix = directory / Path(sources[-1]).stem
        argv = [self.compiler, *sum((["-I", str(path)] for path in [directory, *includes, *extra]), []),
                "-o", prefix, "-w", "-a"]
        if mode == "capture":
            argv.append("--experimental-wasm-lambda-capture=" + str(self.output / name / "capture-only"))
        if mode == "lower":
            argv.append("--experimental-wasm-lowering=" + str(directory))
        argv += [str(self.root / path) for path in sources]
        return self.run(mode if mode == "js" else name + "-" + mode, argv, cwd=self.root), prefix

    def lower_targets(self, name, labels):
        directory = self.output / name / "lower"
        artifacts = {}
        for label in labels:
            cmw, wasm = directory / (label + ".cmw"), directory / (label + ".wasm")
            artifacts[label] = {"cmw_path": str(cmw), "wasm_path": str(wasm),
                                "cmw_exists": cmw.is_file(), "wasm_exists": wasm.is_file()}
            a, b = artifacts[label]["cmw_exists"], artifacts[label]["wasm_exists"]
            artifacts[label]["both_nonempty"] = a and b and cmw.stat().st_size > 0 and wasm.stat().st_size > 0
        leaks = [str(path) for pattern in ["*.cmw", "*.wasm"] for path in directory.rglob(pattern)]
        return artifacts, leaks

    def inventory(self, name, row):
        path = self.output / name / "capture-only" / (title(name) + ".lambda-capture")
        row["lambda_capture_path"] = str(path)
        if not path.is_file():
            raise ValueError("no actual lambda capture for " + name)
        result = inventory_file(path, self.root)
        save(self.output / name / "lambda-inventory.json", result)
        return result

    def execute(self, name, row, prefix):
        results = {}
        oracle = self.oracles.get(name, {}).get("trace")
        expected = oracle.get("expected", oracle.get("trace")) if isinstance(oracle, dict) else oracle
        deps = row.get("dependencies", [])
        staged = []
        for dep in deps:
            target = self.units[dep]["prefix"].with_suffix(".js")
            link = prefix.parent / target.name
            link.symlink_to(target)
            staged.append({"dependency": dep, "path": str(link), "target": str(target),
                           "target_sha256": sha256(target.read_bytes()).hexdigest()})
        row["staged_dependency_javascript"] = staged
        for host, probe in self.metadata["hosts"].items():
            if not probe["available"]:
                results[host] = {"status": "host-unavailable"}
                continue
            command = [probe["path"], "--no-warnings"]
            assertion = {"module_init_consumer": "module-init",
                         "global_category_step": "global-categories"}.get(name)
            if assertion:
                if len(deps) != 1: raise ValueError("only explicit two-unit cross-unit cases")
                command += [str(HERE / "tools/cross_unit_assert.cjs"), assertion,
                            str(self.output / deps[0] / "js"), str(prefix.parent)]
            else:
                command += [str(HERE / "tools/trace_runner.cjs"), str(prefix.with_suffix(".js")), name]
            process = self.run("js-" + host, command, cwd=self.output / name)
            try:
                observed = json.loads(process.get("stdout", ""))
            except json.JSONDecodeError:
                observed = {"invalid_trace": process.get("stdout", "")}
            passed = process.get("exit_code") == 0 and not observed.get("fatal")
            if expected is None:
                passed = False
                observed["missing_oracle"] = name
            else:
                passed = passed and observed.get("trace") == expected
            results[host] = {"status": "passed-JS" if passed else "semantic-failure",
                             "observed": observed, "expected": expected, "process": process}
        return results

    def unit(self, name, deps=(), internal=False, source=None, generated=False):
        source = source or HERE / "fixtures" / (name + ".ml")
        unit = {"name": name, "source": str(source), "dir": self.output / name}
        unit["dir"].mkdir(exist_ok=True)
        process, prefix = self.compile_case(name, [source], deps)
        unit["prefix"] = prefix
        unit["source"] = str(source)
        unit["js"] = process
        row = {"name": name, "source": str(source), "dependencies": list(deps),
               "frontend": process, "generated": generated, "internal": internal}
        unit["row"] = row
        self.units[name] = unit
        if process.get("exit_code") != 0:
            row["status"] = "host-unavailable" if process.get("host_unavailable") else "semantic-failure"
            if name not in REJECTED:
                self.check_errors.append("unexpected frontend rejection: " + name)
            self.rows.append(row)
            return row
        row["frontend_accepted"] = True
        initial = digests(prefix)
        if set(initial) != {".js", ".cmi", ".cmj"}:
            self.check_errors.append("incomplete ordinary artifacts: " + name)
        row["original_artifact_digests"] = initial
        if not internal:
            row["javascript"] = self.execute(name, row, prefix)
        row["capture_process"], _ = self.compile_case(name, [source], deps, "capture", [self.output / name / "capture"])
        row["ordinary_unchanged_after_capture"] = digests(prefix) == initial
        try:
            row["lambda_inventory"] = self.inventory(name, row)
        except (OSError, ValueError, TypeError, IndexError) as error:
            row["inventory_error"] = str(error)
            self.inventory_failures.append(name)
            self.check_errors.append(f"capture inventory {name}: {error}")
        self.units[name]["inventory"] = row.get("lambda_inventory")
        lower, _ = self.compile_case(name, [source], deps, "lower", [self.output / name / "lower"])
        artifacts, target_paths = self.lower_targets(name, [name, *deps])
        row["private_lowering"], row["wasm_artifacts"] = lower, artifacts
        row["artifact_summary"] = {key: value["both_nonempty"] for key, value in artifacts.items()}
        all_present = all(value["both_nonempty"] for value in artifacts.values())
        success = lower.get("exit_code") == 0 and all_present
        unsupported = lower.get("exit_code") not in (0, None) and not target_paths
        row["lowering_status"] = ("private-artifact" if success else "valid-unsupported" if unsupported else
                                  "host-unavailable" if lower.get("exit_code") is None else "semantic-failure")
        row["target_artifact_paths"] = target_paths
        row["ordinary_js_cmj_cmi_unchanged"] = digests(prefix) == initial
        row["artifacts_unchanged"] = row["ordinary_js_cmj_cmi_unchanged"]
        row["spurious_or_missing_artifacts"] = ([] if success else
            (["missing-or-incomplete:" + key for key, value in artifacts.items() if not value["both_nonempty"]]
             if lower.get("exit_code") == 0 else target_paths))
        if internal:
            if (row.get("inventory_error") or row["capture_process"].get("exit_code") != 0 or
                row["lowering_status"] == "semantic-failure"):
                self.check_errors.append("internal provider capture/lower unavailable: " + name)
                row["status"] = "semantic-failure"
            else:
                row["status"] = "skipped"
                row["status_reason"] = "dependency-only; consumer supplies behavioral oracle"
        else:
            statuses = [item["status"] for item in row["javascript"].values()]
            if "semantic-failure" in statuses:
                row["status"] = "semantic-failure"
                self.check_errors.append("JS mismatch: " + name)
            elif "host-unavailable" in statuses:
                row["status"] = "host-unavailable"
            elif row.get("inventory_error") or row.get("lowering_status") in {"semantic-failure", "host-unavailable"}:
                row["status"] = row.get("lowering_status") if row.get("lowering_status") == "host-unavailable" else "semantic-failure"
            else:
                row["status"] = "valid-unsupported" if row["lowering_status"] == "valid-unsupported" else "passed-JS"
            if not row["ordinary_js_cmj_cmi_unchanged"] or not row["ordinary_unchanged_after_capture"]:
                row["status"] = "semantic-failure"
                self.check_errors.append("artifact changed: " + name)
        self.rows.append(row)
        return row

    def invalid(self, name):
        process, _ = self.compile_case(name, [HERE / "fixtures" / (name + ".ml")], mode="capture")
        expected = name in REJECTED and process.get("exit_code") != 0 and not process.get("host_unavailable")
        diagnostic = re.sub(r"\x1b\[[0-9;]*m", "", process.get("stderr", "").strip())
        marker = {"effect_syntax": "Syntax error",
                  "effect_match_frontend": "Unknown builtin primitive %match",
                  "effect_resume_frontend": "Stdlib__Effect, which is missing",
                  "effect_reperform_frontend": "Stdlib__Effect, which is missing",
                  "frontend_type_error": "This constant has type string"}.get(name)
        expected = expected and bool(diagnostic) and marker in diagnostic
        row_diag = {"expected_diagnostic": marker}
        files = [path for pattern in ["*.wasm", "*.cmw", "*.lambda-capture"] for path in (self.output / name).rglob(pattern)]
        expected_status = self.records[name]["status"]
        if expected_status == "intentionally-invalid":
            expected_status = "intentionally-invalid/negative"
        row = {"name": name, "status": expected_status if expected else "semantic-failure",
               "frontend": process, "expected_bad": True, "expected_status": expected_status,
               "expected_diagnostic_satisfied": expected, "diagnostic_plain": diagnostic, **row_diag,
               "artifacts_absent": not files, "unexpected_target_artifacts": [str(path) for path in files]}
        if not expected or files: self.check_errors.append("invalid fixture invariant failed: " + name)
        self.rows.append(row)

    def copied_cmi_negative(self):
        """An actual mixed CMI/CMJ substitution, only below a fresh external directory."""
        base = self.output / "cmi-substitution-negative"
        base.mkdir(exist_ok=True)
        provider_prefix = {}
        provider_digests = {}
        for variant in ["v1", "v2"]:
            directory = base / variant
            directory.mkdir()
            source = base / (variant + ".ml")
            shutil.copyfile(HERE / "fixtures" / f"cmi_provider_{variant}.ml", source)
            prefix = directory / "Owner_forge"
            argv = [self.compiler, "-I", directory, "-o", prefix, "-w", "-a", source]
            result = self.run("negative-provider-" + variant, argv, cwd=self.root)
            provider_prefix[variant] = prefix
            provider_digests[variant] = digests(prefix)
            if result.get("exit_code") != 0:
                self.check_errors.append("CMI negative provider did not compile: " + variant)
        def copy_provider(directory, suffixes, version="v1"):
            directory.mkdir(parents=True, exist_ok=True)
            for suffix in suffixes:
                shutil.copyfile(provider_prefix[version].with_suffix(suffix), directory / ("Owner_forge" + suffix))
        good = base / "baseline"
        copy_provider(good, [".cmi", ".cmj", ".js"])
        baseline, prefix = self.compile_case("cmi-substitution-negative/baseline",
            [HERE / "fixtures/cmi_substitution_consumer.ml"], mode="js", extra=[good])
        ordinary = digests(prefix)
        mixed = base / "mixed"
        copy_provider(mixed, [".cmi", ".cmj", ".js"])
        shutil.copyfile(provider_prefix["v2"].with_suffix(".cmi"), mixed / "Owner_forge.cmi")
        process, _ = self.compile_case("cmi-substitution-negative/rejected",
            [HERE / "fixtures/cmi_substitution_consumer.ml"], mode="capture", extra=[mixed])
        lower, _ = self.compile_case("cmi-substitution-negative/rejectedLower",
            [HERE / "fixtures/cmi_substitution_consumer.ml"], mode="lower", extra=[mixed])
        leaks = [str(p) for p in base.rglob("*.cmw")] + [str(p) for p in base.rglob("*.wasm")]
        capture_leaks = [str(p) for p in base.rglob("*.lambda-capture")]
        accepted = baseline.get("exit_code") == 0 and set(ordinary) == {".js", ".cmi", ".cmj"}
        diagnostic = re.sub(r"\x1b\[[0-9;]*m", "", process.get("stderr", ""))
        rejected = process.get("exit_code") not in (0, None) and lower.get("exit_code") not in (0, None)
        mismatch_diagnostic = "The constant" in diagnostic and "float" in diagnostic
        negative = rejected and mismatch_diagnostic and not leaks and not capture_leaks
        identities = read_inventory(self.root, self.cmi_reader,
            {**provider_prefix, "mixed": mixed / "Owner_forge"}, self.output)
        by_variant = {item["scenario"]: item for item in identities.get("artifacts", [])}
        changed_interface = ({"v1", "v2", "mixed"} <= set(by_variant) and
            by_variant["v1"].get("signature_crc") != by_variant["v2"].get("signature_crc") and
            by_variant["mixed"].get("signature_crc") == by_variant["v2"].get("signature_crc"))
        preserved = digests(prefix) == ordinary and all(digests(provider_prefix[v]) == provider_digests[v] for v in provider_prefix)
        passed = accepted and negative and changed_interface and preserved and not identities["errors"]
        row = {"name": "cmi_substitution", "status": "intentionally-invalid/negative" if passed else "semantic-failure",
               "frontend": process, "negative_process": lower, "valid_frontend": baseline,
               "expected_bad": True, "expected_status": "intentionally-invalid/negative",
               "original_CMI_modified": not preserved, "provider_artifacts_unchanged": preserved,
               "ordinary_js_cmj_cmi_unchanged": digests(prefix) == ordinary,
               "incompatible_signature_crcs": changed_interface,
               "diagnostic_plain": diagnostic, "mismatch_diagnostic_satisfied": mismatch_diagnostic,
               "artifact_leaks": leaks, "capture_leaks": capture_leaks,
               "provider_cmi_identities": identities,
               "goal": "real mismatch in isolated copy, never a normal successful CMW or forge"}
        self.rows.append(row)
        if not passed: self.check_errors.append("isolated CMI substitution invariant failed")
        save(self.output / "cmi-negative-details.json", row)

    def native_checks(self):
        directory = self.output / "native-oracle"
        directory.mkdir()
        args = []
        for fixture, source in [("ast_evaluator", "Ast_evaluator"), ("ledger", "Ledger")]:
            path = directory / (source + ".ml")
            shutil.copyfile(HERE / "fixtures" / (fixture + ".ml"), path)
            args.append(path)
        check = directory / "Native_checks.ml"
        shutil.copyfile(HERE / "tools/native_checks.ml", check)
        args.append(check)
        exe = directory / "native-checks.exe"
        compile_result = self.run("native-build", [*NIX, "ocamlopt", "-I", directory, "-w", "-a", "-o", exe, *args], timeout=180)
        execute = self.run("native-run", [exe], cwd=directory) if exe.is_file() else {"status": "not-run"}
        result = {"name": "typed_full_programs", "compile": compile_result, "run": execute,
                  "programs": ["ast_evaluator", "ledger"],
                  "trace": execute.get("stdout", ""), "expected": "native typed AST/ledger assertions passed\n",
                  "scope": "tiny assertion program for full typed AST evaluator and mutable/immutable ledger"}
        result["status"] = "passed-native" if execute.get("exit_code") == 0 and execute.get("stdout") == result["expected"] else "semantic-failure"
        if result["status"] == "semantic-failure": self.check_errors.append("native typed-program assertions failed")
        self.native.append(result)

    def run_corpus(self, selected, generated, seed):
        for record in self.catalog.SCENARIOS:
            name = record["name"]
            if name in self.catalog.INTERNAL_UNITS or name not in selected or record.get("generated"): continue
            if record["status"] == "accepted":
                for dep in record.get("dependencies", []):
                    if dep not in self.units: self.unit(dep, internal=True)
                self.unit(name, record.get("dependencies", []))
            else:
                self.invalid(name)
        if generated:
            generated_records = module("tools/random_fixture_generator.py").generate(seed, generated)
            with (self.output / "random-source-list.jsonl").open("w") as source_list:
                for name, record in generated_records.items():
                    path = self.output / "generated-sources" / (name + ".ml")
                    path.parent.mkdir(exist_ok=True)
                    path.write_text(record["source"])
                    source_list.write(json.dumps({"name": name, "path": str(path), "trace": record["trace"],
                        "source_sha256": sha256(record["source"].encode()).hexdigest(), "seed": record["seed"]}, sort_keys=True) + "\n")
                    self.oracles[name] = {"trace": record["trace"]}
                    self.unit(name, generated=True, source=path)
        if selected == {row["name"] for row in self.catalog.SCENARIOS}:
            self.copied_cmi_negative()
            self.native_checks()

    def complete(self):
        save(self.output / "commands.json", self.invocations)
        save(self.output / "unaggregated-cases.json", self.rows)
        return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--no-build", action="store_true")
    parser.add_argument("--generated", type=int, default=0)
    parser.add_argument("--seed", type=int, default=20270101)
    parser.add_argument("--case", action="append")
    parser.add_argument("--check-existing-output", action="store_true")
    args = parser.parse_args()
    if args.generated < 0: parser.error("--generated must not be negative")
    if args.check_existing_output:
        result = check_existing(args.output, FORMS, inventory=inventory_file, root=args.root)
        print(json.dumps(result, indent=2, sort_keys=True))
        return 0 if result.get("valid") else 1
    driver = Driver(args.root, args.output)
    names = {row["name"] for row in driver.catalog.SCENARIOS}
    selected = {name.strip() for item in (args.case or []) for name in item.split(",") if name.strip()} if args.case else names
    if not selected <= names: parser.error("unknown case")
    driver.prepare(args.no_build)
    try:
        driver.run_corpus(selected, args.generated, args.seed)
        identities = read_inventory(driver.root, driver.cmi_reader,
            {key: value["prefix"] for key, value in driver.units.items()}, driver.output)
        meta = dict(driver.metadata)
        meta["selection"] = "explicit-subset" if args.case else "full-first-corpus"
        meta["manifest_scenarios"] = [row["name"] for row in driver.catalog.SCENARIOS]
        meta["dependency_only_units"] = list(driver.catalog.INTERNAL_UNITS)
        meta["oracles"] = [str(path) for path in sorted((HERE / "oracles").glob("*.jsonl"))]
        meta["random_base_seed"] = args.seed
        meta["generated_count_requested"] = args.generated
        save(driver.output / "catalog-manifest.json", driver.catalog.manifest())
        result = aggregate(driver.rows, driver.native, identities, meta, FORMS, driver.inventory_failures)
        result["self_check_errors"].extend(driver.check_errors)
        result["self_check_errors"] = sorted(set(result["self_check_errors"]))
        save(driver.output / "catalog-results.json", result)
        save(driver.output / "cmi-identities.json", identities)
        save(driver.output / "cmi-owner-map.json", {
            "schema": "wasm-semantic-catalog-cmi-owners-v1",
            "owners": [{key: artifact.get(key) for key in ["scenario", "name", "path", "owner_file_sha256",
                         "owner_crc", "signature_crc", "signature_reader", "declarations"]}
                       for artifact in identities.get("artifacts", [])],
            "resolved_imports": [{"consumer_path": artifact.get("path"), **imported}
                                 for artifact in identities.get("artifacts", [])
                                 for imported in artifact.get("imports", []) if imported.get("resolved_owner_path")]
        })
        save(driver.output / "lambda-inventory.json", {
            "schema": "wasm-semantic-catalog-lambda-v1",
            "forms": result["all22_type_level_forms"],
            "zero_observation_forms": result["zero_observation_forms"],
            "observed_constructor_total": result["observed_constructor_total"],
            "capture_case_count": result["capture_case_count"],
            "units": [{"name": row["name"], "capture": row.get("lambda_capture_path"),
                       "inventory": str(driver.output / row["name"] / "lambda-inventory.json")}
                      for row in driver.rows if row.get("lambda_inventory")]
        })
        save(driver.output / "lambda-primitives.json", {
            "printer_primitive_counts": result["observed_primitives"],
            "lambda_primitive_counts": result["observed_lambda_primitives"],
            "printer_ambiguities": result["printer_ambiguities"],
            "runtime_effect_primitive_counts": result["runtime_effect_primitive_counts"],
        })
        write_report(driver.output, result)
        save(driver.output / "raw-primitive-counts.json", {
            "printer_primitive_counts": result["observed_primitives"],
            "lambda_primitive_counts": result["observed_lambda_primitives"],
            "note": "Printlambda spellings are preserved; ambiguous ==/!= are not guessed to be integer or physical comparison."})
        print(json.dumps({key: result.get(key) for key in ["raw_summary", "lowering_summary", "frontend_summary",
            "js_host_summary", "all22_type_level_forms", "self_check_errors"]}, indent=2, sort_keys=True))
        driver.complete()
        return 0 if not result["self_check_errors"] else 1
    finally:
        driver.complete()


if __name__ == "__main__":
    raise SystemExit(main())
