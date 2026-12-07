# lula plugin

Teaches Claude Code to use [Lula](https://github.com/defenseunicorns-labs/lula1), the Go CLI that checks OSCAL controls against real evidence from Kubernetes clusters, APIs and configuration files. It records the outcome as OSCAL assessment results. This plugin was written against **Lula 1, v0.16.0**, not Lula 2.

## What it adds

One skill, `lula`. Claude uses it automatically for Lula and compliance-evidence work, or you can invoke it directly:

```
/lula:lula write a validation proving sc-8 from our nginx.conf and wire it into compliance/component.yaml
```

The skill covers:
- writing Lula Validations: the file, api and kubernetes domains with OPA (Rego) or Kyverno-JSON providers. It includes the schema traps found in testing: the Rego needs a blank line, OPA 0.70 needs `import rego.v1` for v1 keywords, uuids must be RFC 4122, and the API domain's `statuscode` isn't `status`
- testing validations with `lula dev get-resources`, `lula dev validate -r/-e` and in-file `tests:` with the change-path syntax
- linking validations to implemented requirements (`#uuid` back-matter, `file:`, remote, checksums) and running `lula validate`
- reading results correctly. `validate` exits 0 even when controls fail, and anything that goes wrong (no cluster, a missing file, a bad checksum, an unlinked control) shows up as not-satisfied
- CI gating with `lula evaluate` and the threshold lifecycle, including targets (`-t`), evidence (`--save-resources`, `tools print`) and test results
- executable validations, which hang at a prompt unless you pass `--confirm-execution` or `--non-interactive`
- generating components, profiles and SSPs. Current NIST content is OSCAL 1.2 and lula can't read it, so use oscal-content v1.4.0. Re-generating into an existing file duplicates components
- templating with `lula-config.yaml` and `LULA_VAR_*`, `tools template`/`compose` render modes, and keeping secrets out of rendered files

The skill folder contains:
- `skills/lula/SKILL.md`: the core rules and workflows
- `skills/lula/references/*.md`: a validation-writing guide, an OSCAL workflow guide (validate, evaluate, generators, compose, CI) and a full command reference, loaded only when needed
- `skills/lula/scripts/lula-env.sh`: a read-only probe. It reports the binary and version, config and `LULA_*` variable names (never values) and kubeconfig presence. It lists OSCAL documents with versions lula can't read, checks every `rel: lula` link in component definitions (back-matter, files, checksums), shows `-t` targets and thresholds, and flags validation problems before you run anything

## Requirements

`lula` must be on `PATH` or named in `LULA_BIN`. This plugin doesn't install it:

```bash
# macOS / Linux
brew tap defenseunicorns/tap && brew install lula
# or download lula_v0.16.0_<OS>_<arch> from https://github.com/defenseunicorns-labs/lula1/releases/tag/v0.16.0
```

Kubernetes-domain validations need a reachable cluster in the current kubeconfig context. The probe's deeper checks use `python3` with PyYAML; point `LULA_ENV_PYTHON` at a python that has it. Without PyYAML it does a basic scan.

## Install

```bash
npx grc-engineering-tools install lula
# or, in Claude Code:
/plugin marketplace add richardlzluo/grc-engineering-tools
/plugin install lula@grc-engineering-tools
```
