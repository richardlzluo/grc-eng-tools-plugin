# Checkov in CI, outputs and evidence (3.4.14)

## Gating recipes

Exit codes: 0 means no hard failures, 1 means a hard failure, 2 means a crash or bad arguments. Many errors exit 0 (see SKILL.md rule 1), so a gate must also check the JSON.

```bash
# 1. Strict: any failed check fails the build.
checkov -d infra --framework terraform --compact

# 2. Only control-critical checks block. Works WITHOUT an API key, because it matches IDs.
checkov -d infra --hard-fail-on CKV_AWS_16,CKV_AWS_17,CKV2_AWS_6,CKV_AWS_24

# 3. Report everything, never block (dashboards, first rollout).
checkov -d infra --soft-fail

# 4. Severity gate. Needs a platform key for built-in checks; custom checks carry their own severity.
checkov -d infra --hard-fail-on HIGH --bc-api-key "$BC_API_KEY" --repo-id org/repo --skip-results-upload

# 5. Only new problems since the baseline (brownfield).
checkov -d infra --create-baseline            # once; commit infra/.checkov.baseline
checkov -d infra --baseline infra/.checkov.baseline
```

Observed exit codes on a fixture with 21 failures:

| Flags | Exit |
|---|---|
| none | 1 |
| `--soft-fail` | 0 |
| `--soft-fail --hard-fail-on CKV_AWS_16` (CKV_AWS_16 failing) | 1 |
| `--hard-fail-on CKV_AWS_16` | 1 |
| `--hard-fail-on CKV_AWS_999` (not failing) | 0 |
| `--hard-fail-on CRITICAL`, no key | **0** |
| `--soft-fail-on CRITICAL`, no key | 1 |
| `--soft-fail-on CKV_AWS_16,CKV2_AWS_6` (other failures too) | 1 |
| `--check HIGH`, no key | **0, and no checks ran** |

Add a sanity step after the scan, so that silent zero-coverage runs fail. This needs JSON output, written outside the scanned tree:

```bash
checkov -d infra -o cli -o json --output-file-path console,/tmp/ckv.json; rc=$?
jq -e 'if type=="array" then . else [.] end
       | (map(.summary.parsing_errors) | add) == 0
         and (map(.summary.resource_count // 0) | add) > 0
         and (map(select(.check_type)) | length) > 0' /tmp/ckv.json \
  || { echo "checkov: parse errors or nothing scanned"; exit 2; }
exit $rc
```

To require particular runners (for example kubernetes, which the hidden-path trap can silence), also test `map(.check_type) | index("kubernetes")`.

## Output formats and where they go

| `-o` | Console destination (observed) | File with `--output-file-path DIR` | Notes |
|---|---|---|---|
| `cli` | stdout | `results_cli.txt` | Banner and summary per runner. `--compact` hides code; `--quiet` shows failures only |
| `json` | stdout | `results_json.json` | Shape varies (below) |
| `sarif` | **CLI text on stdout, SARIF in `./results.sarif`** | `results_sarif.sarif` | Failures are `level: error`. Skips are `level: warning` with `suppressions[{kind:"inSource", justification}]`. Without a key, `properties` is null (no `security-severity`) |
| `junitxml` | stdout | `results_junitxml.xml` | One `<testsuite name="terraform scan">` per runner. testcase `name="[SEVERITY][CKV_ID] name"` (`NONE` without a key) |
| `csv` | 3 timestamped files in the working directory | `…_iac.csv`, `…_container_images.csv`, `…_oss_packages.csv` | |
| `github_failed_only` | stdout | | Markdown table of failures, for a PR comment |
| `gitlab_sast` | stdout | | GitLab Security dashboard schema 15.0.4 |
| `cyclonedx`, `cyclonedx_json`, `spdx` | stdout | | SBOM of resources and packages |

How to target files:
- `--output-file-path reports` creates `reports/` and puts **every** format there. Even `--output-file-path x.sarif` with one `-o` creates a directory named `x.sarif/`.
- To map formats one by one, give a comma list in `-o` order: `-o cli -o sarif -o junitxml --output-file-path console,out/checkov.sarif,out/checkov.xml`.
- Several formats on the console are printed one after another on stdout, which won't parse. Send them to files.

### JSON shape

```text
one runner:   {"check_type":"terraform","results":{"passed_checks":[…],"failed_checks":[…],"skipped_checks":[…],"parsing_errors":[…]},"summary":{…},"url":…}
two or more:  [ {…terraform…}, {…dockerfile…} ]
nothing found or nothing selected: {"passed":0,"failed":0,"skipped":0,"parsing_errors":0,"resource_count":0,"checkov_version":"3.4.14"}
```

