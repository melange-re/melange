# Candidate fixture investigation

This directory is evidence about a rejected prototype. It is not a Dune
executable, a test input, or a host certification. Emission and host tests are
`../test_emit.ml`, `../writer_contract.ml`, and `../writer_acceptance.*`.

## Base and intended edits

`git ls-tree -r --name-only a21687dda25d2d181b0a3ff56c845a1ae9cf5ee2 -- jscomp/wasm/emit`
produces no entries: there is no prior source or baseline diff within this
path. The worktree initially contained only that base, on
`warp/melange-wasm-b-emit`; the vendor pin remained
`c5a808411bd933bf42c0c0a804563452f2c193ad`.

My first transient generator skeleton was completed through `write_file`.
Its intended expansion included recursive data, function/tail calls, and a
two-unit final-EH shape. I then overwrote it wholesale in the registered tool
call identified below, changed the builder type API to avoid an unused-label
warning, added function reservations for recursive and qualified-tail paths,
and added separate `writer_acceptance.ml` / `writer_acceptance.mjs` tests to
replace the candidate interface. I intentionally kept the candidate intact
while diagnosing the reported discrepancy, then retired it by removing its
Dune executable/rule/route and eventually its root source. The preserved
`.txt` files are the evidence copies; no failed source was used as a generated
host artifact.

## Producing process and timing: confirmed registered tool calls

The producer is a synchronous River Pilot `functions.write_file` tool process
in this thread, **not** a delayed Dune, formatter, watcher, or other
unregistered process. The exception investigation established this from the
thread `read_thread view=transcript` result rather than from a report by a
worker. The call's `startedAt`, `completedAt`, and full content are recorded
there. Its payload reproduces the exact preserved source after the subsequent
edit; see the hashes below.

| Operation | Tool call ID | Started (UTC) | Completed (UTC) | Result and evidence |
| --- | --- | --- | --- | --- |
| Initial transient `write_file` | `call_6b35f0974280_1` | 2026-12-31 06:05:12.034 | 2026-12-31 06:05:13.769 | 672-byte skeleton; `initial-gen_fixtures.ml.txt` |
| Full candidate `write_file` | `call_6b35f17d3543_0` | 2026-12-31 06:09:13.204 | 2026-12-31 06:09:34.301 | 15,414 bytes; `intent-to-candidate.diff` |
| Recorded `edit_file` removes `~label` | `call_6b35f1d611d8_0` | 2026-12-31 06:10:30.865 | 2026-12-31 06:10:31.078 | 15,407-byte candidate; `candidate-gen_fixtures.ml.txt` |

The original seven-byte `add label value = Builder.add_type builder ~label value`
expression became `add label value = Builder.add_type builder value` because the
unused `label` warning was treated as an error. This is the only intentional
candidate content edit between those two timestamps. There is no evidence of
unattributed modification of this candidate. `hashes.txt` records the same
call IDs, UTC times, and digest match.

## Hash and command records

SHA-256 (macOS `/usr/bin/shasum -a 256 COMMAND`, with no repository-wide
format or reset):

- skeleton:
  `a415747b79b2f4ff9545b879b37e6715d845601170af1a5faa2b2fe2a3da90d2`;
- reconstructed full overwrite, before the seven-byte edit:
  `726939779d1a93f4123a0629bc6240fb12a4d9beb392efcb125aa626a83f68a5`;
- reconstructed/observed candidate after that edit:
  `61818b0258745ba70747bf90dcfd1cb51c3bf566371645ecf7c535c4740fc05a`;
- candidate host script:
  `244bf37101714873d22dd03c13685113e5db2ff4eb8c194c5d95954fef6dc98c`;
- pre-retirement Dune source: `dune-before-retirement.txt` (its hash is
  printed by the command below).

Reproduction checks, avoiding generated files as the evidence source:

```sh
# The candidate itself is preserved exactly; its retired duplicate is identical.
cmp jscomp/wasm/emit/candidate-history/candidate-gen_fixtures.ml.txt \
    jscomp/wasm/emit/candidate-history/retired-gen_fixtures.ml.txt
shasum -a 256 jscomp/wasm/emit/candidate-history/*
# An empty baseline is a fact, not a reconstructed diff:
git ls-tree -r --name-only a21687dda25d2d181b0a3ff56c845a1ae9cf5ee2 \
  -- jscomp/wasm/emit
```

The reconstruction used the local read-only transcript record's `input.path`
and `input.content` for the registered full `write_file` call, wrote that sole
UTF-8 payload to a new path under a `mktemp`-created staging directory, and
performed the sole seven-byte edit in Python. No automatic generator emitted
that file. A local shell reproducibility record is not claimed as an external
process inventory beyond the registered tool and process history inspected.
The authoritative process evidence is the executed tool call itself: River
Pilot creates/overwrites the supplied path with UTF-8 bytes synchronously.
No `--offline` restriction, dependency, or checkout boundary was changed.

## Failed command, retained, and candidate limit

Before the Dune route was retired, from the repository root:

```sh
nix --offline develop --no-write-lock-file '.?submodules=1#' --command \
  dune exec jscomp/wasm/emit/gen_fixtures.exe -- \
  candidate-history/rejected-a.wasm candidate-history/rejected-b.wasm
```

It compiled, then failed with status 2 before host startup:

```
Fatal error: exception Failure("writer rejected generated fixture: function 12 defaults: instruction 12: operand type mismatch: expected ref null type 0, got ref non-null type 2")
```

The exact observed Nix greeting/compiler output, failure, and command are in
`reproducer.stderr`. The root output paths in later probes were instead under
`_build/default/jscomp/wasm/emit/`; neither failure was used as host evidence.
Because the failure is one typed-default constructor shape in a superseded
prototype, fixing that prototype is not a prerequisite for validating the new
coherent AST-built two-unit suite. Its invalid/rejected status is retained,
not hidden or upgraded to a successful test.

`dune-before-retirement.txt` preserves the obsolete rule path and its
`--experimental-wasm-exnref` Bun/Node switches. The exact pinned Node rejects
that switch before loading JavaScript (exit 9, `bad option`). The active Dune
rules contain only `writer_acceptance.*` and the standalone emitter unit test,
and invoke the exact Node/Bun executables without that switch.

## Residual risk

This resolves the candidate provenance. It does not prove that no filesystem
writer anywhere affects the machine, nor claim an exhaustive OS-level audit
(e.g. no closed-source application history). A successful transient `git
status`/`worktrees` inspection and the checked-in hashes are the bounded
worktree/process audit performed. All current emitter sources were fresh-read
and strictly compiled before final acceptance. Any subsequent SHA change to
authoritative source, preserved candidate, or test input invalidates this
reproduction record until revalidated; the emitted Wasm must never be trusted
merely because an engine previously accepted a similarly named fixture.
