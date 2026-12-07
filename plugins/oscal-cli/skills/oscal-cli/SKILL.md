---
name: oscal-cli
description: Use oscal-cli (the metaschema-framework OSCAL CLI, Java) to validate OSCAL documents (catalogs, profiles, component definitions, SSPs, assessment plans/results, POA&Ms) against the OSCAL schemas and constraints, add organization or FedRAMP-style rules with external Metaschema constraint files (`-c`), produce SARIF for CI, convert OSCAL between JSON, XML and YAML, resolve profiles (baselines) into catalogs, and query documents with Metapath. Also covers Metaschema module work (generate JSON/XML schemas, validate content against a module). Use whenever a task mentions oscal-cli, validating or linting OSCAL, checking an SSP or profile is valid, OSCAL format conversion, resolving an 800-53 baseline profile, or OSCAL constraint/SARIF output.
argument-hint: "[what to do, e.g. 'validate everything under ./oscal and give me SARIF']"
allowed-tools: Bash(bash ${CLAUDE_SKILL_DIR}/scripts/oscal-cli-env.sh*), Bash(oscal-cli --version*), Bash(oscal-cli --help*), Bash(oscal-cli * --help*), Bash(oscal-cli metaschema metapath list-functions*)
---

# oscal-cli

Written against **oscal-cli 3.2.0** from metaschema-framework (liboscal-java 7.2.0, metaschema-java 3.0.0.M4). This is not NIST's `usnistgov/oscal-cli` 1.0.x, whose commands differ. Some examples on the project's docs site are wrong (for example a top-level `metapath eval`). Trust `--help` and this skill.

If the user typed `/oscal-cli:oscal-cli <request>`, treat `$ARGUMENTS` as the task.

## 1. Check the environment first

```bash
bash ${CLAUDE_SKILL_DIR}/scripts/oscal-cli-env.sh [dir]
```

It reports the binary and version, whether Java works, and every OSCAL document under `dir` with its model and `oscal-version`. For each document that imports another (profile → catalog, SSP → profile, AP → SSP, AR/POA&M → AP/SSP), it shows the href oscal-cli will follow and flags targets that are **MISSING**. Those make validation and resolution exit 5 (rule 3). It also lists external constraint files.

If `oscal-cli` is missing, don't install it yourself. Point the user to the release zip, `https://repo1.maven.org/maven2/dev/metaschema/oscal/oscal-cli-enhanced/<ver>/oscal-cli-enhanced-<ver>-oscal-cli.zip`, which needs Java 11+ (17+ recommended), or to the `ghcr.io/metaschema-framework/oscal-cli` image. `Unable to locate a Java Runtime` means `JAVA_HOME` isn't set.

## 2. Core commands

```bash
oscal-cli validate ssp.json                                   # schema + OSCAL constraints; model detected from the root key
oscal-cli validate ssp.json -c org-constraints.xml -o ssp.sarif --sarif-include-pass
oscal-cli component-definition validate cd.json               # deprecated path, but readable JSON schema errors (rule 2)
oscal-cli resolve-profile --to=json --pretty-print profile.json resolved-catalog.json
oscal-cli convert --to=xml cd.json cd.xml                     # --overwrite to replace; no destination = stdout (use -q)
oscal-cli metaschema metapath eval -m <OSCAL metaschema URL> -i doc.json -e "count(//control)"
```

There's no stdin input (`-` is read as a file name). Inputs can be paths or `http(s)` URLs. Format comes from the extension, then from the content. Use `--as=json|xml|yaml` to force it.

## 3. Rules that prevent most failures (all observed with 3.2.0)

