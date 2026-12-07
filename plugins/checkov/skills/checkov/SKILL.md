---
name: checkov
description: Use Checkov (Prisma Cloud / Bridgecrew, `checkov` CLI) to scan infrastructure as code for misconfigurations and compliance violations. It covers Terraform HCL and plan JSON, CloudFormation, Kubernetes manifests, Helm, Kustomize, Dockerfiles, ARM/Bicep, Serverless, GitHub Actions/GitLab CI and other pipelines, plus hard-coded secrets. Covers choosing frameworks and files, reading results, CI gates with correct exit codes (`--soft-fail`, `--hard-fail-on`, `--soft-fail-on`), JSON/SARIF/JUnit/CSV/GitLab output and where each format is written, inline suppressions (`checkov:skip`, Kubernetes annotations, CloudFormation metadata), baselines, `.checkov.yaml` config, and custom policies in YAML or Python that map checks to control IDs. Use whenever a task mentions checkov, CKV_ check IDs, IaC security scanning, policy-as-code on Terraform/Kubernetes/CloudFormation, or producing scan evidence for an audit.
argument-hint: "[what to do, e.g. 'scan ./infra and gate CI on the encryption checks']"
allowed-tools: Bash(bash ${CLAUDE_SKILL_DIR}/scripts/checkov-env.sh*), Bash(checkov --version*), Bash(checkov -v*), Bash(checkov --help*), Bash(checkov -h*), Bash(checkov --list*), Bash(checkov -l*)
---

# checkov

Written against **Checkov 3.4.14** (Python, `pip install checkov`). Runs without an API key unless noted.

If the user typed `/checkov:checkov <request>`, treat `$ARGUMENTS` as the task.

## 1. Check the environment first

```bash
bash ${CLAUDE_SKILL_DIR}/scripts/checkov-env.sh [dir]
```

It reports:
- the binary and version, and any `.checkov.yaml`, `CKV_*` or `BC_*` settings that silently change a run;
- whether an API key is set, which decides whether severities exist;
- the IaC types found, and the helper binaries they need (helm, kustomize);
- custom-check directories and their mistakes;
- files checkov would wrongly parse;
- the hidden-path trap described in rule 3.

If `checkov` is missing, don't install it yourself. Point the user to `pip install checkov` (a venv or `pipx` is best), `brew install checkov`, or the `bridgecrew/checkov` image.

## 2. Core loop

```bash
checkov -d infra/ --framework terraform --compact            # scan a directory, one framework
checkov -d . -o json --output-file-path reports/              # writes reports/results_json.json
checkov -f tfplan.json --repo-root-for-plan-enrichment .      # Terraform plan (terraform show -json)
checkov -d infra/ --check CKV_AWS_16,CKV_AWS_17,CKV2_AWS_6    # only these checks (IDs or wildcards)
checkov -d infra/ --external-checks-dir policies/             # add custom YAML/Python checks
checkov --list --framework kubernetes                        # what checks exist (markdown table)
```

Check IDs: `CKV_<PROVIDER>_<n>` are Python attribute checks, `CKV2_<PROVIDER>_<n>` are graph (YAML) checks, and `CKV_SECRET_<n>` are secrets. Read `${CLAUDE_SKILL_DIR}/references/custom-policies.md` before writing a policy.

## 3. Rules that prevent most failures (observed with 3.4.14 unless marked *docs*)

