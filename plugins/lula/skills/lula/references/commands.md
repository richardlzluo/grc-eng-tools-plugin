# lula v0.16.0 command reference

Taken from `--help` for every command in v0.16.0 (Lula 1), plus observed behaviour. Global flag: `-l, --log-level warn|info|debug|trace` (default info). `lula <cmd> --help` is always safe.

**Streams:** almost all output (progress, results, errors, JSON from `dev get-resources` and `report`) goes to **stderr**, mixed with spinner and ANSI codes. Strip them with `sed 's/\x1b\[[0-9;]*m//g'`. Use `-o` files for machine-readable output. `tools template` (without `-o`) and `tools uuidgen` print to stdout. Commands that return errors through cobra print `Error: …`, then the **full usage text**, then `Error: …` again. The first line is the one that matters. A `NOTE Saving log file to /tmp/lula-*.log` line comes first on most commands.

**Config:** `lula-config.yaml` in the current directory, or `LULA_CONFIG=<path>`. Keys: `log_level`, `target`, `summary`, `constants`, `variables`. Env `LULA_<KEY>` (e.g. `LULA_TARGET`) overrides the file, and a flag overrides both. When used, `Using config file …` is logged.

## validate

`lula validate -f <component-definition> [flags]`

| flag | meaning |
|---|---|
| `-f, --input-file` | component definition (YAML/JSON; schema-checked on load) |
| `-o, --output-file` | assessment results to create or append to (default `assessment-results.yaml` next to the input) |
| `-t, --target` | one control-implementation `source` or `framework` value (default: all) |
| `--confirm-execution` | allow executable validations without prompting |
| `--non-interactive` | never prompt; executable validations become not-satisfied |
| `--run-tests` | run each validation's `tests`, write `test-results-<source>-<ts>.yaml` next to `-o` |
| `--save-resources` | write `resources/<uuid>.json` evidence next to `-o` |
| `-s, --set` | template overrides `.const.k=v` / `.var.k=v` |

Exit 0 for any compliance result (including failed tests). Exit 1 for an invalid or missing component, a schema error or an unknown target. **Hangs at a prompt** if an executable validation is present and neither execution flag is given. (The help examples write `lula dev validate … --non-interactive`, but that flag belongs to `lula validate`.)

## evaluate (alias `eval`)

`lula evaluate -f <ar> [-f <ar2>] [-t target] [-s]`

| flag | meaning |
|---|---|
| `-f, --input-file` (repeatable) | one file (threshold + latest inside) or two files (older = threshold) |
| `-t, --target` | compare only results with this target prop |
| `-s, --summary` | print a per-observation comparison table |

Exit 1 on `failed to meet established threshold`, or when the file doesn't exist. Exit 0 on pass, on "less than 2 results … no comparison possible", and on an unknown `-t`. **Rewrites the input file** (threshold props) on pass.

## report

`lula report -f <component-definition> [--file-format table|json|yaml]`

Prints the component title and control counts per source and per framework. Only component definitions are supported: assessment results and profiles exit 1 (`reporting does not create reports for … at this time`). JSON/YAML output is printed **inside a log line on stderr**, not as a clean document.

## generate (aliases `g`, `gen`)

Persistent flags: `-f, --input-file` (manifest, unused by the subcommands below), `-o, --output-file`.

`lula generate component` (alias `c`)

| flag | meaning |
|---|---|
| `-c, --catalog-source` | catalog path or URL (OSCAL ≤ 1.1.3) |
| `-p, --profile` | profile path or URL to take controls from |
| `-r, --requirements` | control ids, e.g. `ac-2,ac-2.1,sc-8` |
| `--component` | component title (default `Component Title`) |
| `--framework` | adds a `framework` prop to the control implementation |
| `--remarks` | parts to copy into remarks: `statement` (default), `guidance`, `assessment-objective`, … |
| `-o` | output file; an existing file is merged by component uuid, so a re-run appends a duplicate component |

`lula generate profile` (alias `p`): `-s, --source` catalog/profile; `-i, --include` ids, `-e, --exclude` ids or `-a, --all`; `-o` (without it, writes `profile.yaml`). Unknown ids are kept.

`lula generate system-security-plan` (alias `ssp`): `-p, --profile`, `-c, --components` (comma list), `--remarks` (default `[statement]`), `-o` (default `system-security-plan.yaml`). Leaves `TODO` placeholders and drops ids not in the catalog.

## dev (alias `d`)

Persistent: `-s, --set` template overrides.

`lula dev validate`

| flag | meaning |
|---|---|
| `-f, --input-file` | validation file; default `0` = **stdin** (waits `-t` seconds) |
| `-e, --expected-result` | expected pass (`true`, default) or `-e=false`; a mismatch exits 1 |
| `-r, --resources-file` | use this JSON instead of querying the domain |
| `--run-tests` | run `tests`; any failure exits 1 |
| `--print-test-resources` | write `<test-name>.json` next to the validation |
| `--confirm-execution` | allow executable domains (no `--non-interactive` here; it prompts otherwise) |
| `-o, --output-file` | dumps the internal validation struct (rarely useful) |
| `-t, --timeout` | stdin wait in seconds, `-1` = forever (default 1) |

Output: `Observations: --> validate.msg: …` and `Validation completed with N passing and M failing results`.

`lula dev get-resources -f v.yaml [-o res.json] [--confirm-execution] [-t sec]`: domain output only. Without `-o` the JSON goes to stderr.

`lula dev lint -f a.yaml,b.yaml [-r result.json]`: checks validations against the schema. Exit 1 on failure, but the reasons appear **only** in `-r` (JSON `errors[]` with `instanceLocation`, `error`).

## tools (alias `t`)

| command | flags and behaviour |
|---|---|
| `tools lint -f a,b [-r result.json]` | OSCAL schema check (auto-detects the model and version, ≤1.1.3). Prints a JSON result per file to stderr. Exit 1 if any fails or the version is unsupported |
| `tools upgrade -f doc [-v 1.1.3] [-o out] [-r result.json]` | validate against `-v` and set `oscal-version`. Overwrites the input without `-o`. 1.2.x input fails (`version 1.2.3 is not supported`) |
| `tools compose -f comp [-o out] [-r mode] [--render-validations] [-s ...]` | inline linked validations into back-matter. Default output `<name>-composed.yaml` |
| `tools template -f file [-o out] [-r masked\|constants\|non-sensitive\|all] [-s ...]` | render templates. Default `masked`, stdout without `-o` |
| `tools print (--resources\|--validation) -a ar [-c comp] -u <observation-uuid> [-o out]` | show the evidence JSON (needs `--save-resources`) or the validation behind an observation |
| `tools uuidgen [source]` | random uuid, or a deterministic v5 uuid from `source` |

## console (alias `ui`)

`lula console -f a.yaml,b.yaml [-c comp-out.yaml] [-a ar-out.yaml]`: an interactive terminal UI for browsing and editing component definitions and assessment results. It needs a TTY, so don't run it from the agent. Suggest it to the user instead.

## version

`lula version` prints `v0.16.0`.

## completion

`lula completion bash|zsh|fish|powershell`
