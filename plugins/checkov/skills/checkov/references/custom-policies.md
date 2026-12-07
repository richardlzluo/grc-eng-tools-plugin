# Custom Checkov policies (3.4.14)

Load custom checks with `--external-checks-dir DIR` (repeatable) or `--external-checks-git URL//subdir?ref=tags/v1`. One directory can hold both YAML and Python checks. Every check below was run against 3.4.14 unless it is marked *docs*.

## Choosing YAML or Python

| Need | Use |
|---|---|
| Attribute values, presence, lists, regex, numeric comparison | YAML `attribute` block |
| Relationships ("every EBS volume attached to an instance is encrypted", "every ALB has an HTTPS listener") | YAML `connection` + `filter` |
| Allow-list or deny-list of resource types | YAML `resource` block |
| Logic YAML can't express, computed values, a custom message per finding (`details`) | Python |

## Mapping checks to controls

Checkov has no control-mapping field. Without a platform key, `benchmarks`, `bc_category` and built-in `severity` are all `null` in JSON. So carry the mapping yourself, in fields that reach every output format:

- **`id`**: any unique string works. `ACME_CM2_1` and `CKV2_ACME_1` both loaded and ran. A control-bearing scheme such as `<ORG>_<CONTROL>_<n>` makes `--check`, `--skip-check`, `--hard-fail-on` and suppressions read like the control catalogue. Don't reuse built-in IDs.
- **`name`**: put the control IDs in the title, for example `"RDS must be encrypted and private (SC-28, AC-3)"`. The name appears in CLI, JSON (`check_name`), SARIF (`message.text` and the rule name) and JUnit.
- **`guideline`**: a URL to the control or procedure. It appears in JSON (`guideline`), the CLI `Guide:` line and SARIF `helpUri`.
- **`severity`**: `INFO|LOW|MEDIUM|HIGH|CRITICAL`. Custom severities are honoured **without an API key**. `--hard-fail-on HIGH` exited 1 on a failing custom HIGH check, while built-in checks, whose severity is null, were ignored. `--check HIGH` selected only the custom checks.
- To map **built-in** checks to controls, keep a mapping file (check ID → controls) in the repo. Apply it to `-o json` with jq, or feed it to the tool that builds the assessment (Lula, trestle, an OSCAL assessment-results generator). Don't invent mappings: use the framework's published mapping or the user's own.

## YAML policies

```yaml
metadata:
  id: "CKV2_ACME_1"                     # required
  name: "S3 buckets carry owner and data-classification tags (CM-8)"   # required
  category: "CONVENTION"                # required
  severity: "HIGH"                      # optional
  guideline: "https://wiki.example/controls/CM-8"   # optional
scope:
  provider: aws                         # optional; enables resource_types: taggable
definition:                             # required; must be ONE mapping (not a list)
  and:
    - cond_type: attribute
      resource_types: [aws_s3_bucket]
      attribute: tags.owner
      operator: exists
    - cond_type: attribute
      resource_types: [aws_s3_bucket]
      attribute: tags.data_classification
      operator: within
      value: [public, internal, confidential]
```

The policy passes for a resource when the definition is **true**: write what *compliant* looks like.

- **Validation (observed).** A missing `metadata.id`, `name` or `category` gives `WARNING Custom policy <file> is missing required fields …`, repeated once per runner, and the policy is skipped. The run still exits on the other checks, so a broken policy looks like a passing one. After adding a policy, run it with `--check <ID>` and confirm it shows up.
- **Categories:** `GENERAL_SECURITY, LOGGING, ENCRYPTION, NETWORKING, IAM, BACKUP_AND_RECOVERY, CONVENTION, SECRETS, KUBERNETES, APPLICATION_SECURITY, SUPPLY_CHAIN, API_SECURITY`.

### Blocks

