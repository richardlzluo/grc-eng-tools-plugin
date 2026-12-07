# checkov plugin

Teaches Claude Code to use [Checkov](https://www.checkov.io/) correctly. Checkov is a static analyser for infrastructure as code and hard-coded secrets. This plugin was written against **Checkov 3.4.14**, without a Prisma Cloud API key.

## What it adds

One skill, `checkov`. Claude uses it automatically for Checkov and IaC-scanning work, or you can invoke it directly:

```
/checkov:checkov scan ./infra and fail CI only on the encryption and public-access checks
```

The skill covers:
- scanning Terraform (HCL and plan JSON), CloudFormation, Kubernetes, Helm, Kustomize, Dockerfiles, ARM/Bicep, Serverless and CI pipelines, with the right `--framework`, `-d` or `-f` for each
- CI gates with correct exit codes: `--soft-fail`, `--hard-fail-on` and `--soft-fail-on`; ID-based gates that work without an API key; and a JSON check that catches runs that scanned nothing
- where each output format actually goes (JSON, SARIF, JUnit, CSV, GitLab SAST, markdown) and how to parse the JSON in its different shapes
- inline suppressions for each framework with recorded reasons, `--skip-check`, baselines, and `.checkov.yaml` config files
- custom YAML (graph) and Python policies that carry control IDs and their own severity, with pass and fail fixtures to test them
- audit evidence: what to keep, and the flags that quietly drop passed or skipped results

It also flags the cases where Checkov exits 0 without scanning what you expect:
- a missing directory or a file that doesn't parse;
- severity flags used without an API key;
- the Kubernetes runner skipping any absolute path that contains `/.`;
- Helm or Kustomize not on PATH;
- Python custom checks without an `__init__.py`.

The skill folder contains:
- `skills/checkov/SKILL.md`: the core rules and workflows
- `skills/checkov/references/*.md`: the flag reference, a custom-policy guide, and CI/output/evidence recipes, loaded only when needed
- `skills/checkov/scripts/checkov-env.sh`: a read-only probe. It reports the checkov binary and version, whether an API key is set, config files and environment overrides, the IaC types present and the helper binaries they need, custom-check mistakes, suppressions without reasons, and stray report files

## Requirements

`checkov` must be on `PATH` or named in `CHECKOV_BIN`. This plugin doesn't install it:

```bash
pipx install checkov        # or: pip install checkov (in a venv) / brew install checkov / docker run bridgecrew/checkov
```

To render charts and overlays, `helm` 3+ and `kustomize` also need to be on PATH.

## Install

```bash
npx grc-engineering-tools install checkov
# or, in Claude Code:
/plugin marketplace add richardlzluo/grc-engineering-tools
/plugin install checkov@grc-engineering-tools
```
