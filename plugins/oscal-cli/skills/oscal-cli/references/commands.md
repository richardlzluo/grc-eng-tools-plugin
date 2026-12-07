# oscal-cli 3.2.0 command reference

Taken from `oscal-cli <cmd> --help` for oscal-cli 3.2.0 (metaschema-framework build; liboscal-java 7.2.0, metaschema-java 3.0.0.M4). Behaviour notes come from runs against NIST oscal-content.

## Global options (every command)

| Flag | Effect |
|---|---|
| `-h, --help` | Help for the command |
| `--version` | Versions of oscal-cli, liboscal-java, OSCAL, metaschema-java |
| `-q, --quiet` | Errors only. Hides `Validating…`/`Converting…` lines and warnings. **Also hides `metapath eval` results** |
| `--no-color` | Documented as "do not colorize output". In 3.2.0, log lines (findings, errors, the deprecation notice) **stay coloured**. Strip with `sed 's/\x1b\[[0-9;]*m//g'` |
| `--show-stack-trace` | Java stack trace on errors |

Global flags may come before or after the command (`oscal-cli -q validate f.json` and `oscal-cli validate -q f.json` both work).

## Commands

| Command | Purpose |
|---|---|
| `validate [opts] <file-or-URL>` | Detect the model from the root element/key, then run schema and constraint validation |
| `convert --to=FORMAT [opts] <src> [dest]` | Convert JSON/XML/YAML. No dest means stdout |
| `resolve-profile --to=FORMAT [opts] <profile> [dest]` | Resolve a profile into a catalog. No dest means stdout |
| `catalog\|profile\|component-definition\|ssp\|ap\|ar\|poam validate` | Model-specific validate. **Deprecated** (prints `This command path is deprecated. Please use 'validate'.`) but gives model-scoped JSON schema errors |
| `<model> convert` | Model-specific convert. Deprecated, same flags as `convert` |
| `profile resolve` | Deprecated alias of `resolve-profile`, same flags |
| `metaschema validate <module>` | Validate a Metaschema module (e.g. OSCAL's `oscal_complete_metaschema.xml`) |
| `metaschema generate-schema --as=JSON\|XML <module> [dest]` | Generate JSON Schema or XSD. `--inline-types`, `--overwrite` |
| `metaschema generate-diagram <module> [dest]` | Diagram of a module. `--overwrite` |
| `metaschema list-allowed-values <module> [dest]` | YAML list of allowed-values constraints. `-c`, `--overwrite` |
| `metaschema validate-content -m <module> <file>` | Validate any content against any Metaschema module. Same flags as `validate`, plus `-m` |
| `metaschema convert --to=FORMAT -m <module> <src> [dest]` | Convert content bound to any module |
| `metaschema metapath eval -e <expr> [-m <module> -i <doc>]` | Evaluate Metapath. Without `-i`, only context-free expressions (`1 + 1`). `-i` without `-m` gives exit 7 `Must use 'FILE_OR_URL' to specify the Metaschema module.` |
| `metaschema metapath list-functions` | All Metapath functions, including OSCAL ones (`has-oscal-namespace`, `resolve-profile`, `resolve-reference`) |
| `list-allowed-values [dest]` | Deprecated: use `metaschema-cli list-allowed-values`. Dumps OSCAL's allowed values as YAML. `-c`, `--overwrite` |
| `shell-completion <bash\|zsh>` | Completion script. `--to <file>` |

## Validation flags (`validate`, `<model> validate`, `metaschema validate`, `metaschema validate-content`)

| Flag | Effect |
|---|---|
| `--as <FORMAT>` | Force the source format: `XML`, `JSON`, `YAML` (case-insensitive) |
| `-c <URL>` | External constraint file. **Takes several values**, so it swallows a following positional argument: put the document before `-c`, or end with `--`. Repeatable |
| `-o <FILE>` | Write SARIF 2.1.0 to FILE. Findings then go **only** to the file. The console shows just `is invalid` |
| `--sarif-include-pass` | Add passing constraint evaluations to SARIF |
| `--sarif-timing` | Per-constraint and per-phase timing in SARIF (needs `-o`; experimental) |
| `--disable-schema-validation` | Skip JSON Schema/XSD checks |
| `--disable-constraint-validation` | Skip all Metaschema/OSCAL constraints, external `-c` rules included. Also stops import following |
| `--path-format <FORMAT>` | `auto` (default: JSON pointer for JSON/YAML, XPath for XML), `metapath`, `xpath`, `jsonpointer` |
| `--threads <count>` | Parallel constraint validation (default 1; experimental; prints a notice) |

## convert / resolve-profile flags

| Flag | `convert` | `resolve-profile` |
|---|---|---|
| `--to <FORMAT>` (required, else exit 3 `Missing required option: to`) | ✓ | ✓ |
| `--overwrite` (else exit 7 `already exists and the '--overwrite' option was not provided`) | ✓ | ✓ |
| `--as <FORMAT>` | — | ✓ |
| `--relative-to <uri>` (make generated hrefs relative to this resource; also fills the `source-profile` link) | — | ✓ |
| `--pretty-print` (canonical OSCAL key order) | — | ✓ |

## Exit codes (from `dev.metaschema.cli.processor.ExitCode`, confirmed by runs)

| Code | Name | Seen when |
|---|---|---|
| 0 | OK | Valid (warnings/info allowed); conversion/resolution succeeded |
| 1 | FAIL | Validation findings at ERROR/CRITICAL; also a broken Metapath in a `-c` rule |
| 2 | IO_ERROR | Source doesn't exist; `-c` file missing; malformed datatype (e.g. `Value 'not-a-uuid' is not a valid UUID`, reported as `java.io.IOException: Malformed data`); XML whose elements don't fit the model (`Expected XML END_ELEMENT …`) |
| 3 | INVALID_COMMAND | Unknown command or option (`Unrecognized option: -e`), missing `--to` |
| 4 | INVALID_TARGET | (not observed) |
| 5 | PROCESSING_ERROR | Import href can't be loaded (`FODC0002`); unknown `set-parameters` param-id; Metapath syntax error in `eval` (`MPST0003`); message expression error in a `-c` rule |
| 6 | RUNTIME_ERROR | Unparseable JSON (`A JSONObject text must end with '}'`); JSON→XML conversion failure (leaves partial output) |
| 7 | INVALID_ARGUMENTS | Missing positional (`Missing required arguments: <file-or-URI-to-validate>`), destination exists, `-i` without `-m` |

On 2 and 6 the tool stops at the first problem. Fix it and re-run to see the next one.

## Output streams

| Stream | Content |
|---|---|
| stdout | `Validating '<uri>' as JSON.`, `Loading '<constraint file>'`, `Validation identified the following issues:`, `[WARNING]`/`[INFO]` findings, `The file '<uri>' is valid.`, `Converting …`, `Generated XML file: …`, converted/resolved documents when no destination is given, the deprecation notice, unknown-field notices (`Skipping unhandled JSON field 'x'`) |
| stderr | `[CRITICAL]` schema findings (prefixed `FATAL:`), `[ERROR]` constraint findings, `The file '<uri>' is invalid.`, all error messages |

Finding format: `[LEVEL] [<path>] <constraint-id>: <message>`. Schema findings: `FATAL: [CRITICAL] [#/json/pointer] #/json/pointer: <message> [<uri>]`.

## Version banner

`oscal-cli --version` prints (with ANSI bold):

```
oscal-cli 3.2.0 built at 2026-05-14 23:19 from branch f0fb6d8… at https://github.com/metaschema-framework/oscal-cli
liboscal-java 7.2.0 …
oscal  built at … https://github.com/usnistgov/OSCAL.git
metaschema-java 3.0.0.M4 …
metaschema 3.0.0.M4 …
```

Runtime: `JAVA_HOME` selects the JVM. Pass JVM options such as `-Xmx2g` via `JAVA_OPTS` for large documents.
