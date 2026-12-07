# trestle plugin

Teaches Claude Code to use [compliance-trestle](https://github.com/oscal-compass/compliance-trestle) correctly. It was written against **trestle 5.2.1 (OSCAL 1.2.1)**.

## What it adds

One skill, `trestle`. Claude uses it automatically for OSCAL and trestle work, or you can invoke it directly:

```
/trestle:trestle generate SSP markdown from profile nist-low with component definition okta
```

The skill covers:
- the workspace layout and the rules commands follow
- importing models and fixing profile hrefs
- validate, describe, split and merge
- the generate → edit → assemble cycle for catalogs, profiles, component definitions and SSPs
- `trestle task` transformers (CSV/XLSX/XCCDF → OSCAL)
- governed markdown documents
- RFC 8785 canonicalization and DSSE signing

The skill folder contains:
- `skills/trestle/SKILL.md`: the core rules and workflows
- `skills/trestle/references/*.md`: the full flag reference and in-depth guides, loaded only when needed
- `skills/trestle/scripts/trestle-env.sh`: a read-only probe that reports the trestle binary, its version and the enclosing workspace

## Requirements

`trestle` must be on `PATH`, at `./.venv/bin/trestle`, or named in `TRESTLE_BIN`. This plugin doesn't install it:

```bash
pipx install compliance-trestle        # or: pip install compliance-trestle (Python 3.11-3.14)
```

Don't install it in the same environment as `compliance-to-policy`. That package pins `compliance-trestle~=3.3`, which downgrades trestle.

## Install

```bash
npx grc-engineering-tools install trestle
# or, in Claude Code:
/plugin marketplace add richardlzluo/grc-engineering-tools
/plugin install trestle@grc-engineering-tools
```
