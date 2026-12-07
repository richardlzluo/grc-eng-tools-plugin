# Writing and testing Lula Validations (Lula 1, v0.16.0)

A Lula Validation answers one question about a system with satisfied or not-satisfied. The **domain** collects data and the **provider** evaluates it. Everything below was run with v0.16.0 unless marked "(docs)".

## Skeleton

```yaml
lula-version: ">=v0.16.0"        # optional; go-version constraint. Unmet or invalid = not-satisfied
metadata:
  name: check-server-protocol     # shown in output and observation descriptions
  uuid: 2f0e1c3a-7b4d-4c55-9a77-1b2c3d4e5f60   # `lula tools uuidgen`; must be RFC 4122 v1-5
domain:
  type: file                      # kubernetes | api | file
  file-spec: {...}                # <type>-spec matching the type
provider:
  type: opa                       # opa | kyverno
  opa-spec:
    rego: |
      package validate
      import rego.v1

      default validate := false
      validate if input.config.server.protocol == "https"
      msg := sprintf("protocol is %s", [input.config.server.protocol])
    output:
      validation: validate.validate     # default; <package>.<boolean rule>
      observations:
      - validate.msg                    # string values only; others dropped silently
tests:                            # optional; run with --run-tests
- name: https-passes
  expected-result: satisfied
  changes:
  - path: config.server.protocol
    type: update
    value: https
```

Schema rules that bite (the schema is `src/pkg/common/schemas/validation.json`):
- `rego` must match `.*\S\s\n.*`. Leave **at least one blank line** in the policy, or you get `schema is invalid ... does not match pattern`.
- `metadata.uuid` must match the RFC 4122 v1–5 pattern. Hand-typed `1111…` uuids fail.
- Several validations can share one file, separated by `---` (see links in oscal-workflows.md).

## Domains

The domain output is a JSON object whose top-level keys are the `name`s you give. The policy reads them as `input.<name>`. Always look at it first: `lula dev get-resources -f v.yaml -o res.json` (the JSON goes to stderr without `-o`).

### file

```yaml
domain:
  type: file
  file-spec:
    filepaths:
    - name: config            # -> input.config
      path: app.ini           # relative: see "Relative paths" below; absolute paths and URLs allowed
      parser: ini             # optional; inferred from the extension
```

**Relative paths** (observed in v0.16.0):