Each finding has `check_id`, `bc_check_id`, `check_name`, `check_result.result` (`PASSED|FAILED|SKIPPED`, plus `suppress_comment` on skips), `resource`, `resource_address`, `file_path` (relative to the scan root, with a leading `/`), `file_abs_path`, `repo_file_path`, `file_line_range`, `code_block` (unless `--compact`), `guideline`, `severity`, `details`, `evaluations` (resolved Terraform variables), `entity_tags`, `benchmarks`, `bc_category`, `check_class`.

```bash
# failures as TSV, any shape
jq -r 'if type=="array" then . else [.] end | .[] | select(.results) | .check_type as $t
       | .results.failed_checks[] | [$t, .check_id, .resource, .file_path, (.file_line_range|join("-"))] | @tsv' r.json
# skips with justification (exceptions register)
jq -r 'if type=="array" then . else [.] end | .[] | .results.skipped_checks[]?
       | [.check_id, .resource, .file_path, .check_result.suppress_comment] | @tsv' r.json
# apply your own check -> control mapping (map.json: {"CKV_AWS_16":["SC-28"], …})
jq --slurpfile m map.json -r 'if type=="array" then . else [.] end | .[] | .results.failed_checks[]?
       | [.check_id, ($m[0][.check_id] // [] | join(",")), .resource] | @tsv' r.json
```

## Collecting audit evidence

- Use `-o json` **without** `--quiet`, which drops passed and skipped checks, and **without** `--compact` if reviewers need the code. Add `-o cli` for a human-readable copy, and keep `checkov -v` and the exact command line with the results.
- Record the scope: `check_type` and `summary.resource_count` per runner, `--framework`, `--skip-path`, `--skip-check`, the merged config (run the same command with `--show-config` added: it prints every setting and its source, then exits without scanning), the baseline file and the external-checks commit.
- Skips are the exceptions register. Every `checkov:skip` should carry a reason such as an exception ticket, approver or expiry, because "No comment provided" is what an auditor flags. `--skip-check` and the baseline hide findings without recording a reason, so document them separately.
- A clean result is evidence only for the checks that ran, on the resources that were parsed. Say so when the run had parsing errors, unrendered Helm or Kustomize, or a framework that was never scanned.

## Suppressions per framework

| Where | Syntax | Notes (observed unless marked *docs*) |
|---|---|---|
| Terraform | `# checkov:skip=CKV_AWS_20:reason` (or `#checkov:skip=…`) **inside** the resource block | Above the block it is ignored. `CKV_AWS_18,CKV_AWS_21:reason` in one comment works. Wildcards and lowercase IDs are ignored. Without a reason it shows `No comment provided`. With `-f plan.json`, skips only work with `--repo-root-for-plan-enrichment <tf dir>` |
| CloudFormation | `# checkov:skip=ID:reason` inside the resource, or `Metadata: {checkov: {skip: [{id: CKV_AWS_157, comment: …}]}}` | *docs*. CDK: set the metadata on the L1 construct, then scan the synthesised template |
| Kubernetes | annotation `checkov.io/skip1: CKV_K8S_20=reason` (`skip2`, `skip3`, … for more) | Observed. `--skip-check kube-system` skips by namespace (*docs*) |
| Helm | the annotation in templates or values that render it | Helm runs always skip `CKV_K8S_21` (default namespace) (*docs*) |
| Dockerfile | `#checkov:skip=CKV_DOCKER_1:reason` on any line | *docs* |
| Secrets | `# checkov:skip=CKV_SECRET_6:reason` on, just before or just after the line | *docs* |
| SCA | `# checkov:skip=CVE-2023-123:reason` or `pkg[BC_LIC_1]` in the manifest; `--skip-check CKV_CVE_…`; `--skip-cve-package` | *docs*, platform features |
| Whole run | `--skip-check ID,…`, `--skip-path REGEX`, `skip-check:` in `.checkov.yaml` | The check doesn't run and isn't reported |

## Baselines

- `--create-baseline` writes `<-d dir>/.checkov.baseline`. It's JSON with `failed_checks[{file, findings[{resource, check_ids[]}]}]`. Commit it, because it records accepted risk.
- `--baseline FILE` then reports only findings that aren't in it. **Observed**: an unchanged tree printed nothing and exited 0. A new unencrypted EBS volume reported only `CKV_AWS_3` and `CKV_AWS_189`, and exited 1. `--output-baseline-as-skipped` lists the 21 baselined findings as skipped.
- Baselines match by file, resource and check, so renaming a resource or moving a file makes old findings come back as new.
- Only works with `-d`: `-f` with `--create-baseline` crashes.

