# CI gates, batch evaluation, bundles and server mode

Checked with OPA 1.21.4.

## Exit codes

| Code | When |
|---|---|
| 0 | Success. `eval`/`exec` without `--fail*`, even for undefined results |
| 1 | A `--fail`, `--fail-defined` or `--fail-non-empty` condition hit; `opa check` errors; `opa test --fail-on-empty` with no tests |
| 2 | Load, parse, type or eval errors (e.g. `eval_conflict_error`); `opa test` with a failing test, a missed `--threshold`, or skipped tests without `-z`; `opa fmt --fail` with unformatted files |

## Gate recipes for `opa eval`

Tested against a passing input (no violations) and a failing one:

| Query | Flag | No violations | Violations | Use? |
|---|---|---|---|---|
| `data.pkg.deny[_]` | `--fail-defined` | 0 | 1 | **yes** |
| `data.pkg.compliant = true` | `--fail` | 0 | 1 | **yes** |
| `not data.pkg.compliant` | `--fail-defined` | 0 | 1 | yes |
| `data.pkg.deny` | `--fail-defined` | **1** | 1 | no: an empty set is defined |
| `data.pkg.deny` | `--fail` | 0 | 0 | no: an empty set isn't undefined |
| `data.pkg.compliant` (with default false) | `--fail` | 0 | **0** | no: `false` is defined |
| `data.pkg.compliant == true` | `--fail` | 0 | **0** | no: a lone comparison returns `false` |
| `count(data.pkg.deny) > 0` | either | — | — | no: returns `true`/`false`, always defined |

Print the findings and gate in one call:

```bash
opa eval -d policy/ -i input.json -f raw --fail-defined 'data.pkg.deny[_]'
# one violation per line on stdout; exit 1 if any
```

Run `opa check --strict policy/`, `opa fmt --fail -l policy/` and `opa test policy/ --coverage --threshold N` as separate steps before the gate.

## `opa exec`: one decision over many evidence files

```bash
opa exec -b policy/ --decision compliance/aws/s3/deny inputs/            # every .json/.yaml under inputs/
opa exec -b policy/ --decision compliance/aws/s3/deny --fail-non-empty inputs/
cat one.json | opa exec -b policy/ --decision compliance/aws/s3/deny -I
```

Output is `{"result":[{"decision_id","path":"<file>","result":<value>}]}`, one entry per file. `jq '.result[] | select(.result != []) | {path, result}'` lists the files that failed.

- `--decision` is a slash path **without** `data`. `data.compliance.aws.s3.deny` is silently undefined (per-file `opa_undefined_error`, exit 0).
- The policy comes only from `-b` (a directory or `.tar.gz`). `-d` is an unknown flag here.
- For a set decision, use `--fail-non-empty` (it treats `[]` as passing). `--fail-defined` fails on `[]` as well.
- When a gate fires, exec prints a JSON log line on stderr, e.g. `there were 1 failures and 0 errors counted in the results list`, and exits 1.

## Bundles

A bundle is a `.tar.gz` (or directory) of `.rego` files, `data.json`/`data.yaml` files, an optional `.manifest` and an optional `.signatures.json`.

```bash
opa build -b policy/ --ignore '*_test.rego' -r "$(git rev-parse --short HEAD)" -o bundle.tar.gz
opa inspect bundle.tar.gz          # manifest (revision, roots, rego version) + namespaces
opa inspect -a bundle.tar.gz       # + annotations: a control inventory
```

- Run from the project root with **relative** paths. File paths are stored as given, so an absolute path ends up inside the archive.
- Test files are bundled unless you pass `--ignore '*_test.rego'`.
- In bundle mode (`-b`), only files named `data.json`/`data.yaml` count as data, rooted at their directory: `policy/a/b/data.json` becomes `data.a.b`. Without `-b`, every `.json`/`.yaml` loads.
- `.manifest` is JSON, e.g. `{"revision":"r1","roots":["compliance"]}`. `roots` limits which `data` paths the bundle may own. `-r` overrides the revision.
- `-t wasm` / `-t plan` and `-O` need at least one `-e <entrypoint>` (e.g. `-e compliance/aws/s3/deny`) or entrypoint annotations.

### Signing

```bash
openssl genrsa -out private.pem 2048 && openssl rsa -in private.pem -pubout -out public.pem
opa build -b policy/ --ignore '*_test.rego' --signing-key private.pem -o bundle.tar.gz   # adds /.signatures.json (RS256)
opa build -b bundle.tar.gz --verification-key public.pem -o verified.tar.gz             # verify; wrong key: exit 1 "failed to verify JWT signature"
opa sign -b policy/ --signing-key private.pem -o policy/                                # write .signatures.json for a directory
opa run -s -b bundle.tar.gz --verification-key public.pem                               # the server verifies on load
```

`opa eval -b signed.tar.gz` does **not** verify signatures. Verify with `build --verification-key` or `run --verification-key`. Ask before generating or overwriting keys, and never print private key contents.

## Server mode (only when the user asks)

```bash
opa run -s -a localhost:8181 --skip-version-check policy/     # or -b bundle.tar.gz; add -w to reload on change
curl -s -X POST localhost:8181/v1/data/compliance/aws/s3/deny -H 'Content-Type: application/json' -d "{\"input\": $(cat input.json)}"
curl -s localhost:8181/health                                 # {} when healthy
```

- Wrap the request body in `{"input": …}`. Posting the raw document returns `{"result":[], "warning":{"code":"api_usage_warning","message":"'input' key missing from the request"}}`. That looks like "no violations", but the policy never saw the input.
- An undefined path returns `{}`, not an error.
- Authentication is off by default (`--authentication token|tls`, `--authorization basic`). Bind to localhost unless the user wants otherwise, and stop any server you started.
