---
name: trestle
description: Use compliance-trestle (the `trestle` CLI, oscal-compass) to create, import, validate, split/merge and assemble OSCAL documents (catalogs, profiles, component definitions, SSPs, assessment plans/results, POA&Ms, mapping collections), to author SSPs, profiles, catalogs and component definitions as markdown (generate → edit → assemble), to resolve profiles, to convert CSV/XLSX/XCCDF/Tanium/AWS Config data to OSCAL with `trestle task`, to govern markdown documents against templates, and to sign/verify OSCAL JSON. Use whenever a task involves a trestle workspace (a `.trestle` directory), OSCAL JSON/YAML editing, or writing a system security plan from a NIST 800-53 or other OSCAL profile.
argument-hint: "[what to do, e.g. 'generate SSP markdown from profile nist-low']"
allowed-tools: Bash(bash ${CLAUDE_SKILL_DIR}/scripts/trestle-env.sh*), Bash(trestle version*), Bash(trestle describe *), Bash(trestle validate *), Bash(trestle task --list*), Bash(trestle beta query*)
---

# compliance-trestle (`trestle`)

Written against **trestle 5.2.1 (OSCAL 1.2.1)**. Each trestle release supports exactly one OSCAL version.

If the user typed `/trestle:trestle <request>`, treat `$ARGUMENTS` as the task. Otherwise the request came from conversation.

## 1. Check the environment first

Run the probe before anything else, from the directory you'll work in:

```bash
bash ${CLAUDE_SKILL_DIR}/scripts/trestle-env.sh
```

It reports the `trestle` binary and version, the enclosing workspace root (the directory holding `.trestle/`), the models already in it, and enabled beta features. Act on what it says:

- **Not found**: don't install anything yourself. Tell the user: `pipx install compliance-trestle`, or `pip install compliance-trestle` in a Python 3.11–3.14 venv. If trestle lives in a venv that isn't on PATH, call it by full path or set `TRESTLE_BIN`.
- **Not 5.x**: 3.x and 4.x lack `canonicalize`, `sign*`, `verify*`, `generate-manifest`, `beta` and the `mapping-collection` model. Check `trestle <cmd> --help` before using a flag from this skill. `compliance-to-policy` (c2p) pins `compliance-trestle~=3.3`, so installing both in one environment silently downgrades trestle.
- **No workspace**: most commands fail outside one (exit code 5, "not in a valid trestle root directory"). Ask before running `trestle init` in a directory that isn't obviously meant to be one. You can also pass `-tr/--trestle-root <dir>` to any command.

## 2. Rules that prevent most mistakes

1. **The workspace layout is fixed.** A model lives at `<plural-type>/<name>/<type>.json`, e.g. `catalogs/nist80053/catalog.json` or `system-security-plans/my_ssp/system-security-plan.json`. Commands take the bare name (`-n nist80053`), not a path. Never rename files or directories trestle created.
2. **Get models in with `trestle import -f <path-or-URL> -o <name>`.** The source must be outside the workspace (exit 1, "cannot be from current trestle project"). To copy a model that's already inside, use `trestle replicate <type> -n <src> -o <dst>`. Import validates first and refuses invalid files.
3. **Fix profile import hrefs before resolving.** NIST profiles import their catalog by a back-matter reference such as `#84cbf061-…`. Before `ssp-generate`, `profile-generate`, `profile-resolve` or `jinja -p`, list the imports with `trestle href -n <profile>`, then point each one at the workspace copy with `trestle href -n <profile> [-i N] -hr trestle://catalogs/<cat>/catalog.json`. `trestle://` paths are relative to the workspace root. `file:///` paths must be absolute.
4. **Never hand-edit large OSCAL JSON when a trestle path exists.** Use `split`/`merge`, `create -f -e` / `remove -f -e`, or the author markdown cycle. After any change, run `trestle validate -f <file>` (or `-t <type> -n <name>`, or `-a`). Exit 0 means valid; non-zero (4 in testing) means invalid, with the reason printed.
5. **Element paths** use OSCAL JSON names joined by dots: `catalog.metadata.roles`, `catalog.groups.*`, `catalog.groups.0.controls.3`. Quote any path containing `*` or `,`. `describe` takes no wildcards or commas. `partial-object-validate` needs an absolute path, and only the end type matters (`catalog.controls.control`).
6. **Author markdown is structured.** Edit only prose areas, YAML header values, and `Implementation Status:` lines. Don't touch the `______` rules, `## Implementation for part …` headings, `### <component>` headings, or `\[label\]` brackets. `### Rules:` lists are read-only.
7. **Assemble writes only on change.** A message like "No changes to assembled ssp so ssp not written out." is success, not an error.
8. **Regenerating keeps your edits.** `*-generate` into an existing markdown directory merges prose already there. `-fo/--force-overwrite` deletes all existing markdown first, so assemble before using it, and never use it without the user's say-so.
9. **Use `--set-parameters/-sp` for header parameters.** On `catalog-assemble` and `profile-assemble`, header parameter edits are applied only with `-sp`. In profiles, only `profile-values:` become SetParameters.
10. **Assembling an SSP needs its component definitions.** Without them, any control naming a component other than `This System` fails with "references component X not defined in a component-definition". Pass the same `-cd a,b` to `ssp-assemble` that you gave `ssp-generate`.
11. **`trestle assemble <type> -n <name>`** (not `author …-assemble`) only joins split files into `dist/<plural>/<name>.json`. It's the step that produces the distributable single file.
12. **Use the tool's task help, not the tutorials.** For task config and CSV columns, run `trestle task <task> -i`. It's authoritative and differs from the older tutorials (e.g. csv-to-oscal-cd uses `$$Component_Title` and `$$Control_Id_List`).

