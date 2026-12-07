---
name: lula
description: Use Lula (Lula 1, the defenseunicorns `lula` Go CLI) to prove OSCAL controls with automated evidence. Covers writing Lula Validations (kubernetes, api or file domain + OPA Rego or Kyverno-JSON provider) and testing them (`lula dev get-resources`, `lula dev validate`, `tests:` with `--run-tests`); linking validations to implemented requirements in an OSCAL component definition; running `lula validate` to produce OSCAL assessment results; gating CI with `lula evaluate` against a compliance threshold; generating component definitions, profiles and SSPs from a catalog; templating with lula-config.yaml; `tools compose`, `lint`, `print`, `upgrade` and `uuidgen`. Use whenever a task mentions lula, Lula validations, compliance-as-code evidence for Kubernetes clusters, config files or APIs mapped to NIST 800-53 controls, satisfied/not-satisfied findings, or a compliance threshold check in CI.
argument-hint: "[what to do, e.g. 'write a validation proving sc-8 for our nginx config and wire it into compliance/component.yaml']"
allowed-tools: Bash(bash ${CLAUDE_SKILL_DIR}/scripts/lula-env.sh*), Bash(lula version*), Bash(lula --help*), Bash(lula * --help*), Bash(lula tools uuidgen*), Bash(lula tools lint *), Bash(lula dev lint *)
---

# lula

Written against **Lula 1, v0.16.0** (`defenseunicorns-labs/lula1`; bundles OPA 0.70, kyverno-json 0.0.3 and go-oscal 0.6.2, so it reads OSCAL 1.0.x–1.1.3). This is not Lula 2, the web UI. The docs at docs.lula.dev are partly out of date (API `status`, lint behaviour, the example catalog URL). Trust `--help`, this skill and its references.

If the user typed `/lula:lula <request>`, treat `$ARGUMENTS` as the task.

## 1. Check the environment first

```bash
bash ${CLAUDE_SKILL_DIR}/scripts/lula-env.sh [dir]
```

It reports the binary and version, `lula-config.yaml` and the names of `LULA_*` variables, and whether a kubeconfig exists. It lists every OSCAL document with its `oscal-version`, flagging any lula can't read. For each component definition it shows the `-t` targets and every `rel: lula` link with whether it resolves (back-matter uuid, `file:` path, checksum). It also checks each validation for the schema and Rego traps in rule 3. Deep checks need PyYAML. Set `LULA_ENV_PYTHON` to a python that has it.

If `lula` is missing, don't install it yourself. Point the user to the v0.16.0 release binary at `github.com/defenseunicorns-labs/lula1/releases`, or to `brew tap defenseunicorns/tap && brew install lula`. Lula runs on Linux and macOS only.

## 2. Core workflow

```bash
lula tools uuidgen                                       # uuid for a new validation (schema needs RFC 4122 v1-5)
lula dev lint -f validation.yaml -r lint.json            # schema check; reasons only in lint.json
lula dev get-resources -f validation.yaml -o res.json    # what the policy will see as `input`
lula dev validate -f validation.yaml [-e=false] --run-tests        # check result + tests
lula dev validate -f validation.yaml -r res-bad.json -e=false      # offline, against edited resources
lula tools lint -f compliance/component.yaml             # OSCAL schema check
lula validate -f compliance/component.yaml -o assessment-results.yaml -t <target> --non-interactive
lula evaluate -f assessment-results.yaml -t <target> -s  # exit 1 if worse than threshold
```

A validation is YAML with `metadata`, `domain`, `provider` and optional `tests`. It's linked from an implemented requirement as `links: [{href: 'file:./validation.yaml', rel: lula}]`, or as `href: '#<uuid>'` pointing to a back-matter resource whose `description` holds the validation YAML. Read `references/validations.md` before writing one.

## 3. Rules that prevent most failures (all observed with v0.16.0)

1. **Exit codes don't mean compliance.** `lula validate` exits **0 even when controls are not-satisfied**, when `--run-tests` tests fail, and when a validation can't run. Only bad input (an unreadable or schema-invalid component, unknown `-t`) gives 1. `lula evaluate -t <unknown>` exits 0. The CI gate is `lula evaluate` (exit 1 on regression), or parse `findings[].target.status.state` / the `test-results-*.yaml` file. `lula dev validate` exits 1 when the result differs from `-e` (default `true`) or a test fails, and prints the whole usage text after the error.
2. **Everything goes to stderr**, including `dev get-resources` JSON and `report --file-format json`. Stdout is empty, so `| jq` gets nothing. Write files with `-o` and read those. (`tools template` without `-o` is the exception: it prints to stdout.) Strip ANSI with `sed 's/\x1b\[[0-9;]*m//g'`.
3. **Validation schema traps.** Each makes `dev validate`/`lint` fail with `schema is invalid`, or makes `validate` report not-satisfied:
   - The `rego` string must match `.*\S\s\n.*`. In practice it needs **at least one blank line**. A compact policy with no empty line is rejected.
   - The bundled OPA is 0.70 (**Rego v0**). `if`/`contains`/`in` need `import rego.v1`. Without it you get `var cannot be used for rule name`.
   - `metadata.uuid` must be an RFC 4122 v1–5 uuid. Use `lula tools uuidgen` (`lula tools uuidgen <text>` gives a deterministic one).
   - `dev lint` prints only "failed linting". Add `-r lint.json` to see the errors.
