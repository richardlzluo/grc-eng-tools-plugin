# Writing compliance policies in Rego v1

Every pattern below was checked with OPA 1.21.4.

## Layout

```
policy/                       # policy only: no input/evidence files here (see SKILL.md rule 4)
  aws/s3.rego                 # package compliance.aws.s3
  aws/s3_test.rego            # package compliance.aws.s3_test
schemas/input.json            # optional JSON Schema for input
inputs/                       # evidence / config to evaluate, kept outside policy/
```

Tests live in a separate `_test` package and import the package under test. `opa test policy/` finds every `test_*` rule. `todo_test_*` rules are reported as SKIPPED.

## Rego v1 essentials

```rego
package compliance.aws.s3

default compliant := false                    # complete rule with a default
compliant if count(deny) == 0                 # not `not deny[_]` (unsafe var error)

deny contains msg if {                        # partial set rule: `contains` + `if` are mandatory
	some name, b in input.buckets             # iterate object key/value (or `some x in arr`)
	not b.encryption                          # true when missing, null or false
	msg := sprintf("bucket %s is not encrypted", [name])
}
```

- Use `:=` to assign and `==` to compare. `=` unifies, and is needed for the `--fail` gate (see `ci-and-bundles.md`).
- Several rule bodies with the same head are OR'd together. Expressions inside one body are AND'd.
- `not x.field` is true when the field is missing. For "present but false", check `x.field == false`.
- A complete rule producing two different values is a runtime `eval_conflict_error`, not a compile error.

## Carrying control IDs: annotations + `rego.metadata.rule()`

Put the control mapping in `# METADATA` (YAML in comments, placed immediately above the package or rule). Read it at runtime so the violation report and the documentation can't drift apart:

```rego
# METADATA
# title: S3 bucket controls
# custom:
#   controls: ["SC-28", "AC-3"]
# schemas:
#   - input: schema.input
package compliance.aws.s3

# METADATA
# title: Buckets must be encrypted at rest
# custom:
#   control: SC-28
#   severity: high
violation contains v if {
	some name, b in input.buckets
	not b.encryption
	v := {
		"resource": name,
		"msg": sprintf("bucket %s is not encrypted", [name]),
		"control": rego.metadata.rule().custom.control,
		"severity": rego.metadata.rule().custom.severity,
	}
}
```

`opa eval … 'data.compliance.aws.s3.violation'` then returns objects like `{"control":"SC-28","msg":"…","resource":"logs","severity":"high"}`. `opa inspect -a policy/` prints every annotation (title, scope, custom fields), which gives a control → rule inventory without running anything. Use `-f json` for machine-readable output.

Rules: a `# METADATA` block must sit directly above the `package` or rule it describes. A block above `package` has `package` scope. A block above a rule applies to that one rule body, so a second `violation contains …` body needs its own block. `rego.metadata.chain()` returns the rule's annotations plus every enclosing package's.

**The result of `rego.metadata.rule()` / `chain()` is type-checked against the annotations the rule actually has.** Reading a field the block doesn't declare (e.g. `.custom.control` in a rule without it, or `.title` from an unannotated rule) fails compilation with `rego_type_error: undefined ref: … want (one of): ["schemas" "scope"]`. Give every body that reads metadata its own complete block, or use `object.get(a.annotations, "title", "none")`.

## Input schemas

A schema turns typos in `input` references into compile errors:

```bash
opa check -s schemas/input.json policy/          # schema applied to `input` in every module
opa check -s schemas/ policy/                    # directory: enables `# METADATA schemas:` annotations
opa eval  -s schemas/ -d policy/ -i in.json '…'  # eval type-checks too (errors exit 2)
```

The error names what the schema does allow: `undefined ref: input.bucket[name] … want (one of): ["buckets"]`. In a schema directory, `schemas/input.json` is `schema.input` and `schemas/aws/s3.json` is `schema.aws.s3`. **Annotation schemas aren't checked at all unless `-s <dir>` is passed.**

## Tests and coverage

```rego
package compliance.aws.s3_test

import data.compliance.aws.s3

test_unencrypted_bucket_flagged if {
	some v in s3.violation with input as {"buckets": {"logs": {"public": false}}}
	v.control == "SC-28"
}

test_clean_input_compliant if {
	s3.compliant with input as {"buckets": {"a": {"encryption": "AES256", "public": false}}}
}

test_count if {
	count(s3.deny) == 2 with input as data.test_fixtures.two_violations
}
```

Fixtures can be data files, e.g. `fixtures/test_fixtures/data.json` holding `{"two_violations": {…}}`. Load them alongside the policy with `opa test policy/ fixtures/`. The data root is the directory you pass, so that file becomes `data.test_fixtures`.

```bash
opa test policy/ -v                               # names, PASS/FAIL, print() output
opa test policy/ -r 'encrypt'                     # regex filter on test names
opa test policy/ --var-values                     # on failure, show each sub-expression's value
opa test policy/ --coverage --threshold 90        # exit 2 if total coverage < 90
opa test policy/ --coverage | jq '.coverage, (.files | map_values(.not_covered))'   # JSON report: total %, uncovered ranges
```

Write at least one passing and one violating case per control. `with input as` and `with data.x as` override documents for one expression only.

## Debugging

- `print("label", x)` in any rule. With `eval` it goes to stderr. With `opa test`, it shows under the failing test (or every test with `-v`).
- `opa eval --explain fails -f pretty …` traces the expressions that failed. `--explain full` traces everything.
- `opa deps -d policy/ 'data.pkg.deny'` lists the `input.*` paths and rules a decision depends on. Useful when documenting which evidence fields a control needs.
- `opa eval -f pretty 'data'` with your `-d` shows exactly what was loaded, which helps track down `merge error` and data-root surprises.