| `cond_type` | Keys | Notes |
|---|---|---|
| `attribute` | `resource_types` (list, or `all` / `taggable`), `attribute` (dotted path), `operator`, `value` | Paths use the framework's own names: `tags.owner` (Terraform), `Properties.BucketName` (CloudFormation), `spec.containers.*.image` (Kubernetes Pod), `spec.template.spec.containers.*.image` (Deployment). |
| `connection` | `resource_types`, `connected_resource_types`, `operator: exists \| not_exists \| one_exists` | Connections exist for Terraform, CloudFormation and Bicep, and for GitHub Actions `steps`→`jobs`. Not for Kubernetes, ARM or Dockerfile (*docs*). |
| `filter` | `attribute: resource_type`, `operator: within`, `value: [types]` | Only at the top-level `and`. It limits which resources the policy reports on. |
| `resource` | `resource_types`, `operator: exists` (allow-list) or `not_exists` (deny-list) | Example: `cond_type: resource`, `resource_types: [aws_cloudhsm_v2_cluster]`, `operator: not_exists`. |
| `and` / `or` | list of blocks | Can be nested. |
| `not` | one block (or a one-item list) | Inverts the block. |

### Attribute operators

`equals`, `not_equals`, `equals_ignore_case`, `not_equals_ignore_case`, `regex_match`, `not_regex_match`, `exists`, `not_exists`, `contains`, `not_contains`, `within`, `not_within`, `starting_with`, `not_starting_with`, `ending_with`, `not_ending_with`, `greater_than`, `greater_than_or_equal`, `less_than`, `less_than_or_equal`, `subset`, `not_subset`, `is_empty`, `is_not_empty`, `is_true`, `is_false`, `length_equals`, `length_not_equals`, `length_greater_than`, `length_greater_than_or_equal`, `length_less_than`, `length_less_than_or_equal`, `intersects`, `not_intersects`, `range_includes`, `range_not_includes`, `number_of_words_equals`, `number_of_words_not_equals`, `cidr_range_subset_attribute_solver`, `cidr_range_not_subset_attribute_solver`.

Prefix any of them with `jsonpath_` to use a JSONPath attribute. For example, `attribute: "Tags[?(@.Key == env)].Value"` with `operator: jsonpath_within`.

### Lists and wildcards: the usual mistake

`*` matches every element, and the condition is true if **any** element matches. So `attribute: ingress.*.cidr_blocks` with `operator: not_contains`, `value: 0.0.0.0/0` passes as long as *one* ingress rule isn't open. To fail when any rule is open, negate the positive form:

```yaml
definition:
  not:
    cond_type: attribute
    resource_types: [aws_security_group]
    attribute: "ingress.*.cidr_blocks"
    operator: contains
    value: "0.0.0.0/0"
```

The same pattern was tested on Kubernetes:

```yaml
metadata: {id: CKV2_ACME_K8S_1, name: "No privileged containers (AC-6)", category: KUBERNETES, severity: HIGH}
definition:
  not:
    cond_type: attribute
    resource_types: [Pod]
    attribute: "spec.containers.*.securityContext.privileged"
    operator: is_true
```

### Terraform plan attributes

When scanning `terraform show -json` output, each resource also has:
- `__change_actions__`, for example `["create"]`, `["delete","create"]` or `["update"]`;
- `TF_PLAN_RESOURCE_CHANGE_KEYS`, the list of attributes that change.

This check was tested on a plan that replaces a volume:

```yaml
metadata: {id: CKV2_ACME_10, name: "Encrypted volumes must not be replaced (CP-9)", category: BACKUP_AND_RECOVERY, severity: CRITICAL}
definition:
  cond_type: attribute
  resource_types: [aws_ebs_volume]
  attribute: __change_actions__
  operator: not_contains
  value: delete
```

### Framework notes (*docs*)

- **Dockerfile:** `resource_types` are instructions (`RUN`, `USER`, …), and the attributes are `content` (raw) and `value` (sanitised).
- **GitHub Actions:** the resource types are `permissions`, `steps`, `jobs` and `on`.
- **Ansible:** the resource types are `block` and `tasks.<module>`. Use `__self__` for modules called with a bare value.
- **ARM and Kubernetes:** attributes only, no connections.

## Python checks

