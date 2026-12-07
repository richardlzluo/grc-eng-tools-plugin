# conftest 0.71.1 command reference

Taken from `conftest <cmd> --help` for conftest 0.71.1 (OPA 1.21.1). `-h/--help` works everywhere. The global flag is `-c/--config-file <path>`. Without it, `conftest.{toml,yaml,json}` in the working directory is read if present. Every flag can also be set as `CONFTEST_<FLAG>` (upper case, dashes become underscores). Precedence: flag > env > config file.

## Commands

| Command | Purpose | Key flags |
|---|---|---|
| `test <path>…` | Evaluate files/directories (or `-` for stdin) against policies | `-p/--policy <dir>` (repeatable, default `policy`); `-n/--namespace <pkg>` (repeatable, globs, default `main`); `--all-namespaces`; `-d/--data <path>` (repeatable); `-o/--output stdout\|json\|tap\|table\|junit\|github\|azuredevops\|sarif`; `--fail-on-warn`; `--no-fail`; `--quiet`; `--combine`; `--parser <name>`; `--ignore <regex>` (paths to skip when walking directories); `--stdin-filename <name>`; `--suppress-exceptions` (hide EXCP lines; still counted); `--show-builtin-errors`; `--strict`; `--rego-version v0\|v1` (default v1); `--capabilities <file>`; `--trace`; `-u/--update <url>` (download into the first `-p` dir, overwriting, then test); `--tls` (default true); `--proto-file-dirs`; `--junit-hide-message`; `--github-hide-passed`; `--no-color` |
| `verify [path…]` | Run `test_*` rules in `*_test.rego` files | `-p` (default `policy`); `-d`; `-n` (globs; empty means all namespaces); `-o` (same formats); `--report full\|notes\|fails`; `--var-values` (values in the failing expression); `--trace`; `--show-builtin-errors`; `--strict`; `--rego-version`; `--capabilities`; `--quiet`; `--no-color` |
| `parse [file…]` | Print the parsed input as JSON, exactly what `input` will be | `--parser <name>`; `--combine` |
| `fmt <path>…` | Format Rego **in place** | `--check` (exit 1 with `Error: files not formatted`; doesn't list files, so use `opa fmt -l` if available); `--rego-version` |
| `doc <path>…` | Markdown docs from `# METADATA` annotations, one `<dir>.md` per policy directory | `-o/--outDir <dir>` (**must already exist**); `-t/--template <go-template>` |
| `pull <url>` | Download policies (go-getter: OCI, git, http(s), s3, gcs, local) | `-p/--policy <dir>` (default `policy`); `--absolute-paths` (otherwise an absolute `-p` is re-rooted under `.`); `-s/--tls` |
| `push <repo[:tag]> [dir]` | Push the policy dir as an OPA bundle to an OCI registry (ORAS) | `-p/--policy` (default `policy`); `-d/--data` (default: the policy dir); `--rego-version`; `-s/--tls` |
| `reformat [file…]` | Convert saved `-o json` results (file or stdin) to another format | `-o/--output`. Exits 0 even when the results contain failures, because it doesn't recompute the gate. Exits 1 on empty or invalid JSON |
| `plugin install <path\|url>` | Install a plugin into `~/.conftest/plugins` (XDG aware) | — |
| `completion <shell>` | Shell completion script | — |

`conftest -v`/`--version` prints `Conftest: 0.71.1` and `OPA: 1.21.1`.

## Exit codes

| Command | 0 | 1 | 2 |
|---|---|---|---|
| `test` | no failures (warnings allowed) | failures **or any error** | — |
| `test --fail-on-warn` | no failures, no warnings | warnings only **or any error** | failures |
| `test --no-fail` | always for findings | errors still exit 1 | — |
| `verify` | all tests pass, **or no tests found** | a test failed, or an error | — |
| `fmt --check` | formatted | unformatted | — |
| `pull` | downloaded | error, including `refusing to overwrite` an existing file | — |

## Parsers and detection

Valid `--parser` values: `codeowners cue cyclonedx dockerfile edn groovy hcl1 hcl2 hocon ignore ini json jsonnet nginx properties spdx textproto toml vcl xml yaml dotenv`.

Detection by name or extension:
- `Dockerfile`, `Dockerfile.*`, `*.dockerfile` → dockerfile
- `.yml`/`.yaml` → yaml; `.tf`/`.tfvars`/`.hcl` → **hcl2** (use `--parser hcl1` for HCL1)
- `.gitignore`/`.dockerignore` → ignore; `.env`, `.env.*`, `*.env` → dotenv
- `nginx.conf` → nginx; `Jenkinsfile`, `Jenkinsfile.*`, `.groovy` → groovy; `CODEOWNERS` → codeowners
- Otherwise the extension must equal a parser name (`.json`, `.toml`, `.ini`, `.cue`, `.xml`, `.jsonnet`, `.properties`, `.hocon`, `.edn`, `.vcl`, textproto extensions)
- Stdin (`-`) → yaml, unless you pass `--parser`
- SBOMs in `.json` are parsed as plain JSON unless you pass `--parser cyclonedx`/`spdx`

When walking a directory, files with no matching parser are skipped silently. A file named explicitly with no matching parser fails with `unknown parser: <ext>`.

## Output shapes

- Default: `FAIL|WARN|EXCP - <file> - <namespace> - <msg>` then `N tests, P passed, W warnings, F failures, E exceptions`. `PRNT <file>:<line>: …` lines carry `print()` output.
- `-o json`: one object per file/document and namespace: `{"filename","namespace","successes":<n>,"failures":[{"msg","loc"?,"metadata":{…,"query":"data.<ns>.<rule>"}}],"warnings":[…],"exceptions":[{"msg":"data.<ns>.exception[_][_] == \"<id>\""}]}`. Empty lists are omitted.
- `-o sarif`: SARIF 2.1.0 with `ruleId` `<ns>/deny` or `<ns>/warn`. Rule suffixes are lost (`metadata.query` lands in rule `properties`). `invocations[0].exitCode` mirrors the exit code.
- `-o github`: `::error file=…,line=…::msg` annotations. With `_loc` in the result, it annotates that file/line plus an `(ORIGINATING FROM …)` line on the tested file.
- `-o junit`, `tap`, `table`, `azuredevops`: CI formats; they drop metadata.
- `verify` output names each test by query, `data.<pkg>.test_<name>`. With `-o json`, the namespace is empty.

## Built-ins added by conftest

- `parse_config(<parser>, <string>)`: parse inline config with any parser above.
- `parse_config_file(<path>)`: parse a file. The path is relative to the Rego file that calls it.
- `parse_combined_config_files([<paths>])`: like `--combine` (list of `{"path","contents"}`).

Failures in these are silent unless you pass `--show-builtin-errors`.

## `data.conftest`

- `data.conftest.file.name`: base name of the file under test (`-` for stdin, `Combined` with `--combine`)
- `data.conftest.file.dir`: absolute directory of the file (the working directory for stdin)
