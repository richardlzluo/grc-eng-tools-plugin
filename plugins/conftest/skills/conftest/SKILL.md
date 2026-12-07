---
name: conftest
description: Use conftest to test structured configuration files (Terraform/HCL, Kubernetes YAML, Dockerfiles, JSON, YAML, TOML, INI, CUE, Jsonnet, CycloneDX/SPDX SBOMs and more) against Rego policies, especially compliance guardrails that map to controls. Covers writing `deny`/`warn`/`violation` rules and exceptions, running `conftest test` with the right namespaces, data and exit codes, unit-testing policies with `conftest verify` and `parse_config`, inspecting how a file is parsed (`conftest parse`), CI output (JSON, SARIF, JUnit, GitHub, Azure DevOps), formatting, generating policy docs, and sharing policies with `conftest pull`/`push`. Use whenever a task mentions conftest, policy checks on config files or IaC with Rego, a `policy/` directory of deny/warn rules, or `conftest.toml`.
argument-hint: "[what to do, e.g. 'check ./infra Terraform against the policies in ./policy']"
allowed-tools: Bash(bash ${CLAUDE_SKILL_DIR}/scripts/conftest-env.sh*), Bash(conftest --version*), Bash(conftest -v*), Bash(conftest * --help*), Bash(conftest parse *), Bash(conftest verify*), Bash(conftest fmt --check *)
---

# conftest

Written against **conftest 0.71.1** (bundled OPA 1.21.1, Rego v1 by default; `--rego-version v0` for old policies).

If the user typed `/conftest:conftest <request>`, treat `$ARGUMENTS` as the task.

## 1. Check the environment first

```bash
bash ${CLAUDE_SKILL_DIR}/scripts/conftest-env.sh [dir]
```

It reports the binary and version, any `conftest.toml`/`conftest.yaml` and `CONFTEST_*` environment variables (both silently change defaults), the policy directory, the packages (namespaces) found and which hold `deny`/`warn`/`violation` rules, test files, and JSON/YAML in the policy directory (not loaded as data without `-d`). It also flags boolean `deny if` rules (rule 3).

If `conftest` is missing, don't install it yourself. Point the user to https://www.conftest.dev/install/ (`brew install conftest`, a release binary, or the `openpolicyagent/conftest` image).

## 2. Core loop

```bash
conftest parse infra/main.tf                       # see the exact input shape before writing rules
conftest verify -p policy                          # unit tests (*_test.rego)
conftest test -p policy infra/ k8s/                # files or directories; default -p is ./policy
conftest test -p policy --all-namespaces -o json infra/
conftest fmt --check policy                        # exit 1 if unformatted; `conftest fmt policy` rewrites in place
```

Rules are **sets**: `deny contains msg if { … }`. Name them `deny`, `violation` or `warn`, optionally with `_<id>` (`deny_s3_public`, `warn_missing_owner_tag`). For compliance rules return an object, `{"msg": …, "controls": ["SC-28"], …}`. Extra fields come through as `metadata` in `-o json`. Read `${CLAUDE_SKILL_DIR}/references/writing-policies.md` before writing policies: it covers input shapes per parser, exceptions, data, `--combine` and unit tests.

## 3. Rules that prevent most failures (all observed with 0.71.1)

