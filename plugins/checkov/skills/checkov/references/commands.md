# Checkov 3.4.14 command reference

Taken from `checkov --help` for Checkov 3.4.14. Notes marked **observed** come from runs against 3.4.14. There are no subcommands: everything is a flag on `checkov`. Every `--long-flag` can also be set in a YAML config file (see "Config file"). Some flags also read an environment variable, shown as `[env: X]`. Precedence: command line > environment > config file > default.

## Choosing what to scan

| Flag | Meaning |
|---|---|
| `-d, --directory DIR` | Root directory to scan. Repeatable in theory, but **observed**: `-d infra -d k8s` produced two terraform entries (the second with doubled counts and `/../infra/…` paths) and **no kubernetes entry**. Scan a common parent once, or run checkov once per directory. Can't be combined with `-f`: **observed**, `-f` is then silently ignored. A directory that doesn't exist logs `ERROR … does not exist; skipping it` and **exits 0**. |
| `-f, --file FILE [FILE …]` | Scan specific files. Runners are narrowed to the file's type (a `.tf` runs terraform and secrets). **Observed**: a single `.tf` doesn't see its sibling files' variables or resources, and output paths are relative to the working directory. A missing file shows up as a parsing error with exit 0. |
| `--framework F [F …]` | Run only these frameworks. Comma list or repeated flag. Default is `all`. `[env: CKV_FRAMEWORK]`. Values: `all, ansible, argo_workflows, arm, azure_pipelines, bicep, bitbucket_pipelines, cdk, circleci_pipelines, cloudformation, dockerfile, github_configuration, github_actions, gitlab_configuration, gitlab_ci, bitbucket_configuration, helm, json, yaml, kubernetes, kustomize, openapi, sca_package, sca_image, secrets, serverless, terraform, terraform_json, terraform_plan, sast, sast_python, sast_java, sast_javascript, sast_typescript, sast_golang, 3d_policy`. An unknown value exits 2 (`Invalid frameworks specified`). The `sca_*`, `sast*` and `github_configuration`/`gitlab_configuration` frameworks need a platform API key or an access token. |
| `--skip-framework F [F …]` | Exclude frameworks. Can't overlap with `--framework`. Added automatically when a dependency is missing (helm, kustomize). |
| `--skip-path REGEX` | Path to skip, as a regular expression relative to the working directory. Repeatable. Word boundaries are not implicit: `dir1` skips every `dir1`. Ignored with `-f`. |
| `--var-file FILE` | Extra Terraform `.tfvars` or Helm values file. Needs `-d`. `[env: CKV_VAR_FILE]`. |
| `--evaluate-variables BOOL` | Resolve Terraform variables and locals (default `true`). `[env: CKV_EVAL_VARS]`. |
| `--download-external-modules BOOL` | Download remote Terraform modules into `.external_modules` (network). `[env: DOWNLOAD_EXTERNAL_MODULES]`. |
| `--external-modules-download-path DIR` | Where to put them (default `.external_modules`). `[env: EXTERNAL_MODULES_DIR]`. |
| `--repo-root-for-plan-enrichment DIR` | With `-f plan.json`: take code blocks, resource IDs and **skip comments** from the `.tf` source. |
| `--deep-analysis` | With plan enrichment: merge the plan graph and the HCL graph, which recovers connections through locals. |
| `--enable-secret-scan-all-files` | Secrets runner reads every file, not just `.tf .yml .yaml .json .template .bicep .hcl` and Dockerfiles. `[env: CKV_SECRETS_SCAN_ENABLE_ALL]`. |
| `--block-list-secret-scan LIST` | Files or extensions to exclude from secrets scanning. `[env: CKV_SECRETS_SCAN_BLOCK_LIST]`. |
| `--scan-secrets-history`, `--secrets-history-timeout 12h` | Secrets in git history only (no IaC checks). Documented with an API key. |
| `--docker-image IMG`, `--dockerfile-path P` | Image scanning. Needs `--bc-api-key`. |
| `--mask [type:]var,…` | Mask attribute values in the output. |

## Choosing checks

