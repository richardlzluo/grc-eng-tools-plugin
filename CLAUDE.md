# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

A Claude Code plugin marketplace (`grc-engineering-tools`) with one plugin per GRC engineering CLI, plus an npx installer published to npm as `grc-engineering-tools`.

- `.claude-plugin/marketplace.json`: the marketplace catalog. Every plugin under `plugins/` must be listed here (with `source: "./plugins/<name>"`), or neither Claude Code nor the npx installer can see it.
- `plugins/<name>/`: one plugin per tool (`trestle`, `c2pcli`, `opa`, `conftest`, `oscal-cli`, `lula`, `checkov`, `prowler`), plus `grc-router`, which helps the agent choose between them. `plugins/trestle` is the reference layout the others follow:
  - `.claude-plugin/plugin.json` and a `README.md`.
  - `skills/<tool>/SKILL.md`: the core rules and workflows, kept short because it loads on every invocation.
  - `skills/<tool>/references/*.md`: the full flag reference and in-depth guides, read on demand.
  - `skills/<tool>/scripts/<tool>-env.sh`: a read-only probe that always exits 0 and reports the binary, version and project context.
  - Files inside a skill are referenced as `${CLAUDE_SKILL_DIR}/...`.
  - `allowed-tools` pre-approves only read-only commands.
- `bin/grc-engineering-tools.js`: dependency-free Node installer. It reads plugin names from `marketplace.json` and shells out to `claude plugin marketplace add richardlzluo/grc-engineering-tools` and `claude plugin install <name>@grc-engineering-tools --scope <scope>`.

## Design rules

- Plugins must stay independent: no plugin may depend on another plugin's files. Each must install and work on its own.
- Skills serve two paths: the model invokes them from their `description` (so descriptions must name the tool and the tasks it fits), and users invoke them by typing `/<plugin>:<skill>`.
- Skill content must come from the tool's real documentation and `--help` output for a stated tool version, never from memory. Record the tool version a skill was written against.

## Commands

```bash
claude plugin validate .                    # validate marketplace + all plugins
claude plugin validate plugins/<name>       # validate one plugin
node bin/grc-engineering-tools.js list              # exercise the installer locally
claude --plugin-dir plugins/<name>          # try a plugin without installing it
claude --plugin-dir plugins/<name> plugin details <name>   # skills found + token cost
```

To smoke-test a skill end to end, run headless Claude with the plugin in a scratch workspace, give a plain-language request that doesn't name the skill, and check from the `stream-json` output that the skill fired and the commands were right:
`claude -p --plugin-dir plugins/<name> --allowedTools "Skill" "Bash(<tool> *)" ... --output-format stream-json --verbose "<request>"`

## Tools for writing and testing skills

- **Python tools** each have their own venv under the gitignored `.venv/tools/<tool>/`, linked into `.venv/bin/`. They can't share one environment: compliance-to-policy pins `compliance-trestle~=3.3`, while the trestle skill targets 5.x. The venvs use Python 3.12, because 3.15 can't build trestle's dependencies.
- **oscal-cli** (3.2.0, from the metaschema-framework build) and **lula** (Lula 1, v0.16.0) live in `~/.local/bin`.
- **c2pcli** (the Go CLI from compliance-to-policy-go, 2.0.0-rc.1) is linked from `~/.local/bin`. Its Kyverno and OCM plugins are in `~/.local/opt/c2p-2.0.0-rc.1/c2p-plugins`; the release shipped them with wrong manifest sha256 values, which were corrected locally.
- **Upstream source:** when docs and behaviour disagree, read the source. Some c2p error messages come from oscal-sdk-go rather than c2p-go.
- **conftest** comes from Homebrew; **opa** was already installed.
- **Capturing help:** for argparse CLIs, dump the full `--help` tree and diff it whenever the tool version changes.
