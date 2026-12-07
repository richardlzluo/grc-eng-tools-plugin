# Writing conftest policies

Checked with conftest 0.71.1 (Rego v1). conftest is OPA with a fixed convention: it queries `data.<namespace>.<rule>` for every rule whose name matches `^(deny|violation)(_[a-zA-Z0-9]+)*$` (failures) or `^warn(_[a-zA-Z0-9]+)*$` (warnings). Any other rule is a helper and is never reported.

## Layout

```
policy/
  terraform/aws_s3.rego        package terraform.aws
  terraform/aws_s3_test.rego   package terraform.aws
  k8s/workloads.rego           package k8s
  data/exceptions.yaml         loaded only with -d policy/data
conftest.toml                  optional: policy = "policy", namespace = ["terraform.aws"]
```

Run each package against its own inputs:

```bash
conftest test -p policy -n terraform.aws infra/
conftest test -p policy -n k8s k8s/
conftest test -p policy --all-namespaces infra/ k8s/   # only if every rule guards its input type
```

Multiple `-p` directories are loaded as one policy set, so rule names must be compatible across them.

## Rule shapes

```rego
package terraform.aws

# A string message
deny_s3_no_encryption contains msg if {
	some name, _ in input.resource.aws_s3_bucket
	not encrypted(name)
	msg := sprintf("aws_s3_bucket.%s has no server-side encryption (SC-28)", [name])
}

# A structured result: "msg" (string) is required; the other fields become metadata in -o json
deny_s3_public_acl contains result if {
	some name
	some bucket in input.resource.aws_s3_bucket[name]
	bucket.acl in {"public-read", "public-read-write"}
	result := {
		"msg": sprintf("aws_s3_bucket.%s has public ACL %q", [name, bucket.acl]),
		"controls": ["AC-3", "SC-7"],
		"resource": sprintf("aws_s3_bucket.%s", [name]),
	}
}

warn_missing_owner_tag contains msg if {
	some name
	some bucket in input.resource.aws_s3_bucket[name]
	not bucket.tags.Owner
	msg := sprintf("aws_s3_bucket.%s has no Owner tag (CM-8)", [name])
}

encrypted(name) if {
	some cfg in input.resource.aws_s3_bucket_server_side_encryption_configuration[_]
	cfg.bucket == sprintf("${aws_s3_bucket.%s.id}", [name])
}
```

- `violation` is the same as `deny`. Both are failures.
- Name each rule with a suffix (`deny_<id>`). The suffix is what exceptions target, and what you can assert on in unit tests.
- `json` output for the structured rule above: `{"msg": "...", "metadata": {"controls": ["AC-3","SC-7"], "resource": "...", "query": "data.terraform.aws.deny_s3_public_acl"}}`.
- **Never** write `deny if { … }` or `deny := msg if …`. conftest counts a non-set result as passed.
- Count of "tests": each matching rule body counts once per input file/document. A rule that fires counts each message as a failure.

### Location (`_loc`)

Add `"_loc": {"file": "<path>", "line": <n>}` to a structured result. In `-o json` it moves to `loc`, and `-o github` annotates that file and line. Other outputters ignore it. conftest gives no line numbers for parsed input, so use this when the policy can work out the line (for example from a source map you pass as data).

### Annotations

`# METADATA` blocks (`title`, `description`, `custom:` with control IDs) feed `conftest doc`. A block attaches to the rule or `package` line **directly below it**, so a package-level block must sit above `package`. conftest doesn't read annotations at evaluation time. To report control IDs in results, put them in the result object.

## Exceptions

```rego
# RA-12 (expires 2027-03-31): legacy deployment "web" may use :latest; owner: platform team
exception contains rules if {
	input.kind == "Deployment"
	input.metadata.name == "web"
	rules := ["latest"]          # exempts deny_latest, violation_latest and warn_latest
}
```

- conftest queries `data.<ns>.exception[_][_] == "<rule suffix>"` for each rule. The exception must be in the same namespace as the rule.
- When it matches, **all** results of that rule for that input file/document are skipped and one exception is counted. Make the condition specific (name, label, resource ID) and keep the input granular. With `--combine`, one exception covers every file.
- `rules := [""]` exempts the bare `deny`/`violation`/`warn` rules.
- Exception data can come from a file: `exception contains [r] if { some e in data.exceptions; e.name == input.metadata.name; r := e.rule }` with `-d policy/data`.
- Output: `EXCP - <file> - <ns> - data.<ns>.exception[_][_] == "<id>"`. `--suppress-exceptions` hides the line but keeps the count.

## Data

`-d <path>` loads `.json`/`.yaml` recursively. Paths under a directory become keys. For `-d policy/data`, `policy/data/aws/accounts.yaml` with top-level `prod:` is `data.aws.prod`. A single file merges at the root. Data next to `.rego` files under `-p` is **not** loaded. Reference data by full path (`data.aws.prod`) or `import data.aws`.

