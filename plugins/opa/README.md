# opa plugin

Teaches Claude Code to use [Open Policy Agent](https://www.openpolicyagent.org/) (the `opa` CLI) correctly. It was written against **OPA 1.21.4 (Rego v1)**.

## What it adds

One skill, `opa`. Claude uses it automatically for Rego and OPA work, or you can invoke it directly:

```
/opa:opa test the policies in ./policy with coverage and fail below 90%
```

The skill covers:
- writing Rego v1 compliance policies whose violations carry control IDs from `# METADATA` annotations
- `opa check`, `opa fmt` and migrating v0 Rego to v1
- `opa test` with coverage thresholds, fixtures and debugging
- `opa eval` and `opa exec` gates with exit codes that actually fail, including the query forms that always pass
- JSON Schema type-checking of `input`
- bundles: build, inspect, sign, verify; and the server's REST API

The skill folder contains:
- `skills/opa/SKILL.md`: the core rules and workflows
- `skills/opa/references/*.md`: the command reference, a policy-writing guide, and CI/bundle recipes, loaded only when needed
- `skills/opa/scripts/opa-env.sh`: a read-only probe that reports the opa binary and version, the policies in the project, and the result of `opa check`

## Requirements

`opa` must be on `PATH` or named in `OPA_BIN`. This plugin doesn't install it:

```bash
brew install opa        # or download the static binary from https://www.openpolicyagent.org/docs/#1-download-opa
```

OPA 0.x defaults to Rego v0 syntax, so use OPA 1.x.

## Install

```bash
npx grc-engineering-tools install opa
# or, in Claude Code:
/plugin marketplace add richardlzluo/grc-engineering-tools
/plugin install opa@grc-engineering-tools
```