1. **Exit codes.** 0 means valid; WARNING/INFO findings still give 0. 1 means invalid (findings). 2 means an I/O error: missing file, missing `-c` file, a malformed value such as a bad UUID, or XML that doesn't match the model. In the last two cases it **stops at the first problem** without listing findings. 3 means a bad command or missing required option (`--to`). 4 means an invalid target. 5 means a processing error: unreachable import, unknown `set-parameters` param-id, bad Metapath. 6 means a runtime error: unparseable JSON or a failed conversion. 7 means invalid arguments: missing file argument, destination exists, missing `-m`. **Only 1 means "the document has findings"**. Report ≥2 as a tool or input problem, not as "invalid".
2. **Use the generic `validate`**. `<model> validate` and `profile resolve` still work but print `This command path is deprecated`. One exception: when a **JSON/YAML** document fails the *schema*, the generic command checks it against every model and prints `oneOf` noise (`required key [profile] not found`, `extraneous key [component-definition]`…). Re-run `oscal-cli <model> validate file.json` to get the real error, e.g. `#/component-definition/metadata: required key [title] not found`. Models are `catalog`, `profile`, `component-definition`, `ssp`, `ap`, `ar` and `poam`.
3. **Validation follows imports.** Constraint checks load the imported document (profile → catalog; SSP → profile; AP → SSP; AR/POA&M → AP or SSP). If it can't be loaded you get `FODC0002 … Unable to retrieve the resource …`, **exit 5, and no findings at all**. A `#uuid` href goes through the back-matter resource, and **only its first rlink is tried**. NIST's 800-53 profiles list the XML catalog first via `../../../../nist.gov/…`, so a profile copied out of the oscal-content tree fails even with the JSON catalog next to it. Fix the path, put the target where the first rlink points, or point the href straight at the catalog. `--disable-constraint-validation` gets past it, but it **drops every OSCAL constraint** (duplicate UUIDs, unknown control IDs), leaving schema checks only. Say so if you use it. Validating a profile resolves it fully, so 800-53 takes about 15 s.
4. **Validate a profile before resolving it.** `resolve-profile` **silently drops `with-ids` that aren't in the catalog** and still exits 0. `validate` catches them (`oscal-profile-import-include-exclude-control-id-in-imported-catalog`). An unknown `set-parameters` `param-id` stops resolution with exit 5. 800-53 rev5 parameter IDs look like `ac-01_odp.05` (a few legacy `ac-1_prm_1` remain). Check the catalog. `--to` is required. Add `--pretty-print` for normal OSCAL key order; without it, keys such as `groups` come before `metadata`. The `source-profile` link is `""` unless you pass `--relative-to <uri>`.
5. **`convert` doesn't validate.** Invalid documents convert with exit 0, so validate first. An existing destination gives exit 7 unless you pass `--overwrite`. With no destination, output goes to stdout preceded by a `Converting '…'` line; add `-q` for clean output. **JSON→XML fails on markup containing `[...]`** (NIST's own rev5 catalog JSON: `Link references are not supported … AC-03(07)_ODP[01]`). It exits 6 **and leaves a truncated destination file**. Check the exit code and delete the partial output. Convert from the XML source instead, or escape `\[` in the markdown.
6. **Reading output.** `[CRITICAL]` (schema) and `[ERROR]` lines go to **stderr**. `[WARNING]`/`[INFO]` lines and the `Validating …`/`is valid` lines go to stdout. Paths are JSON pointers for JSON (`/component-definition/components/1`). Use `--path-format xpath|metapath|jsonpointer` to change them. ANSI colour codes are emitted **even with `--no-color`**, so strip them with `sed 's/\x1b\[[0-9;]*m//g'`. `-q` leaves only errors. With `-o file.sarif`, **findings go only to the SARIF file**, and the console just says `is invalid`. SARIF 2.1.0: `ruleId` is the constraint id. A failed **WARNING** constraint is recorded with `kind: "pass"`, `level: "warning"`, so filter on `level`, not `kind`.
7. **`-c` swallows the next argument.** `oscal-cli validate -c rules.xml doc.json` fails with `Missing required arguments` (exit 7). Put the document first, `validate doc.json -c rules.xml`, or end with `--`. Repeat `-c` for several files.
8. **External constraints** (`<metaschema-meta-constraints>`, see validation.md):
   - A `<context><metapath target="…"/>` that matches nothing **passes silently**. Prove your rules fire: run `-o r.sarif --sarif-include-pass` and look for your ids.
   - An external `allowed-values` is **added to** OSCAL's own values, so it can't narrow them. `allow-other="no"` didn't fire for `type: service`. Restrict with `<expect test="@type = ('software','hardware')">`.
   - In messages, markup fields (`title`, `description`) print as a parse tree (`Document[0, 7] Paragraph…`). Interpolate flags and plain fields (`{ @uuid }`, `{ @type }`).
   - `level="WARNING"` findings leave the exit code at 0. A Metapath syntax error prints a stack trace and exits 1, which looks like a finding.
9. **Metapath** is `oscal-cli metaschema metapath eval -m <module> -i <doc> -e <expr>`. `-m` is required, e.g. `https://raw.githubusercontent.com/usnistgov/OSCAL/v1.1.3/src/metaschema/oscal_complete_metaschema.xml`. Every call re-downloads and compiles the module (several seconds). **`-q` suppresses the result.** Stdout carries `Loading …`/`Generating Java classes` lines first. Nodes print as `uri#/path<value>`, so wrap them: `string-join(//control/@id ! string(), ',')` gives `ac-1,ac-2,…` on the last line. For plain JSON lookups `jq` is simpler. Use Metapath to test a constraint expression before putting it in `-c` rules.

## 4. Reference files

- `${CLAUDE_SKILL_DIR}/references/commands.md`: every command and flag in 3.2.0, exit codes, output streams and formats.
- `${CLAUDE_SKILL_DIR}/references/validation.md`: what each validation phase checks, reading findings, imports, writing external constraint files, SARIF and CI recipes.
- `${CLAUDE_SKILL_DIR}/references/profiles-convert-metapath.md`: profile resolution (worked example, IDs, parameters, layout), conversion caveats, Metapath queries, and the `metaschema` commands (schema generation, `validate-content`, `list-allowed-values`).

## 5. Reporting back

Give each command with its exit code. For validation, list findings per file: severity, constraint id, path and message. Keep schema findings (`[CRITICAL]`) apart from constraint findings (`[ERROR]`/`[WARNING]`). Distinguish "invalid" (exit 1) from "couldn't validate" (≥2), and say which import or argument caused the latter. Mention any `--disable-*` flag you used and what it skipped. For resolution, give the control count of the resolved catalog and any `with-ids` that validation flagged as missing.