## Input shapes (run `conftest parse <file>` to confirm)

| Input | Shape |
|---|---|
| Terraform `.tf` (hcl2) | `{"resource": {"<type>": {"<name>": [ {attrs…} ]}}, "variable": …, "module": …}`. Each block is a **list**. Nested blocks are lists too (`rule[0].apply_server_side_encryption_by_default[0].sse_algorithm`). References and interpolations are strings like `"${aws_s3_bucket.logs.id}"`, and variables aren't resolved. |
| Terraform plan | `terraform show -json plan.out > plan.json`, then test `plan.json` (plain json parser). The shape is Terraform's JSON plan format (`resource_changes[_]` with `.type`, `.address`, `.change.after`), not conftest's. Confirm it with `conftest parse plan.json`. Values are resolved there, unlike in `.tf` source. |
| Kubernetes YAML | One input per document. `input.kind`, `input.metadata`, `input.spec`. |
| Dockerfile | A list of instructions: `[{"Cmd": "from", "Value": ["ubuntu:latest"], "Flags": [], "Stage": 0, …}, …]`. `Cmd` is lower case. Iterate with `some instr in input`. |
| INI / TOML / .env | Nested objects with typed values (`port = 8080` is a number, `false` a boolean). |
| `--combine` | `[{"path": "<file>", "contents": <doc>}, …]`, with one entry per YAML document. The file name in results is `Combined`. |

### Cross-file checks with `--combine`

```rego
package k8s.combined

deny_unselected_deployment contains msg if {
	some d in input
	d.contents.kind == "Deployment"
	app := d.contents.spec.selector.matchLabels.app
	not service_selects(app)
	msg := sprintf("%s: Deployment %s is not selected by any Service", [d.path, d.contents.metadata.name])
}

service_selects(app) if {
	some s in input
	s.contents.kind == "Service"
	s.contents.spec.selector.app == app
}
```

Run `--combine` policies in their own namespace (`-n k8s.combined --combine`), because they expect the list shape and would mis-fire on single documents.

## Unit tests (`conftest verify`)

Tests go in `*_test.rego` in the same package, as `test_<name>` rules. They run with `conftest verify -p policy` (`-n` limits namespaces; all by default).

```rego
package terraform.aws

test_public_acl_denied if {
	cfg := parse_config("hcl2", `
resource "aws_s3_bucket" "b" {
  acl = "public-read"
}
`)
	some r in deny_s3_public_acl with input as cfg
	r.controls == ["AC-3", "SC-7"]
}

test_encrypted_bucket_passes if {
	cfg := parse_config("hcl2", `
resource "aws_s3_bucket" "b" { bucket = "x" }
resource "aws_s3_bucket_server_side_encryption_configuration" "b" {
  bucket = aws_s3_bucket.b.id
}
`)
	count(deny_s3_no_encryption) == 0 with input as cfg
}

test_fixture_file if {
	# relative to this .rego file
	count(deny_s3_public_acl) == 1 with input as parse_config_file("../../infra/s3.tf")
}
```

- Assert on the specific `deny_<id>` set. `count(...) == 0` proves the negative case. `not deny_x` doesn't work on a set, because an empty set is still defined.
- Write a positive and a negative test for each rule. Add a test that the exception applies (`count(deny_latest) == 0 with input as legacy`), and one that it doesn't apply to other resources.
- Debug a failing test with `conftest verify --var-values` (values of the failing expression), `--report fails`, or `print()` inside the test.
- Use `--show-builtin-errors` so a `parse_config` typo errors instead of silently making the test undefined.
- `verify` has no coverage flag. If `opa` is installed, `opa test policy --coverage` works on the same files as long as they don't call conftest-only built-ins (`parse_config*`).

## Rego v0 policies

Old conftest policies (`deny[msg] { … }`) fail under the v1 default with `` `if` keyword is required before rule body``. Either run them with `--rego-version v0` (also on `verify`, `fmt`, `push`), or migrate. `conftest fmt` can't convert v0 to v1. Rewrite by hand (`deny contains msg if { … }`, `some x in xs`, `if` on every rule with a body), or, if the `opa` CLI is installed, run `opa fmt --v0-v1 -w` then `opa fmt --drop-v0-imports -w`. Then run `conftest verify` to confirm.

## Documentation (`conftest doc`)

```bash
mkdir -p docs/policies
conftest doc -o docs/policies policy/terraform
```

This writes `docs/policies/terraform.md` with one heading per annotated rule (`# <pkg>.<rule> - <title>` plus the description). Pass `-t template.md` to use your own Go template over the annotation list (`{{ range . }}{{ .Path }} {{ .Annotations }}{{ end }}`).
