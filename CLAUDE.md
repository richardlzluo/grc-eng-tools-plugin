# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repo is

A Claude Code plugin marketplace (`grc-eng-tools`) with one plugin per GRC engineering CLI, plus an npx installer published to npm as `grc-eng-tools`.

- `.claude-plugin/marketplace.json`: the marketplace catalog. Every plugin under `plugins/` must be listed here (with `source: "./plugins/<name>"`), or neither Claude Code nor the npx installer can see it.
- `plugins/<name>/`: one plugin per tool (`trestle`, `c2p`, `opa`, `conftest`, `oscal-cli`, `lula`, `checkov`, `prowler`), plus `grc-router`, which helps the agent choose between them. Each has `.claude-plugin/plugin.json` and `skills/<skill>/SKILL.md`; helper scripts go in the plugin's own `scripts/` and are referenced via `${CLAUDE_PLUGIN_ROOT}`.
- `bin/grc-eng-tools.js`: dependency-free Node installer. It reads plugin names from `marketplace.json` and shells out to `claude plugin marketplace add richardlzluo/grc-eng-tools-plugin` and `claude plugin install <name>@grc-eng-tools --scope <scope>`.

## Design rules

- Plugins must stay independent: no plugin may depend on another plugin's files. Each must install and work on its own.
- Skills serve two paths: the model invokes them from their `description` (so descriptions must name the tool and the tasks it fits), and users invoke them by typing `/<plugin>:<skill>`.
- Skill content must come from the tool's real documentation and `--help` output for a stated tool version, never from memory. Record the tool version a skill was written against.

## Commands

```bash
claude plugin validate .                    # validate marketplace + all plugins
claude plugin validate plugins/<name>       # validate one plugin
node bin/grc-eng-tools.js list              # exercise the installer locally
claude --plugin-dir plugins/<name>          # try a plugin without installing it
```

Python tools (trestle, c2p, checkov, prowler) go in the local `.venv`, which is gitignored.
