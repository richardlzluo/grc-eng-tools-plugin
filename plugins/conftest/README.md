# conftest plugin

Teaches Claude Code to use [conftest](https://www.conftest.dev/) correctly. conftest tests structured config files against Rego policies. This plugin was written against **conftest 0.71.1** (OPA 1.21.1, Rego v1).

## What it adds

One skill, `conftest`. Claude uses it automatically for conftest and config-policy work, or you can invoke it directly:

```
/conftest:conftest check ./infra Terraform against the policies in ./policy and give me JSON results
```

The skill covers:
- writing `deny`/`warn`/`violation` rules for Terraform, Kubernetes, Dockerfiles, INI/TOML and other formats, with results that carry control IDs
- the input shape each parser produces (`conftest parse`), multi-document YAML, and cross-file checks with `--combine`
- namespaces, data (`-d`) and exceptions, including the cases where conftest reports `0 tests` or a pass without evaluating anything
- exit codes for CI (`--fail-on-warn`, `--no-fail`, errors), output formats (JSON, SARIF, JUnit, GitHub, Azure DevOps) and `reformat`
- unit tests with `conftest verify`, `parse_config` and `parse_config_file`
- `fmt`, `doc`, pre-commit hooks, and sharing policies with `pull`, `push` and `--update`

The skill folder contains:
- `skills/conftest/SKILL.md`: the core rules and workflows
- `skills/conftest/references/*.md`: the command reference, a policy-writing guide, and CI/sharing recipes, loaded only when needed
- `skills/conftest/scripts/conftest-env.sh`: a read-only probe. It reports the conftest binary and version, any config file and `CONFTEST_*` variables, the policy packages, rule shapes conftest mishandles, and the `conftest verify` result

## Requirements

`conftest` must be on `PATH` or named in `CONFTEST_BIN`. This plugin doesn't install it:

```bash
brew install conftest   # or a release binary / the openpolicyagent/conftest image: https://www.conftest.dev/install/
```

## Install

```bash
npx grc-engineering-tools install conftest
# or, in Claude Code:
/plugin marketplace add richardlzluo/grc-engineering-tools
/plugin install conftest@grc-engineering-tools
```
