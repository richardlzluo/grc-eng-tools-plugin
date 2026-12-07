---
name: opa
description: Use Open Policy Agent (the `opa` CLI) to write Rego policies, especially compliance checks that map to controls, evaluate them against JSON/YAML evidence or config (`opa eval`, `opa exec`), unit-test them with coverage (`opa test`), gate CI on violations with the right exit codes, check, format and migrate Rego v0 to v1 (`opa check`, `opa fmt`), type-check input with JSON Schema, read rule annotations (`opa inspect -a`), and build or sign bundles (`opa build`, `opa sign`). Use whenever a task mentions OPA, Rego, `.rego` files, policy-as-code with OPA, deny/violation rules, or an OPA bundle or server.
argument-hint: "[what to do, e.g. 'test the policies in ./policy with coverage']"
allowed-tools: Bash(bash ${CLAUDE_SKILL_DIR}/scripts/opa-env.sh*), Bash(opa version*), Bash(opa * --help*), Bash(opa check *), Bash(opa test *), Bash(opa inspect *), Bash(opa parse *), Bash(opa deps *), Bash(opa capabilities*)
---

# OPA (Open Policy Agent)

Written against **OPA 1.21.4, Rego v1**. In OPA 1.x, v1 syntax is the default. v0 syntax is accepted only with `--v0-compatible`.

If the user typed `/opa:opa <request>`, treat `$ARGUMENTS` as the task.

## 1. Check the environment first

```bash
bash ${CLAUDE_SKILL_DIR}/scripts/opa-env.sh [dir]
```

It reports the `opa` binary, its version and Rego version, then scans `[dir]` (default: current directory). It counts policy and test files, lists packages, finds bundle `.manifest` files and data files, notes JSON/YAML files that sit next to `.rego` files (see rule 4), and runs `opa check`. If the check fails with `` `if` keyword is required``, the code is v0 Rego (see rule 7).

If `opa` is missing, don't install it yourself. Point the user to https://www.openpolicyagent.org/docs/#1-download-opa (a single static binary, or `brew install opa`).

## 2. Core loop

```bash
opa check --strict policy/                  # parse + compile; silent on success
opa fmt -l policy/                          # list files that need formatting; -w to fix
opa test policy/ -v                         # run test_* rules
opa test policy/ --coverage --threshold 90  # exits 2 if coverage < 90%
opa eval -d policy/ -i input.json -f pretty 'data.<pkg>.deny'
```

Write policies in v1 syntax: `deny contains msg if { … }`, `allow if { … }`, `some x in coll`, `default allow := false`. For compliance-style policies (violation objects carrying control IDs from `# METADATA` annotations, input schemas, test layout), read `${CLAUDE_SKILL_DIR}/references/writing-policies.md` before writing.

## 3. Rules that prevent most failures (all observed with 1.21.4)

1. **Exit codes.** 0 means success. 1 means a `--fail*` condition was triggered, or `opa check` found errors. 2 means an evaluation or load error. It also covers, for `opa test`, a failing test, a missed `--threshold`, or skipped `todo_` tests without `-z`; and for `opa fmt --fail`, a file that needs formatting. Load and parse errors put `{"errors":[…]}` on stdout with `-f json`.
2. **CI gates with `opa eval`.** `--fail` exits 1 only when the result is **undefined**. `--fail-defined` exits 1 when it is **defined**. A value of `false` or `[]` is still defined. So:
   - `--fail-defined 'data.pkg.deny'` **always fails**, because an empty set is defined. Use `--fail-defined 'data.pkg.deny[_]'`.
   - `--fail 'data.pkg.allow'` **never fails** when `allow` has a `default` of false. A lone comparison like `'data.pkg.allow == true'` also just returns `false`. Use unification: `--fail 'data.pkg.allow = true'`.
   - A typo in the query path gives `{}` with exit 0 unless `--fail` is set.
3. **`opa exec` decisions are slash paths without `data`**: `--decision compliance/aws/s3/deny`. A dotted `data.compliance…` path is silently undefined (`opa_undefined_error` in the result, exit 0). Without `--decision`, exec queries `/system/main`. Exec takes the policy only via `-b` (no `-d`), and reads every `.json`/`.yaml` under the input paths (other files are skipped). For a set-valued decision, gate with `--fail-non-empty`, since `--fail-defined` fails even on `[]`.
4. **`-d <dir>` and `opa test <dir>` load every `.rego`, `.json` and `.yaml` file under the directory as policy or data.** Input or evidence files kept in the policy tree get merged into `data`, and two with the same top-level key fail with `merge error`. Keep inputs outside the policy directory, or pass `--ignore`. In a directory, data files are rooted by their path: `<root>/a/b/data.json` becomes `data.a.b`.
5. **Rule conflicts are runtime errors.** A complete rule (`x := …`) that produces two different values exits 2 with `eval_conflict_error: complete rules must not produce multiple outputs`. Use `contains` (a set) or make the bodies mutually exclusive.
6. **`not deny[_]` is an error**: `rego_unsafe_var_error: var _ is unsafe`. Write `count(deny) == 0`.
7. **v0 → v1 migration.** `opa fmt`/`opa check` reject v0 with `` `if` keyword is required before rule body`` / `` `contains` keyword is required for partial set rules``. To convert:
   ```bash
   opa fmt --v0-v1 -w file.rego             # rewrite into syntax valid in both v0 and v1 (adds `import rego.v1`)
   opa fmt --drop-v0-imports -w file.rego   # then drop `import rego.v1`; ignored when formatting stdin
   opa check file.rego                      # catches what fmt can't fix, e.g. `not deny[_]`
   ```
   To run v0 policies as they are, pass `--v0-compatible`. Don't mix the two syntaxes in one load.
8. **Schemas catch input typos that `opa check` misses.** `opa check -s schema.json policy/` type-checks `input` refs (`undefined ref: input.bucket … want (one of): ["buckets"]`). `# METADATA` `schemas:` annotations are enforced **only when `-s <dir>` is passed**. Without it they are silently ignored.
9. **`opa build` paths.** The archive keeps paths as given, so absolute paths end up inside the bundle. Run `opa build` from the project root with relative paths. Test files are included unless you pass `--ignore '*_test.rego'`. Default output is `./bundle.tar.gz`.
10. **Server API**: `POST /v1/data/<pkg path with slashes>` with body `{"input": …}`. A body without the `input` wrapper returns an empty result plus an `api_usage_warning`, which looks like "no violations". An undefined path returns `{}`. Don't start a long-running server (`opa run -s`) unless the user asks.
11. **`print()`** output goes to stderr in `eval`, and appears under the test name in failing `opa test` output. Add `--var-values` to `opa test` to see the values of the failing expression.

## 4. Reference files

- `${CLAUDE_SKILL_DIR}/references/commands.md`: every command and its key flags in 1.21.4.
- `${CLAUDE_SKILL_DIR}/references/writing-policies.md`: Rego v1 compliance patterns, annotations and `rego.metadata.rule()`, schemas, tests and coverage, debugging.
- `${CLAUDE_SKILL_DIR}/references/ci-and-bundles.md`: exit-code recipes for CI, `opa exec` over many evidence files, bundles (layout, `.manifest`, build, sign, inspect), server mode.

## 5. Reporting back

List the commands you ran and their exit codes, the violations found (with their control IDs where the policy provides them), and test pass/fail counts and coverage. If a gate passed, say which query and flag made it pass, so the user can see it isn't one of the always-pass forms from rule 2.
