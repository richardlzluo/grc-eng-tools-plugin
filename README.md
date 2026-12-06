# grc-eng-tools

A Claude Code plugin marketplace that teaches the coding agent to use GRC engineering command-line tools correctly. Each tool is its own plugin, so you install only what you need.

## Plugins (stage 1)

| Plugin | Tool | What it covers |
|---|---|---|
| `grc-router` | — | Helps the agent pick the right tool for a GRC task |
| `trestle` | [compliance-trestle](https://github.com/oscal-compass/compliance-trestle) | OSCAL catalogs, profiles, component definitions, SSPs; markdown authoring |
| `c2pcli` | [c2pcli / compliance-to-policy-go](https://github.com/oscal-compass/compliance-to-policy-go) | OSCAL component definitions → Kyverno/OCM policies; results → OSCAL assessment results and compliance posture |
| `opa` | [Open Policy Agent](https://www.openpolicyagent.org/) | Evaluate, test, format and check Rego |
| `conftest` | [conftest](https://www.conftest.dev/) | Rego checks on structured config (Terraform, Kubernetes, JSON/YAML) |
| `oscal-cli` | [NIST oscal-cli](https://github.com/usnistgov/oscal-cli) | Validate and convert OSCAL documents |
| `lula` | [Lula](https://github.com/defenseunicorns/lula) | Validate controls against evidence; OSCAL assessment results |
| `checkov` | [Checkov](https://www.checkov.io/) | Infrastructure-as-code scanning |
| `prowler` | [Prowler](https://prowler.com/) | Cloud posture checks with compliance-framework mappings |

Status: `trestle` and `c2pcli` are available. The other plugins are added to the marketplace as they are built.

## Install

With npx:

```bash
npx grc-eng-tools list
npx grc-eng-tools install trestle opa          # pick plugins
npx grc-eng-tools install --all --scope project
```

Or inside Claude Code:

```
/plugin marketplace add richardlzluo/grc-eng-tools-plugin
/plugin install trestle@grc-eng-tools
```

The plugins teach the agent how to use the tools; they don't install the tools themselves.

## Use

The agent picks a tool on its own from the task you describe. To choose one yourself, type its command, e.g. `/trestle:trestle` or `/opa:opa`.

## License

MIT
