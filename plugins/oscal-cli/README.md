# oscal-cli plugin

Teaches Claude Code to use [oscal-cli](https://github.com/metaschema-framework/oscal-cli), the Java command-line tool for validating, converting and resolving OSCAL documents. This plugin was written against **oscal-cli 3.2.0** from metaschema-framework (liboscal-java 7.2.0), not NIST's older `usnistgov/oscal-cli` 1.0.x.

## What it adds

One skill, `oscal-cli`. Claude uses it automatically for OSCAL validation and conversion work, or you can invoke it directly:

```
/oscal-cli:oscal-cli validate everything under ./oscal against our constraints in ./rules.xml and give me SARIF
```

The skill covers:
- validating catalogs, profiles, component definitions, SSPs, assessment plans and results, and POA&Ms. It reads exit codes 0–7 correctly, so "invalid" (1) is kept apart from "couldn't validate" (≥2)
- getting readable JSON schema errors (the model-specific command), and making imports resolvable. Validation follows profile → catalog, SSP → profile and AP/AR → SSP hrefs, and uses only the first back-matter rlink
- organization and FedRAMP-style rules as external Metaschema constraint files (`-c`), including the traps: `-c` swallowing the file argument, `allowed-values` that can't narrow OSCAL's lists, rules that silently match nothing, and markup fields in messages
- SARIF output and CI recipes, including the quirk that failed WARNING constraints are recorded as `kind: "pass"`
- resolving profiles (unknown control IDs are silently dropped, so validate first; rev5 parameter IDs; `--pretty-print`; `--relative-to`)
- converting JSON/XML/YAML: no validation is done, and JSON→XML fails on bracketed markdown and leaves a truncated file
- Metapath queries (`metaschema metapath eval`, which needs `-m`), and the Metaschema schema and diagram commands

The skill folder contains:
- `skills/oscal-cli/SKILL.md`: the core rules and workflows
- `skills/oscal-cli/references/*.md`: the command and exit-code reference, a validation and constraints guide, and a profiles, conversion and Metapath guide, loaded only when needed
- `skills/oscal-cli/scripts/oscal-cli-env.sh`: a read-only probe. It reports the binary, version and Java status, plus every OSCAL document in a directory with its model. It lists the import each document follows and whether that target exists, so it catches the exit-5 cases before you run anything

## Requirements

`oscal-cli` must be on `PATH` or named in `OSCAL_CLI_BIN`, with Java 11+ (17+ recommended). This plugin doesn't install it:

```bash
VERSION=3.2.0
curl -LO "https://repo1.maven.org/maven2/dev/metaschema/oscal/oscal-cli-enhanced/$VERSION/oscal-cli-enhanced-$VERSION-oscal-cli.zip"
unzip "oscal-cli-enhanced-$VERSION-oscal-cli.zip" -d ~/.local/opt/oscal-cli-$VERSION   # then put its bin/ on PATH
# or: docker run --rm -v "$PWD:/data" ghcr.io/metaschema-framework/oscal-cli:$VERSION validate /data/ssp.json
```

The probe's import check uses `python3` (standard library only) if it's available.

## Install

```bash
npx grc-engineering-tools install oscal-cli
# or, in Claude Code:
/plugin marketplace add richardlzluo/grc-engineering-tools
/plugin install oscal-cli@grc-engineering-tools
```