4. **Not-satisfied is the default for anything that goes wrong**, still with exit 0: no resources returned, a missing `file-spec` path, no cluster (`unable to connect to the cluster`), a broken `#uuid` or `file:` link, a **checksum mismatch** (reported misleadingly as `validation #<uuid> not found`), an executable validation that wasn't allowed, and **an implemented requirement with no `rel: lula` link**. Read the observation's `relevant-evidence[].remarks` for the reason before calling a control non-compliant.
5. **Executable validations block.** An api request with `executable: true` (or `create-resources`/write operations) makes `validate`/`dev validate` **wait at an interactive prompt forever, even with stdin closed**. In automation, always pass `--confirm-execution` (runs it; only after the user agrees to what it does) or `--non-interactive` (skips it, so it's not-satisfied). Never run one without either.
6. **OSCAL 1.2 content is unreadable.** Current NIST oscal-content (v1.5.0+) is OSCAL 1.2.x, and lula fails with `error creating catalog` or `version 1.2.3 is not supported`. That includes the `.../oscal-content/master/...` URL in lula's own docs. Use oscal-content **v1.4.0** (OSCAL 1.1.3): `https://raw.githubusercontent.com/usnistgov/oscal-content/v1.4.0/nist.gov/SP800-53/rev5/json/NIST_SP-800-53_rev5_catalog.json`. Control ids are catalog ids (`ac-2.1`, not `AC-2(1)`).
7. **Targets and thresholds.** Without `-t`, `validate` appends **one result per distinct control-implementation `source` and one per `framework` prop**, and `evaluate` compares per target. Pass `-t <source-or-framework>` in CI so the run is predictable. A new results file starts with `threshold: "false"`, and the first `evaluate` (one result: "no comparison possible", exit 0) sets it to `true`. After that, `evaluate` compares the newest result with the threshold. If a control goes satisfied → not-satisfied, it fails (exit 1). Otherwise it passes and, when the result improved, **rewrites the file** to move the threshold. Results are stored newest first. Commit the results file if the threshold must persist between CI runs.
8. **Paths differ between `validate` and `dev validate`.** `file:` links resolve against the component's directory. Inside a validation, relative `file-spec` paths (and OPA `modules`) resolve against **the component's directory under `lula validate`**, but against **the validation file's directory under `lula dev validate`**, and against the current directory when the validation comes from stdin (`-f` defaults to stdin, `"0"`). So a validation in `validations/` that reads `app.ini` passes in `dev validate`, then shows as `NOT evaluated` (`stat …: no such file or directory`) in `validate`, and its tests run on empty data. Keep validations next to the component, or write paths relative to the component directory (then run `dev validate` from that directory with the validation on stdin). `lula-config.yaml` is read from the **current directory** only (or `LULA_CONFIG`). Precedence is flag > `LULA_<KEY>` env > config file. `tools compose` copies `file:` validations into back-matter but **doesn't rewrite relative `file-spec` paths**, and it turns a bad-checksum link into a dangling `#uuid` without an error.
9. **Generators don't merge the way the docs say, and don't validate.** `generate component -o existing.yaml` merges components **by uuid**, but each run gives the new component a random uuid. So every re-run **appends another component with the same title** (with the same deterministic control-implementation uuid, which breaks OSCAL uniqueness). The old one, with its edits and links, stays alongside. Generate into a new file and copy the implemented requirements you need, or delete the old file first. Never re-run it into a component that has hand-written links. `generate profile` **keeps unknown control ids** (`zz-9` in `with-ids`) and, without `-o`, writes `profile.yaml` (not stdout as its help says). `generate ssp` silently drops ids that aren't in the catalog and leaves `TODO` remarks. Validate generated profiles with oscal-cli or trestle if correctness matters.
10. **Secrets.** `LULA_VAR_<key>` fills `{{ .var.<key> }}`. A missing sensitive variable renders as `""` without a warning. `tools template` masks sensitive values by default (`-r masked`), but `-r all` writes them **in clear** to the output file, as does `compose -r all --render-validations`. `validate` and `dev validate` always render everything in memory. Don't commit `-r all` output.
11. **Don't edit lula YAML with a default PyYAML round-trip.** It rewrites `last-modified: 2026-...T...` as `2026-... ...`, and then lula rejects the whole component (`11th character must be t or T`). Edit by hand, or keep timestamps as strings.

## 4. Reference files

- `${CLAUDE_SKILL_DIR}/references/validations.md`: writing validations. Covers the three domains (resource shapes, including the real API output), the OPA and Kyverno providers, `output`, modules, tests and the change-path syntax, templating, and a debugging checklist.
- `${CLAUDE_SKILL_DIR}/references/oscal-workflows.md`: component definitions and links, `validate`/`evaluate` and thresholds, assessment-results structure and evidence (`--save-resources`, `tools print`), generators, compose/template, report, upgrade, CI recipes.
- `${CLAUDE_SKILL_DIR}/references/commands.md`: every command and flag in v0.16.0, with exit codes, output streams and observed quirks.

## 5. Reporting back

Give each command with its exit code. For `validate`, give the findings table (control id → satisfied/not-satisfied). For every not-satisfied control, say whether the policy evaluated and failed (`-> evaluated -> not-satisfied`), or the validation couldn't run (`-> NOT evaluated`, missing link, no resources, no cluster, execution not allowed), quoting the remark. For `evaluate`, say pass or fail, which controls changed, and whether the threshold moved. Mention `--confirm-execution`, `--non-interactive` or `-r all` if you used them, and never print secret values.