## Terraform plan

```bash
terraform init && terraform plan -out tf.plan
terraform show -json tf.plan | jq . > tfplan.json      # jq gives real line numbers; one-line JSON reports line 0
checkov -f tfplan.json --repo-root-for-plan-enrichment . [--deep-analysis]
```

- Plans contain resolved values, including secrets, so run this in a trusted pipeline and never commit `tfplan.json`.
- **Observed**: the plan runner is `check_type: terraform_plan`. It is auto-detected even with `-d`, which means **any** Terraform-plan-shaped JSON, or other JSON, in a scanned tree is parsed, and a stray report is counted as a parsing error.
- Checks that read the `lifecycle` block are skipped for plans: `CKV_AWS_217`, `CKV_AWS_233`, `CKV_AWS_237`, `CKV_GCP_82` (*docs*).

## Helm and Kustomize

- With `helm` 3+ on PATH, a directory containing `Chart.yaml` is rendered with `helm template --dependency-update` and scanned with the Kubernetes checks. Use `--var-file values-prod.yaml` with `-d` and `--framework helm`.
- For third-party charts: `helm template repo/chart -f values.yaml > rendered.yaml && checkov -f rendered.yaml --framework kubernetes --skip-check CKV_K8S_21`.
- With `kustomize` on PATH, every `kustomization.yaml` (base and overlays) is built and reported as `overlay:<path>:<resource>`.
- **Observed without the binaries:** a full scan says nothing and scans the raw templates as plain YAML, Go template syntax included. `--framework helm` alone prints `There are no runners to run` and exits 0. Check `which helm kustomize` first (the probe does).
- In CI, lock down remote sources with `CHECKOV_HELM_ALLOWED_REMOTE_REPOS` and `CHECKOV_KUSTOMIZE_ALLOWED_REMOTE_PREFIXES` (`none` blocks every one).

## Terraform modules

- Local modules are followed automatically. Remote ones only with `--download-external-modules true`, which needs the network and writes to `.external_modules`; set `--external-modules-download-path` to choose the folder.
- Private registries use `TF_REGISTRY_TOKEN`, `TF_HOST_NAME`, `GITHUB_PAT` and the other variables in commands.md.
- After `terraform init`, `CHECKOV_EXPERIMENTAL_TERRAFORM_MANAGED_MODULES=True` reuses `.terraform/modules` (root folder only).

## pre-commit (*docs*)

```yaml
repos:
  - repo: https://github.com/bridgecrewio/checkov.git
    rev: 3.4.14              # pin a tag that has .pre-commit-hooks.yaml
    hooks:
      - id: checkov          # runs on .tf changes by default; set `files:` to widen
        args: [--external-checks-dir, policies, --compact]
      # - id: checkov_diff     (changed files only; customise via entry, `-f` must stay last)
      # - id: checkov_secrets  (secrets only; `-f` must be the last arg)
      # - id: checkov_container / *_container variants need Docker
```

## GitHub Actions

```yaml
- uses: actions/checkout@v4
- uses: actions/setup-python@v5
  with: {python-version: "3.12"}
- run: pip install checkov==3.4.14
- run: checkov -d infra -o cli -o sarif --output-file-path console,checkov.sarif --hard-fail-on CKV_AWS_16,CKV_AWS_17
- if: always()
  uses: github/codeql-action/upload-sarif@v3
  with: {sarif_file: checkov.sarif}
```

The marketplace action `bridgecrewio/checkov-action` also exists (*docs*). Pin it to a tag, not `@master`.

## Docker (*docs*)

```bash
docker run --rm -v "$PWD:/tf" -w /tf bridgecrew/checkov:3.4.14 -d /tf -o json > results.json
```

Leave out `--tty` when redirecting output, because it adds control characters. The images are signed with cosign: `cosign verify bridgecrew/checkov`.

## Air-gapped or offline runs

- Use `--skip-download`, so there is no call to the Prisma guidelines API. Guide links and `bc_check_id` disappear from the output.
- Don't use `--download-external-modules`; vendor modules instead or use the managed-modules variable.
- Install from a wheel mirror; checkov pulls in many dependencies.
- Load external checks from a local directory, not `--external-checks-git`.