| run as | `path: app.ini` resolves against |
|---|---|
| `lula dev validate -f dir/v.yaml` | `dir/` (the validation's directory) |
| `cat v.yaml \| lula dev validate` | the current directory |
| `lula validate -f comp/component.yaml` (validation linked by `file:` or back-matter) | `comp/` (the **component's** directory), wherever the validation file lives |

With `validations/v.yaml` linked from `comp/component.yaml`, `dev validate` passes but `validate` records `NOT evaluated` / `stat comp/app.ini: no such file or directory`. Keep validations beside the component, or write paths relative to the component and test with `cd comp && lula dev validate < validations/v.yaml`.

Parsing uses conftest's parsers: cue, cyclonedx, dockerfile, dotenv, edn, hcl1, hcl2, hocon, ignore, ini, json, jsonc, jsonnet, properties, spdx, string, textproto, toml, vcl, xml, yaml. `parser: string` gives the whole file as one string. ini values are typed (`port = 3000` → number 3000). A missing file is an error (`source path error: stat …`), so the result is not-satisfied. Names and paths must be unique.

### api

```yaml
domain:
  type: api
  api-spec:
    options: {timeout: 30s, proxy: "...", headers: {Authorization: "Bearer {{ .var.token }}"}}
    requests:
    - name: health            # -> input.health
      url: https://svc/health
      method: get             # get (default) | post
      parameters: {k: v}
      body: '{"json": "string"}'
      executable: true        # forces a confirmation prompt; see SKILL rule 5
      options: {...}          # per-request override
```

The real shape in v0.16.0 (the docs show `status: 200`, which is wrong):

```json
"health":  {"status": "200 OK", "statuscode": 200, "response": {...parsed JSON...}, "raw": {...}},
"missing": {"status": "404 File not found", "statuscode": 404, "response": null, "raw": null}
```

Test `input.health.statuscode == 200`. `input.health.status == 200` is always false. A non-2xx response is not an error: you get the status and `response: null`. Requests with `executable: true` prompt before running (SKILL rule 5).

### kubernetes

```yaml
domain:
  type: kubernetes
  kubernetes-spec:
    resources:
    - name: podsvt
      resource-rule:
        group: ""               # "" = core; apps, networking.k8s.io, ...
        version: v1
        resource: pods          # plural API resource, not Kind (`kubectl api-resources`)
        namespaces: [validation-test]   # omit/"" = all namespaces or cluster-scoped
        name: my-pod            # optional; then the value is ONE object, else a LIST
        field:                  # optional, needs name: extract embedded data
          jsonpath: .data.config.yaml
          type: yaml            # json (default) | yaml
          base64: true          # for secrets
    wait: {group: apps, version: v1, resource: deployments, name: x, namespace: ns, timeout: 30s}
    create-resources:           # WRITES to the cluster (create, read, then delete)
    - name: testPod
      namespace: validation-test
      manifest: |
        ...
```

It uses the current kubeconfig context. With no cluster, `dev validate` errors (`unable to connect to the cluster`) and `validate` records not-satisfied with that remark. The order is create-resources → wait → resources. List vs object matters in Rego: `every pod in input.podsvt` for a list, `input.podvt.metadata…` for a named one. An empty list means "no resources" (OPA provider: `opa validation not performed - no resources to validate`), so the result is not-satisfied. (The cluster paths are from the docs and source; they weren't run here, because no cluster was available.)

## Providers

### opa

- The bundled OPA is **0.70, so Rego v0 by default**. Use `import rego.v1` for `if`/`contains`/`in`/`every`. Old `validate { ... }` v0 syntax still works.
- The decision is `data.<output.validation>` (default `validate.validate`). It must be a boolean `true` to pass. Undefined, `false` or non-boolean values fail. `default validate := false` keeps it defined.
- `output.observations`: rule paths whose **string** values go to the observation `remarks` (`validate.msg: protocol is https`). Non-string or undefined values are skipped silently (debug log only).
- Custom modules: `modules: {lib.tls: lib.rego}` (path relative to the validation file), then `import data.lib.tls`. The module name `validate.rego` is reserved.
- If the package isn't `validate`, set `output.validation: mypkg.rule`.

### kyverno (kyverno-json)

```yaml
provider:
  type: kyverno
  kyverno-spec:
    policy:
      apiVersion: json.kyverno.io/v1alpha1
      kind: ValidatingPolicy
      metadata: {name: tls}
      spec:
        rules:
        - name: min-tls
          assert:
            all:
            - check:
                health:                 # top-level domain key
                  response: {tls: {min_version: "1.3"}}
                # for lists: ~.podsvt: {spec: {~.containers: {image: {(ends_with(@, ':latest')): false}}}}
    output:
      validation: tls.min-tls           # comma list of policy.rule pairs
      observations: [tls.min-tls]
```

Observations print like `tls,min-tls-0,0: FAIL:` (policy, rule index, assertion index).

## Tests (`tests:`)

Each test copies the domain output, applies `changes`, re-runs the policy and compares the result with `expected-result` (satisfied | not-satisfied). There's no fixture file: tests mutate the live resources collected at run time, so they need the domain to be reachable.

Change types: `update` (default, replaces lists), `add` (appends to lists), `delete` (no value). `value` is a string. Use `value-map` for maps or non-string values, set on the parent key: `{path: foo, type: update, value-map: {bar: 0}}`. All keys but the last must exist.

Path syntax (kyaml-based): `config.server.protocol`; a list filter `pods[metadata.namespace=grafana,metadata.name=op].spec.containers[name=istio-proxy]`; quoted keys `labels["app.kubernetes.io/name"]`; an index `[0]`, or `[-]` for the last item. Only the **first** match is changed. No match gives an empty map, so the test runs on unchanged data. A test that "passes" for the wrong reason usually means the path matched nothing, **or the domain returned nothing** (for example a file that wasn't found under `lula validate`): every not-satisfied test then passes on empty data. Check the main result is `evaluated` before trusting test results. To empty a map, `delete` it and then `add` it with `value-map: {labels: {}}`.

Running tests:
- `lula dev validate -f v.yaml --run-tests [--print-test-resources]`: prints `✔ Pass: <name>` / `✗ Fail: <name> - Expected Result =/= Actual Result` and exits 1 if any test fails (`some tests failed`). `--print-test-resources` writes `<test-name>.json` next to the validation.
- `lula validate -f comp.yaml --run-tests`: prints `Test Results: N passing, M failing, K missing` and writes `test-results-<source>-<timestamp>.yaml` next to the `-o` file. It **exits 0 even with failures**. Parse the file (`pass: false`) in CI.

## Developing against saved data

```bash
lula dev get-resources -f v.yaml -o res.json        # snapshot
cp res.json res-bad.json && $EDITOR res-bad.json    # break it
lula dev validate -f v.yaml -r res-bad.json -e=false
```

`-r` skips the domain completely (no cluster or network needed). `-e=false` means "I expect not-satisfied". `dev validate -o file` writes an internal Go struct dump, not a useful artifact.

## Templating

Templates use Go `text/template`, with values from `lula-config.yaml` in the **current directory** (or `LULA_CONFIG`):

```yaml
constants:          # {{ .const.key }} - keys lowercase, no '-' or '.'
  appfile: app.ini
  protocols: [https]
variables:          # {{ .var.key }} - from LULA_VAR_<KEY> env (case-insensitive), else default
- key: api_token
  sensitive: true
- key: env_name
  default: dev
```

- `{{ .const.protocols | concatToRegoList }}` gives `"https"` (comma-joined, quoted) for Rego sets.
- `--set .var.env_name=qa --set .const.appfile=x` overrides on `dev validate`/`validate`/`tools template`/`compose`.
- Quote template expressions in YAML positions (`path: "{{ .const.appfile }}"`), or the file isn't valid YAML for compose.
- An unset variable with no default renders as `""` with no warning.
- `dev validate` and `validate` render everything, including sensitive values, at run time.

## Debugging checklist

1. `lula dev lint -f v.yaml -r lint.json`, then read `lint.json` (`errors[].instanceLocation`, `error`).
2. `lula dev get-resources -f v.yaml -o res.json`. Are the keys and shape (list vs object, `statuscode`) what the policy expects?
3. `lula -l debug dev validate -f v.yaml` shows compile errors, non-boolean decisions and missing observations.
4. `rego_parse_error: var cannot be used for rule name` means you're missing `import rego.v1`.
5. You can test the policy alone with the `opa` CLI: `opa eval -d policy.rego -i res.json --v0-compatible 'data.validate.validate'` (lula's OPA is v0-default).