1. **Exit codes.** 0 means no failed checks (skipped checks don't count), 1 means at least one failed check, and 2 means a crash or bad arguments (for example `--framework terrafrom`). **Many errors exit 0**: a `-d` directory that doesn't exist (only an `ERROR` log line), a `-f` file that doesn't exist, HCL that doesn't parse, or nothing found to scan. In JSON, check `summary.parsing_errors == 0` and `summary.resource_count > 0` for every runner, and treat "no runners in the output" as a misconfiguration, never as a pass.
2. **No API key means no severities.** `severity` is `null` on every built-in check. So `--check HIGH` **runs zero checks and exits 0**, `--skip-check LOW` is ignored with a warning, and `--hard-fail-on HIGH` **never matches, so the run exits 0 with failures**. Without a key, gate on check IDs (`--hard-fail-on CKV_AWS_16,CKV_AWS_17`) or on custom checks that set their own severity (custom-policies.md). Severity in a custom YAML or Python check *is* honoured.
3. **The hidden-path trap (Kubernetes).** With an absolute `-d` path that contains `/.` anywhere (`~/.cache/…`, `/repo/.claude/worktrees/…`), the kubernetes runner silently scans **nothing** and the run exits 0. The run can't be told apart from a clean one, except that no `kubernetes` runner appears. Use a relative path (`cd repo && checkov -d k8s`), `-f`, or `CKV_IGNORE_HIDDEN_DIRECTORIES=false`. The last one also scans real dot-directories, so add `--skip-path` for those. Other runners aren't affected.
4. **Selection is exact and silent.** IDs are case-sensitive: `--check ckv_aws_20` or a mistyped ID runs **nothing** and exits 0. The same goes for a `--framework` that matches no files. After any filtered run, confirm the expected check IDs actually appear in the results.
5. **`-f` changes what is scanned.** A single `.tf` file loses variables and connections from its sibling files: `-f main.tf` dropped `CKV_AWS_20`, which `-d` reported from a `var.acl` default. `-f` also limits runners to the file's type, and its output paths are relative to the working directory (`/../../x.tf`). Scan directories, and use `-f` for plan JSON, rendered manifests and single templates. `-d` and `-f` together quietly ignores `-f`. **Don't repeat `-d`**: `-d infra -d k8s` reported Terraform twice (a second runner entry with doubled counts and `/../infra/…` paths) and dropped the kubernetes runner entirely. Scan the common parent once (`-d .` plus `--skip-path`), or make one call per directory.
6. **Output destinations are surprising.** `-o sarif` printed to the console writes **CLI text to stdout** and the real SARIF to `./results.sarif`, so `checkov -o sarif > x.sarif` gives you a non-SARIF file. `-o csv` writes three timestamped CSVs to the working directory. `--output-file-path P` is a **directory** (`P/results_<fmt>.<ext>`) even with one `-o`. Use `-o cli -o sarif --output-file-path console,out.sarif` to map formats to targets one by one. Read `references/ci-and-outputs.md` before wiring CI.
7. **JSON shape varies.** One runner gives an object, several runners give a **list** of objects, and a scan that found nothing gives a **bare summary** with no `results`. Normalise with `jq 'if type=="array" then . else [.] end'`. `--quiet` removes passed **and skipped** checks from JSON, and `--compact` removes `code_block`. Don't use `--quiet` for audit evidence.
8. **Suppressions.** Use `# checkov:skip=CKV_AWS_20:reason` (Terraform/CloudFormation) **inside** the resource block. Placed above the block it is ignored. Lowercase IDs and wildcards are ignored too. A comma list in one comment works. Kubernetes uses the `checkov.io/skip1: CKV_K8S_20=reason` annotation. A Dockerfile comment applies wherever it sits in the file, and secrets need the comment on, before or after the line (*docs*). Skips show as `SKIPPED` with `suppress_comment`, and as SARIF `suppressions`. Always give the reason (exception ID, approver). `--skip-check` removes a check entirely; it doesn't record a skip.
9. **Config files are read from three places and merged.** `.checkov.yaml` or `.checkov.yml` is read from the **scanned `-d` directory**, the working directory and `$HOME`, and all of them apply. On a conflicting key the later one wins: the working directory's `skip-check` replaced the scanned directory's, and `$HOME` comes last. A stray `soft-fail: true` in any of them turns every run green. Check with `--show-config`, or pin the config with `--config-file`. Precedence: flag > env var > config > default.
10. **Custom checks.** A Python check directory needs an `__init__.py`, otherwise its checks are **silently not loaded**. A YAML policy without `metadata.id`, `name` or `category`, or with a `definition` that isn't a mapping, is skipped with only a `WARNING` log. Each check file name must be unique: when two share a name, only the first loads (*docs*). External checks are executed Python, so only load trusted directories (signing: `--external-checks-public-key`).
11. **Secrets coverage is partial.** By default the secrets runner reads only `.tf .yml .yaml .json .template .bicep .hcl` files and Dockerfiles. Use `--enable-secret-scan-all-files` for `.py`, `.env` and other files. Detection uses regexes and entropy: an AWS key was caught, but a high-entropy `db_password` in HCL was not. Treat a clean secrets run as weak evidence.
12. **Stray files get parsed.** JSON reports written into the scanned directory are picked up as Terraform plans or JSON and counted as parsing errors. Write reports outside the scanned tree, or use `--skip-path`.
13. **Network.** Even without a key, checkov fetches guideline links and BC ID mappings from the Prisma API. `--skip-download` stops that (output loses `Guide:` links and `bc_check_id`). `--download-external-modules true` fetches Terraform modules. Helm and Kustomize need `helm`/`kustomize` on PATH. Without them a full scan logs nothing: raw chart templates and kustomize bases are scanned as plain Kubernetes YAML, so values and overlays are never applied. `--framework helm` (or `kustomize`) logs `There are no runners to run` and exits 0.

## 4. Reference files

- `${CLAUDE_SKILL_DIR}/references/commands.md`: every flag in 3.4.14 grouped by task, env vars, exit codes, frameworks.
- `${CLAUDE_SKILL_DIR}/references/custom-policies.md`: YAML graph policies (operators, connections, filters, `not`, wildcards, plan attributes), Python checks (base classes, severity, details), mapping checks to control IDs, testing and sharing policies.
- `${CLAUDE_SKILL_DIR}/references/ci-and-outputs.md`: gating recipes, every output format and where it goes, JSON with jq, evidence collection, suppressions per framework, baselines, `.checkov.yaml`, plan/Helm/Kustomize workflows, pre-commit, GitHub Actions, Docker, air-gapped runs.

## 5. Reporting back

Report:
- the exact commands and exit codes;
- for each runner (`check_type`), the `passed`, `failed`, `skipped`, `parsing_errors` and `resource_count` counts;
- the failed checks grouped by resource, with file and line;
- every skip with its reason;
- anything that made the result unreliable: parsing errors, a missing runner, no API key with severity flags, Helm or Kustomize not rendered, the hidden-path trap.

Map check IDs to controls only through a mapping the policy or user supplies; never invent control IDs.