## 3. Common workflows

**Start a workspace and bring in NIST 800-53 rev5 + a baseline**
```bash
trestle init                                    # --local (no dist/), --govdocs (.trestle only)
trestle import -f <NIST_SP-800-53_rev5_catalog.json URL or path> -o nist80053
trestle import -f <NIST_SP-800-53_rev5_LOW-baseline_profile.json URL or path> -o nist-low
trestle href -n nist-low -hr trestle://catalogs/nist80053/catalog.json
trestle validate -a
```
The NIST content lives at `github.com/usnistgov/oscal-content`, under `nist.gov/SP800-53/rev5/json/`.

**Write an SSP**
```bash
trestle author ssp-generate -p nist-low [-cd compdef_a,compdef_b] [-y header.yaml] -o ssp_md
#   edit ssp_md/<group>/<control>.md : prose under "### This System" / "### <component>", "#### Implementation Status: <value>"
trestle author ssp-assemble -m ssp_md [-cd compdef_a,compdef_b] -o my_ssp     # -> system-security-plans/my_ssp/
trestle validate -t system-security-plan -n my_ssp
trestle assemble system-security-plan -n my_ssp                                 # -> dist/system-security-plans/my_ssp.json
```
The implementation status must be one of `implemented`, `partial`, `planned`, `alternative` or `not-applicable`.

The first assemble leaves `REPLACE_ME` placeholders in the metadata, `system-characteristics` and the `This System` description. The markdown doesn't cover these, so edit them in the SSP JSON:
```bash
cd system-security-plans/my_ssp
trestle split -f system-security-plan.json -e 'system-security-plan.metadata,system-security-plan.system-characteristics'
#   edit system-security-plan/metadata.json and system-security-plan/system-characteristics.json
trestle merge -e 'system-security-plan.*'      # merge back BEFORE the next ssp-assemble
```
Later `ssp-assemble -o my_ssp` runs keep these edits, because the existing output becomes the parent. Ask the user for real system details; don't invent them.

**Component definitions** (also the input for c2p): create one from CSV with `trestle task csv-to-oscal-cd -c cfg.ini`, then edit it with `trestle author component-generate -n <cd> -o cd_md` and `trestle author component-assemble -m cd_md -o <cd>`.

**Tailor a baseline**: `profile-generate` → edit the parts under `# Editable Content` and the `profile-values:` → `profile-assemble -m md -o <profile> -sp`. To create a resolved catalog: `trestle author profile-resolve -n <profile> -o <catalog-name> [-sv -bf '[.]' -vap 'ACME Assignment:' -vnap 'Assignment:']`.

**Inspect a large model**: `trestle describe -f <file> [-e path]`. To break a big file into smaller ones: `trestle split -f catalog.json -e 'catalog.metadata,catalog.groups.*'`. To recombine, `cd` to the model directory and run `trestle merge -e 'catalog.*'`.

## 4. Reference files (read the one you need)

- `${CLAUDE_SKILL_DIR}/references/commands.md`: every command and flag in 5.2.1, with short and long forms.
- `${CLAUDE_SKILL_DIR}/references/authoring.md`: the generate/assemble commands in depth, markdown header keys (`x-trestle-*`), sections, inheritance (`--leveraged-ssp`, `profile-inherit`), `ssp-filter` and `jinja`.
- `${CLAUDE_SKILL_DIR}/references/tasks.md`: `trestle task` names, config file format, and key task configs.
- `${CLAUDE_SKILL_DIR}/references/govdocs.md`: `author docs|folders|headers` template governance.
- `${CLAUDE_SKILL_DIR}/references/signing.md`: `canonicalize`, `sign`/`verify`, and the manifest commands (beta).

## 5. Reporting back

Tell the user which commands you ran, which files they created or changed (workspace-relative paths), and the validation result. If an assemble wrote nothing because nothing changed, say so. Don't present a model as finished if `validate` failed or warned about `REPLACE_ME` placeholders.