| Flag | Meaning |
|---|---|
| `-c, --check LIST` | Run only these checks: IDs (`CKV_AWS_20`), BC IDs (`BC_AWS_S3_1`), wildcards (`CKV_AWS_1*`) or severities (`HIGH` means HIGH and above). Comma list or repeated flag. `[env: CKV_CHECK]`. **Observed**: IDs are case-sensitive. An unknown ID runs nothing and exits 0. Without an API key, a severity selects only the custom checks that set one: `--check HIGH` runs 0 built-in checks. |
| `--skip-check LIST` | Never run these (IDs, wildcards, severities meaning that level and below). They don't appear in the output at all. `[env: CKV_SKIP_CHECK]`. Rules for combining with `--check`: the `--check` list is applied first, then `--skip-check`; an explicit ID beats a severity, and a tie skips. Without a key, a severity here is ignored with a warning. |
| `--run-all-external-checks` | Run every check from `--external-checks-*` even if it's missing from `--check`. A `--skip-check` still wins. |
| `--external-checks-dir DIR` | Load custom YAML and Python checks. Repeatable. **The Python files are executed.** Python needs `__init__.py` (see custom-policies.md). |
| `--external-checks-git URL[//subdir][?ref=…]` | Load checks from a git repo. Executes code. |
| `--external-checks-public-key PEM` | Verify a signature trailer on every external `.py` file. Exits 2 before scanning on any bad file (0 with `--no-fail-on-crash`). `[env: CKV_EXTERNAL_CHECKS_PUBLIC_KEY]`. |
| `--include-all-checkov-policies` | With an API key: also run checks the platform doesn't know. |
| `--policy-metadata-filter`, `--policy-metadata-filter-exception` | Prisma policy filters. Need an API key; without one they are skipped with a warning. |
| `--skip-cve-package PKG` | SCA: ignore every CVE for a package. |
| `-l, --list` | Print the checks as a markdown table (`Id`, `Type`, `Entity`, `Policy`, `IaC`, `Resource Link`). Filter with `--framework`. **Observed**: 8,149 rows in total, with one row per check × entity. Custom checks from `--external-checks-dir` are not listed. |

## Result and exit-code control

| Flag | Meaning |
|---|---|
| `-s, --soft-fail` | Always exit 0, unless `--hard-fail-on` matches a failure. |
| `--soft-fail-on LIST` | Exit 0 only if **every** failure matches (ID, wildcard, or severity meaning that level and below). Any other failure exits 1. |
| `--hard-fail-on LIST` | Exit 1 only if some failure matches (ID, wildcard, or severity meaning that level and above). Otherwise exit 0. **Observed**: `--hard-fail-on CRITICAL` without a key exits 0 with 21 failures, because built-in severities are null. |
| `--use-enforcement-rules` | Use the platform's enforcement rules for check and fail thresholds. Needs a key. |
| `--no-fail-on-crash` | Exit 0 instead of 2 on a crash. `[env: CKV_NO_FAIL_ON_CRASH]`. Don't use it in a gate. |
| `--create-baseline` | Also write `<dir>/.checkov.baseline` with every current failure. Only with `-d`: **observed**, with `-f` it crashes with `NotADirectoryError`. Exits 1 if there are failures. |
| `--baseline FILE` | Report only failures that aren't in the baseline. The exit code follows the new failures only. |
| `--output-baseline-as-skipped` | Show baselined failures as `SKIPPED` rather than hiding them. |

How the fail flags combine, from the docs, in priority order:
1. A failure that matches a hard-fail ID is hard.
2. One that matches a soft-fail ID is soft.
3. One at or above the hard-fail severity is hard.
4. One at or below the soft-fail severity is soft.
5. Anything else follows `--soft-fail`.

The run exits 1 if any failure is hard.

## Exit codes (observed)

| Code | When |
|---|---|
| 0 | No failed checks. Also: everything soft-failed; **a missing `-d` directory; a missing `-f` file; parse errors; nothing found to scan; `--check`/`--framework` matched nothing; `--framework helm` without helm ("There are no runners to run")** |
| 1 | At least one hard failure. Also `--create-baseline` with failures |
| 2 | Crash, argparse error (`--framework terrafrom`), or external-check signature failure |

## Output

| Flag | Meaning |
|---|---|
| `-o, --output FMT` | `cli` (default), `json`, `junitxml`, `sarif`, `csv`, `cyclonedx`, `cyclonedx_json`, `spdx`, `github_failed_only` (markdown table of failures), `gitlab_sast`. Repeat the flag for several formats. |
| `--output-file-path P` | One value: a **directory** that receives `results_<fmt>.<ext>`, for example `results_json.json`, `results_sarif.sarif`, `results_junitxml.xml`, `results_cli.txt`. A comma list maps targets to formats in order: `-o cli -o sarif --output-file-path console,out.sarif`. |
| `--quiet` | CLI shows failures only. **In JSON it also drops passed and skipped checks.** Disables progress bars. |
| `--compact` | No code blocks (CLI), and no `code_block` in JSON. |
| `--summary-position top\|bottom` | Where the CLI summary goes. |
| `--skip-resources-without-violations` | Leave resources without findings out of the report. `[env: CKV_SKIP_RESOURCES_WITHOUT_VIOLATIONS]`. |
| `--output-bc-ids` | Print BC IDs rather than CKV IDs. |
| `--custom-tool-name NAME` | Sets `tool.driver.name` in SARIF (default `Checkov`). |

Where each format goes when sent to the console (no `--output-file-path`), **observed**:
- `cli`, `json`, `junitxml`, `github_failed_only`, `gitlab_sast`, `cyclonedx*`: stdout. Several console formats are printed one after another on stdout.
- `sarif`: the **CLI text** goes to stdout and the SARIF goes to `./results.sarif`, with a `Wrote output in SARIF format…` line.
- `csv`: three files in the working directory: `<timestamp>_iac.csv`, `_container_images.csv`, `_oss_packages.csv`.

## Platform integration (Prisma Cloud)

