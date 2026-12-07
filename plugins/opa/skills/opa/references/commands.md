# OPA 1.21.4 command reference

Taken from `opa <cmd> --help` for OPA 1.21.4 (Rego v1). `-h/--help` works everywhere. Nearly every command that reads Rego also accepts `--v0-compatible` (parse v0 syntax), `--capabilities <version|file>` (restrict built-ins to an OPA version's set), and `--ignore <names>` (skip files and directories during loading, e.g. `--ignore '*_test.rego' --ignore '.*'`).

## Loading policy and data

- `-d/--data <path>`: (eval, bench, deps) load a file or directory. For a directory, every `*.rego`, `*.json` and `*.yaml` under it is loaded recursively. Repeatable.
- `-b/--bundle`: in eval, bench, deps and exec it takes a path (bundle directory or `.tar.gz`) and is repeatable. In test, check, build, sign and run it is a **switch** that makes the positional paths load as bundles. In bundle mode only files named `data.json`/`data.yaml` are data, and a `.manifest` is honoured.
- `-i/--input <file>`: the input document. `-I/--stdin-input` reads it from stdin.
- `-s/--schema <file|dir>`: a JSON Schema for `input`, or a directory of schemas for `# METADATA` `schemas:` annotations (`<dir>/input.json` is `schema.input`).
- `opa run` also accepts `<dotted.path>:<file>` to mount a file at a data path, and `repl.input:<file>` to set the REPL input.

## Commands

| Command | Purpose | Key flags |
|---|---|---|
| `eval <query>` | Evaluate a query | `-d`, `-b`, `-i`, `-I`, `-s`; `-f json\|values\|bindings\|pretty\|source\|raw\|discard` (default json); `--fail` (exit 1 if the result is undefined; a `false` or `[]` value still exits 0), `--fail-defined` (exit 1 if defined, `[]` included); `--package <pkg>` and `--import` (shorten query refs); `--explain off\|full\|notes\|fails\|debug`; `--coverage`, `--profile`, `--metrics`, `--instrument`; `-S/--strict`; `--strict-builtin-errors`; `-p/--partial` with `-u/--unknowns` (partial eval); `-O <n>` with `-e <entrypoint>` (optimize); `-t rego\|wasm`; `--timeout` |
| `test <path>…` | Run `test_*` rules; `todo_*` rules are reported as SKIPPED | `-v`; `-r/--run <regex>`; `-c/--coverage` (JSON coverage report); `--threshold <pct>` (exit 2 if below); `-f pretty\|json\|gobench`; `--var-values`; `--explain fails\|full\|notes\|debug` (default fails); `-z/--exit-zero-on-skipped`; `--fail-on-empty` (exit 1 if no tests ran); `-b` (bundle mode); `-s`; `--bench`; `-w/--watch`; `-p/--parallel`; `--timeout` (default 5s) |
| `check <path>…` | Parse and compile; no output on success | `-S/--strict` (unused imports and similar become errors); `-s` (schema type-checking); `-f pretty\|json`; `-b`; `-m/--max-errors` (default 10); `--v0-v1` (must be valid in both) |
| `fmt [path…]` | Format Rego (stdin if no path) | `-w` (in place); `-l` (list files that would change); `-d` (diff); `--fail` (exit 2 with `unexpected diff` if anything would change); `--v0-v1` (output valid in v0 and v1); `--v0-compatible`; `--drop-v0-imports` (remove `import rego.v1` / `future.keywords`; has no effect on stdin) |
| `exec <path>…` | Evaluate a decision for every input file under the paths (`.json`/`.yaml`) | `-b <bundle>` (repeatable; no `-d`); `--decision a/b/c` (slash path, no `data.`; default `/system/main`); `--fail`, `--fail-defined`, `--fail-non-empty` (exit 1); `-I` (stdin); `-c/--config-file`, `--set`, `--set-file`; `--timeout`; `-l/--log-level` (default error) |
| `build <path>…` | Build a bundle (default `bundle.tar.gz`) | `-o`; `-b` (paths are bundles; their `.manifest` is kept); `-r/--revision`; `--ignore`; `-t rego\|wasm\|plan`; `-e <entrypoint>` (required for wasm/plan or `-O`); `-O <n>`, `--prune-unused`; `--signing-key`, `--signing-alg` (default RS256), `--claims-file`, `--verification-key`, `--verification-key-id`, `--scope`, `--exclude-files-verify`; `--capabilities`; `--follow-symlinks` |
| `sign <path>…` | Write `.signatures.json` for bundle files | `-b`; `--signing-key` (HMAC secret or PEM path); `--signing-alg`; `--claims-file`; `-o/--output-file-path` (default `.`) |
| `inspect <path>` | Summarize a bundle, directory or `.rego` file: manifest, namespaces, signatures, Wasm | `-a/--annotations` (also print `# METADATA`); `-f pretty\|json` |
| `deps <query>` | Base documents (`input.*`, data) and rules a query depends on | `-d`, `-b`, `-f pretty\|json` |
| `parse <file>` | Print the AST | `-f pretty\|json`; `--json-include locations,-comments` |
| `bench <query>` | Benchmark a query | same loading flags as eval; `--count`; `--e2e` (against a server it starts); `-f pretty\|json\|gobench` |
| `run [path…]` | REPL, or `-s` server | `-s`; `-a/--addr` (default `localhost:8181`); `-b`; `-w/--watch`; `-c`, `--set`; `--authentication token\|tls\|off`, `--authorization basic\|off`; TLS flags; `--log-level`, `--log-format`; `--skip-version-check`; `--verification-key` / `--skip-verify` for signed bundles |
| `capabilities` | List capability versions, or print one | `--current`, `--version vX.Y.Z`, `--file` |
| `version` | Version, Go version, platform, Rego version, Wasm availability | — |
| `completion` | Shell completion script | — |

## Output shapes

- `eval -f json`: `{"result":[{"expressions":[{"value":…,"text":"<query>","location":{…}}]}]}`. An undefined result is `{}`. Errors: `{"errors":[{"message","code","location"}]}`.
- `eval -f raw`: just the value(s); prints nothing when undefined. Best for scripts.
- `exec`: `{"result":[{"decision_id","path":"<input file>","result":…}]}`. Undefined gives `"error":{"code":"opa_undefined_error",…}` per file.
- `test -f json`: a list with one entry per test: `location`, `package`, `name`, `duration`, plus `fail: true`, `skip: true` and `output` only when they apply. `test --coverage` prints `{"files":{"<file>":{"covered":[…],"not_covered":[{start,end}…]}},"coverage":<pct>}`.
- Server: `POST /v1/data/<path>` with `{"input":…}` returns `{"result":…}`; an undefined path returns `{}`; `GET /health` returns `{}`.