1. **Exit codes.** `test`: 0 means no failures (warnings are fine), 1 means at least one `deny`/`violation`. With `--fail-on-warn`: 0 clean, 1 warnings only, 2 failures. **Every error also exits 1**: a parse error, missing policy dir, unknown file type, or bad rule shape. So with `--fail-on-warn`, 1 can mean an error as well as warnings. Errors print `Error: …` to stderr and nothing to stdout, even with `-o json`. `--no-fail` forces 0 for findings but **not** for errors.
2. **Namespaces.** Only package `main` is checked by default. Rules in any other package are skipped, and a mistyped `-n` gives **`0 tests … exit 0`**. Use `-n <pkg>` (repeatable, globs like `'k8s.*'`) or `--all-namespaces`. Treat `0 tests` as a misconfiguration, never as a pass. The same goes for `conftest verify`, which reports `0 tests` and exits 0 when it finds no `test_` rules.
3. **Only set rules count.** A boolean `deny if { … }` that fires is reported as **passed**. So is a complete rule like `deny := "x" if …`. Use `deny contains msg if`. A rule that returns an object without a string `msg` field errors with `"msg" field must be present and a string`. A set element that is neither a string nor an object (for example a number) is silently dropped.
4. **Rules don't know the file type.** Every input file goes through every rule in the selected namespaces. A Terraform rule run against a Kubernetes file just doesn't match, so it counts as passed. Separate policies by package (`package terraform.aws`, `package k8s`) and run each against its own files with `-n`. Or guard each rule (`input.kind == "Deployment"`, `input.resource.aws_s3_bucket`).
5. **Data isn't loaded from `-p`.** JSON/YAML next to the `.rego` files is ignored unless you also pass `-d <path>`. Without it, `data.x` is undefined and rules quietly don't fire. Under a `-d` directory, the file's path becomes keys: `-d dataroot` with `dataroot/sub/dir/list.yaml` gives `data.sub.dir.<keys>`. A single `-d file.yaml` is merged at `data.<keys>`.
6. **Input shapes are parser-specific**, so run `conftest parse` first. HCL2 blocks are **lists** (`input.resource.aws_s3_bucket.<name>[0]`, iterate with `some b in input.resource.aws_s3_bucket[name]`). References stay strings (`"${aws_s3_bucket.logs.id}"`). Plan JSON (`terraform show -json`) is a different shape. Multi-document YAML is tested **one document at a time**, while `conftest parse` shows it as an array. A Dockerfile is a list of `{"Cmd": "from", "Value": [...], …}` (lower-case `Cmd`). Types are detected by extension or name (`Dockerfile`, `Jenkinsfile`). Directory walks **skip** unknown types silently, but naming one explicitly errors with `unknown parser`, so pass `--parser <name>`. Stdin (`-`) is parsed as YAML unless `--parser` is set.
7. **Exceptions** are `exception contains rules if { …; rules := ["s3_public"] }` in the same namespace. They exempt `deny_s3_public`, `violation_s3_public` **and `warn_s3_public`**. An exception skips *every* result of that rule for the matching input file or document, not just one resource, and `""` exempts the bare `deny`/`violation`/`warn`. The output shows only the query (`EXCP - … data.main.exception[_][_] == "s3_public"`) and counts it under `exceptions`. Record the justification in a comment.
8. **Silent built-in errors.** A failing built-in (`to_number("web")`, `parse_config` on bad text, `http.send`) makes the expression undefined, so the rule silently doesn't fire. Add `--show-builtin-errors` in CI and when debugging tests that use `parse_config*`.
9. **Output caveats.** `-o sarif` uses one `ruleId` per kind (`main/deny`), so `deny_a` and `deny_b` collapse into a single rule. Use `-o json` when rule identity or metadata matters (`metadata.query` names the rule). `print()` shows as `PRNT` lines on stdout only in the default output. `--trace` goes to stdout with the default output and to stderr with `-o json`/`table`. `--quiet` hides output entirely when the exit code is 0, **including warnings**.
10. **Config and env vars.** `conftest.toml`, `conftest.yaml` or `conftest.json` in the working directory, plus `CONFTEST_<FLAG>` variables (dashes become underscores, e.g. `CONFTEST_FAIL_ON_WARN=true`), set flag defaults. Order: flag > env > file. Check them when results look wrong (the probe lists them).
11. **`--strict`** turns unused imports and unused assigned variables into load errors. It doesn't flag unused helper rules. `--rego-version v0` is needed for `deny[msg] { … }` policies. The v1 error is `` `if` keyword is required before rule body``. Migrating is covered in writing-policies.md.

## 4. Reference files

- `${CLAUDE_SKILL_DIR}/references/commands.md`: every command and flag in 0.71.1, output formats, parsers.
- `${CLAUDE_SKILL_DIR}/references/writing-policies.md`: rule naming, metadata and `_loc`, exceptions, data, input shapes for Terraform/Kubernetes/Dockerfile/INI, `--combine` for cross-file checks, unit tests with `parse_config`/`parse_config_file`, `conftest doc`.
- `${CLAUDE_SKILL_DIR}/references/ci-and-sharing.md`: CI recipes with exit codes, output formats and `reformat`, pre-commit, `pull`/`push`/`--update`, plugins.

## 5. Reporting back

List the commands and exit codes, the namespaces tested, and the summary line (`N tests, P passed, W warnings, F failures, E exceptions`). Give the failures per file with their control IDs where the policy provides them. Call out exceptions that were applied, and any run that reported `0 tests`.