`--bc-api-key KEY` (`ACCESS::SECRET` for Prisma) `[env: BC_API_KEY]`, `--prisma-api-url URL` `[env: PRISMA_API_URL]`, `--repo-id owner/name` (required with a key), `-b/--branch`, `--skip-results-upload`, `--skip-download`, `--support` (uploads debug logs), `-ca/--ca-certificate FILE` `[env: BC_CA_BUNDLE]`, `--no-cert-verify`.

- A key enables severities, `--check`/`--skip-check` by severity, enforcement rules, SCA and image scanning. It also **uploads results** unless `--skip-results-upload` is set.
- Without a key, checkov still makes one GET to the Prisma guidelines API for `Guide:` links and BC ID mappings. `--skip-download` (or `BC_SKIP_MAPPING=TRUE`) stops it.
- **Observed** with `--skip-download`: `guideline` and `bc_check_id` become `null`.

## Config file

`--config-file FILE`, `--create-config FILE` (write the current arguments as YAML and exit 0; observed, no scan), `--show-config` (print every setting and its source, then exit 0 **without scanning**; observed).

Default lookup, **from source and observed**. Every file found is read and the results are **merged**:
1. `<each -d dir>/.checkov.yaml|.yml`
2. `./.checkov.yaml|.yml` (the working directory)
3. `~/.checkov.yaml|.yml`

When two files set the same key, the later one in this list wins. **Observed**: the working-directory file's `skip-check` replaced the scanned directory's, while `compact` from the scanned directory still applied. By the same order `~/.checkov.yaml` should override both (not tested, to keep the home directory clean). `--show-config` lists each file and what it set. `--config-file X` replaces this lookup.

Keys are the long flag names without dashes:

```yaml
directory: [infra]
framework: [terraform, kubernetes]
skip-check: [CKV_AWS_18, CKV2_AWS_62]   # keep the reasons in comments
hard-fail-on: [CKV_AWS_16, CKV_AWS_17]
compact: true
output: [cli, sarif]
output-file-path: console,results.sarif
external-checks-dir: [policies]
```

`--create-config` wrote `framework: [[terraform]]` (nested). It still loaded fine, but tidy it by hand.

## Environment variables

| Variable | Effect |
|---|---|
| `CKV_IGNORE_HIDDEN_DIRECTORIES` | Default `True`. `false` makes the kubernetes runner stop skipping paths that contain `/.`, including real dot-directories. |
| `CKV_IGNORED_DIRECTORIES` | Default `node_modules,.terraform,.serverless`. Directory names never walked. |
| `CKV_FRAMEWORK`, `CKV_CHECK`, `CKV_SKIP_CHECK`, `CKV_VAR_FILE`, `CKV_EVAL_VARS`, `CKV_NO_FAIL_ON_CRASH`, `CKV_SECRETS_SCAN_ENABLE_ALL`, `CKV_SECRETS_SCAN_BLOCK_LIST`, `CKV_SKIP_RESOURCES_WITHOUT_VIOLATIONS`, `CKV_EXTERNAL_CHECKS_PUBLIC_KEY`, `CKV_POLICY_METADATA_FILTER(_EXCEPTION)` | Same as the matching flag. |
| `BC_API_KEY`, `PRISMA_API_URL`, `BC_CA_BUNDLE`, `BC_SKIP_MAPPING` | Platform key, URL, CA bundle; skip the guideline download. |
| `LOG_LEVEL` | `DEBUG` shows why files or runners were skipped. Logs go to stderr. |
| `CHECKOV_ENTROPY_KEYWORD_LIMIT` | Entropy threshold for keyword secrets (default 3). |
| `CHECKOV_HELM_ALLOWED_REMOTE_REPOS`, `CHECKOV_KUSTOMIZE_ALLOWED_REMOTE_PREFIXES` | Allow-list remote chart repos or kustomize bases (`none` blocks every one). |
| `CHECKOV_EXPERIMENTAL_TERRAFORM_MANAGED_MODULES=True` | Use modules from `.terraform/` instead of downloading them. Root folder only, after `terraform init`. |
| `GITHUB_PAT`, `TF_REGISTRY_TOKEN`, `TF_HOST_NAME`, `BITBUCKET_TOKEN`, `VCS_BASE_URL`/`VCS_USERNAME`/`VCS_TOKEN` | Credentials for private module downloads. |
| `GITHUB_TOKEN`, `GITHUB_ORG`, `GITHUB_REPOSITORY`, … | `github_configuration` framework: fetches org and repo settings into `./github_conf`. |

## Check ID families

| Prefix | Kind |
|---|---|
| `CKV_<PROVIDER>_n` | Python attribute check, one resource at a time (`AWS`, `AZURE`, `GCP`, `K8S`, `DOCKER`, `GHA`, …) |
| `CKV2_<PROVIDER>_n` | Graph (YAML) check: connections and multi-resource logic |
| `CKV_SECRET_n` | Secrets detector (2 = AWS key, 6 = base64 high entropy, 10 = keyword, …) |
| `CKV_CVE_…`, `BC_LIC_n` | SCA vulnerabilities and licences (platform) |
| `BC_<PROVIDER>_<CAT>_n` | Platform IDs for the same checks (`--output-bc-ids`) |

`checkov -v` prints `3.4.14`.
