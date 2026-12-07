# CI gates, output formats and sharing policies

Checked with conftest 0.71.1.

## Exit codes (observed)

| Situation | `test` | `test --fail-on-warn` | `test --no-fail` |
|---|---|---|---|
| all pass | 0 | 0 | 0 |
| warnings only | 0 | **1** | 0 |
| failures | 1 | **2** | 0 |
| parse error, missing policy dir, `no policies found`, unknown file type, rule without `msg`, built-in error with `--show-builtin-errors` | 1 | **1** | **1** |
| wrong `-n`, or no rules in the namespace | **0** (`0 tests`) | 0 | 0 |

Because errors share exit code 1, a CI step should also check that tests actually ran.

## Gate recipes

Fail on violations, print a table for humans, keep JSON for evidence:

```bash
set -o pipefail
conftest test -p policy -n terraform.aws -o json infra/ > conftest-results.json
rc=$?                                   # 0 pass, 1 failures or error
conftest reformat -o table conftest-results.json   # exits 0 on valid JSON; if conftest errored the file is empty and this prints "failed to parse JSON input: EOF"
exit $rc
```

Guard against a silent `0 tests` (wrong namespace, policies not found):

```bash
out="$(conftest test -p policy -n k8s --no-color k8s/)"; rc=$?
printf '%s\n' "$out"
printf '%s\n' "$out" | grep -q '^0 tests' && { echo "no policies evaluated"; exit 3; }
exit $rc
```

With JSON output: `jq '[.[] | .successes + (.failures|length) + (.warnings|length) + (.exceptions|length)] | add'` must be > 0. The output is empty, not JSON, when conftest errors.

Treat warnings as blocking but tell them apart from errors:

```bash
conftest test --fail-on-warn -p policy infra/ 2>err.txt; rc=$?
[ -s err.txt ] && { cat err.txt; exit 1; }     # error, not warnings
exit $rc                                       # 1 = warnings, 2 = failures
```

Add `--show-builtin-errors` (and `--strict` if the policies are clean) in CI so broken built-in calls fail loudly.

## Output formats

`-o json|sarif|junit|github|azuredevops|tap|table|stdout` on `test` and `verify`. To get several formats from one run, save `-o json` and convert it with `conftest reformat -o <fmt> <file>` (or stdin).

| Format | Use | Caveat |
|---|---|---|
| `json` | Evidence, post-processing, control mapping | Keeps metadata (`controls`, `query`) and `loc` |
| `sarif` | GitHub code scanning and other SARIF consumers | `ruleId` is `<ns>/deny` or `<ns>/warn`, so rule suffixes collapse into one rule |
| `github` | Annotations in a GitHub Actions log | `--github-hide-passed` drops groups for clean files; uses `_loc` |
| `junit` | Test-report UIs | `--junit-hide-message` keeps the message out of the test name |
| `azuredevops`, `tap`, `table` | As named | Metadata dropped |

GitHub Actions (official image):

```yaml
jobs:
  conftest:
    runs-on: ubuntu-latest
    container: openpolicyagent/conftest:v0.71.1
    steps:
      - uses: actions/checkout@v4
      - run: conftest verify -p policy
      - run: conftest test -p policy -n terraform.aws -o github infra/
```

## pre-commit

Hook ids from the conftest repo: `conftest-test`, `conftest-verify`, `conftest-doc` (fails if generated docs changed), `conftest-fmt`, `conftest-pull`.

```yaml
repos:
  - repo: https://github.com/open-policy-agent/conftest
    rev: v0.71.1
    hooks:
      - id: conftest-verify
        args: [--policy, policy]
      - id: conftest-test
        args: [--policy, policy, --namespace, k8s]
        files: ^k8s/.*\.ya?ml$
```

## Sharing policies

```bash
conftest pull git::https://github.com/<org>/<repo>.git//policy?ref=v1.2.0   # into ./policy
conftest pull -p vendor/policy oci://registry.example.com/team/policies:1.2.0
conftest pull https://example.com/policy/deny.rego
conftest push registry.example.com/team/policies:1.2.0                      # pushes ./policy as an OPA bundle
conftest push -p policy -d policy/data registry.example.com/team/policies:1.2.0
conftest test --update oci://registry.example.com/team/policies:1.2.0 deploy.yaml
```

- Use the `oci://` scheme for private registries, otherwise conftest guesses the type from the hostname. Registry auth comes from the Docker credential store (`docker login`). `--tls=false` is for local plain-HTTP registries.
- `pull` **refuses to overwrite** an existing file (`policy file already exists at …`, exit 1). Git sources update an existing checkout in place. `test --update` downloads into the **first** `-p` directory and overwrites.
- An absolute `-p` on `pull` is re-rooted under the current directory (`./abs/path/...`) unless you pass `--absolute-paths`.
- A local-path source is installed as a **symlink** to the original, not a copy.
- Pin a tag or ref. Pulled policies run with full Rego built-ins (including `http.send`). Review them before running in CI, or restrict them with `--capabilities <file>`.

## Plugins

`conftest plugin install <path|url>` installs into `~/.conftest/plugins` (or under `XDG_DATA_HOME`/`XDG_DATA_DIRS` if `.conftest/plugins` exists there). Each plugin becomes a subcommand (`conftest kubectl …`) described by a `plugin.yaml` (`name`, `version`, `usage`, `description`, `command`, with `$CONFTEST_PLUGIN_DIR` for bundled executables). A plugin exit code of 1 or 2 is passed through as a test failure. Plugins run arbitrary commands, so install only ones the user asked for.