```python
# policies/RDSPrivateEncrypted.py   (file names must be unique across the directory tree)
from __future__ import annotations
from typing import Any

from checkov.common.bridgecrew.severities import BcSeverities, Severities
from checkov.common.models.enums import CheckCategories, CheckResult
from checkov.terraform.checks.resource.base_resource_check import BaseResourceCheck


class RDSPrivateEncrypted(BaseResourceCheck):
    def __init__(self) -> None:
        super().__init__(
            name="RDS instances must be encrypted and private (SC-28, AC-3)",
            id="CKV_ACME_100",
            categories=(CheckCategories.ENCRYPTION,),
            supported_resources=("aws_db_instance",),
            guideline="https://wiki.example/controls/SC-28",
        )
        self.severity = Severities[BcSeverities.CRITICAL]   # no constructor arg; set it after super().__init__

    def scan_resource_conf(self, conf: dict[str, list[Any]]) -> CheckResult:
        encrypted = conf.get("storage_encrypted", [False])[0]   # HCL values arrive wrapped in lists
        public = conf.get("publicly_accessible", [False])[0]
        if encrypted is True and public is not True:
            return CheckResult.PASSED
        self.details.append(f"storage_encrypted={encrypted}, publicly_accessible={public}")   # -> JSON "details"
        return CheckResult.FAILED


check = RDSPrivateEncrypted()   # module-level instance registers the check
```

Every point below was observed with 3.4.14:
- **`__init__.py` is required** in the directory. Without it the Python checks are silently not loaded, while the YAML checks in the same directory still run. The one from the docs works:
  ```python
  from os.path import dirname, basename, isfile, join
  import glob
  modules = glob.glob(join(dirname(__file__), "*.py"))
  __all__ = [basename(f)[:-3] for f in modules if isfile(f) and not f.endswith('__init__.py')]
  ```
- `self.severity = Severities[BcSeverities.X]` appears as `severity` in JSON and drives `--hard-fail-on X` / `--check X` without a key.
- `self.details` is printed under the finding and appears in JSON `details`.
- Terraform `conf` values are lists: `conf["storage_encrypted"] == [False]`. Internal keys include `__start_line__`, `__end_line__` and `__address__`. For plan files, `conf["__change_actions__"]` also appears.

Base classes:
- `BaseResourceCheck`: implement `scan_resource_conf`.
- `BaseResourceValueCheck`: implement `get_inspected_key()` (for example `'storage_encrypted/[0]'`) and optionally `get_expected_values()` (default `[True]`; `ANY_VALUE` is allowed). It passes when the key holds an expected value. Pass `missing_block_result=CheckResult.PASSED` to the constructor to change what happens when the key is absent.
- `BaseResourceNegativeValueCheck`: implement `get_inspected_key()` and `get_forbidden_values()`. It fails when the key holds a forbidden value.
- For Kubernetes, CloudFormation and the other frameworks, use their own base classes (`checkov.kubernetes.checks.resource.base_spec_check.BaseK8Check`, `checkov.cloudformation.checks.resource.base_resource_check.BaseResourceCheck`, …). Read the matching built-in check in the installed package (`python -c "import checkov,os;print(os.path.dirname(checkov.__file__))"`) as a template.
- `get_evaluated_keys()` (or setting `self.evaluated_keys`) names the attributes in the report.
- Checkov v3 dropped the `entity_type` argument of `scan_resource_conf`; use `self.entity_type` instead.

## Testing custom policies

Keep a passing and a failing fixture for each check, and assert on the JSON. Use `-f`, or a relative `-d`, to avoid the hidden-path trap:

```bash
for case in pass fail; do
  checkov -d "tests/CKV2_ACME_1/$case" --external-checks-dir policies --check CKV2_ACME_1 \
          -o json --skip-download > "/tmp/$case.json"
done
jq -e '.results.passed_checks | length > 0'  /tmp/pass.json   # bare-summary output (nothing matched) fails here too
jq -e '.results.failed_checks | length > 0'  /tmp/fail.json
```

Check that the policy actually ran: if it was rejected at load time, the output is a bare summary with no `results`, and `jq -e` fails, which is what you want. `--list` doesn't show external checks. In CI, run `--check` with every custom ID and compare the IDs in the output with the policy files.

## Sharing and supply chain

- `--external-checks-git https://github.com/org/policies.git//checkov?ref=tags/v1.4.0`: pin a tag or commit.
- External `.py` files are executed. To make them tamper-evident (*docs*):
  1. Sign each file: `openssl dgst -sha256 -sign priv.pem f.py | od -An -tx1 | tr -d ' \n'`, then append the result as `# checkov-digest: <hex>` as the very last line.
  2. Run with `--external-checks-public-key pub.pem`. An unsigned or wrongly signed file exits 2 before any scan.
  3. Sign after formatting, never twice, and sign `__init__.py` too.
- Contributing upstream is described in the checkov docs (`docs/6.Contribution`).
