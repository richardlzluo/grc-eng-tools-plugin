# OSCAL workflows with Lula (v0.16.0)

## Supported OSCAL

lula reads OSCAL 1.0.x–1.1.3 (go-oscal 0.6.2). It writes component definitions, assessment results, profiles and SSPs at 1.1.3. NIST oscal-content **v1.5.0 and later is OSCAL 1.2.x and can't be read** (`error creating catalog`, or from `tools lint`: `version 1.2.3 is not supported`). Use oscal-content **v1.4.0**:

```
https://raw.githubusercontent.com/usnistgov/oscal-content/v1.4.0/nist.gov/SP800-53/rev5/json/NIST_SP-800-53_rev5_catalog.json
https://raw.githubusercontent.com/usnistgov/oscal-content/v1.4.0/nist.gov/SP800-53/rev5/json/NIST_SP-800-53_rev5_<LOW|MODERATE|HIGH>-baseline_profile.json
```

lula schema-checks each document as it loads it, so `validate` refuses a component with any schema error. `lula tools lint -f a.yaml,b.json [-r result.json]` gives the same check up front: exit 1 if any file fails, with the full error list on stderr.

## Component definition → validations

```yaml
component-definition:
  uuid: ...
  metadata: {title: ..., last-modified: "2026-12-07T12:00:00Z", version: "0.1.0", oscal-version: 1.1.3}
  components:
  - uuid: ...
    type: software
    title: Demo App
    description: ...
    control-implementations:
    - uuid: ...
      source: https://.../NIST_SP-800-53_rev5_catalog.json   # becomes a -t target
      description: ...
      props:
      - {name: framework, ns: https://docs.lula.dev/oscal/ns, value: il4}   # also a -t target
      implemented-requirements:
      - uuid: ...
        control-id: sc-8
        description: App serves only HTTPS.
        links:
        - href: file:./validations/https.yaml      # relative to this file, or absolute
          rel: lula
          text: server protocol is https
  back-matter:
    resources:
    - uuid: 9b1f0c4e-...          # target of href '#9b1f0c4e-...'
      title: port check
      description: |              # the whole validation YAML as a string
        metadata: {...}
        domain: {...}
        provider: {...}
```

Link forms (`rel: lula` is required; other links are ignored):
- `#<uuid>`: a back-matter resource with that uuid.
- `file:./x.yaml` or `file:/abs/x.yaml`: a local file, relative to the component. Relative `file-spec` paths *inside* it then resolve against the **component's** directory, not the validation's (see validations.md, "Relative paths").
- `https://…/x.yaml`: remote, fetched at run time with no authentication.
- `…@<checksum>`: sha1/sha256/sha512/md5 pin. A mismatch makes the result not-satisfied with the remark `validation #<uuid> not found`, which hides the real cause.
- `resource-fragment: '#<uuid>'` selects one validation from a multi-document (`---`) file, and `resource-fragment: '*'` runs them all (docs).

Several links on one requirement are ANDed: one not-satisfied observation makes the finding not-satisfied. An implemented requirement with **no** lula link is still reported, as not-satisfied, with `evaluate` warning `Finding(s) Without Observations`.

## validate

```bash
lula validate -f component.yaml -o assessment-results.yaml -t <target> --non-interactive [--save-resources] [--run-tests]
```

- `-o` creates the file or **appends** a new result to it. Without `-o` it writes `assessment-results.yaml` next to the component.
- Without `-t`, you get one result per unique `source` and one per `framework` value. With `-t`, one result. An unknown `-t` is an error (exit 1).
- Console: a `Control ID | Status` table, plus one `Running validation <uuid> -> evaluated|NOT evaluated -> satisfied|not-satisfied` line per validation. `NOT evaluated` means it couldn't run (link, resources, cluster, execution).
- Exit 0 whatever the compliance outcome (SKILL rule 1).
- `--save-resources` writes `resources/<uuid>.json` next to the results file, with each observation linking `file://./resources/<uuid>.json` (`rel: lula.resources`). That's the evidence auditors ask for.
- `--run-tests` writes `test-results-<source>-<timestamp>.yaml` next to the `-o` file.
- `--confirm-execution` / `--non-interactive`: SKILL rule 5.

## Assessment results structure

```yaml
assessment-results:
  results:                       # newest first
  - title: Lula Validation Result
    props:
    - {name: threshold, ns: https://docs.lula.dev/oscal/ns, value: "true"|"false"}
    - {name: target,    ns: https://docs.lula.dev/oscal/ns, value: <source or framework>}
    findings:                    # sorted by target-id
    - target: {target-id: sc-8, type: objective-id, status: {state: satisfied|not-satisfied}}
      related-observations: [{observation-uuid: ...}]
    observations:
    - uuid: ...
      description: "[TEST]: <validation-uuid> - <validation name>"
      props: [{name: validation, ns: https://docs.lula.dev/oscal/ns, value: '#<validation-uuid>'}]
      links: [{href: 'file://./resources/<uuid>.json', rel: lula.resources}]   # with --save-resources
      relevant-evidence:
      - description: "Result: satisfied"
        remarks: "validate.msg: protocol is https"    # observations, or the error text
    reviewed-controls: {...}
```

Pull a quick summary with `yq '.assessment-results.results[0].findings[] | [.target.target-id, .target.status.state]'`, or with python (keep timestamps as strings).

`lula report` only handles component definitions (`reporting does not create reports for assessment-results at this time`, exit 1), and it prints control counts per source/framework, not compliance status.

## evaluate (the CI gate)

```bash
lula evaluate -f assessment-results.yaml [-t <target>] [-s]           # threshold + latest in one file
lula evaluate -f threshold.yaml -f latest.yaml [-t <target>] [-s]     # two files: older result = threshold
```

The sequence below was observed:
1. First `validate -o ar.yaml` gives one result with `threshold: "false"`.
2. `evaluate -f ar.yaml` prints `less than 2 results found ... no comparison possible`, sets that result's threshold to `"true"` and exits 0.
3. With more satisfied controls: `New passing finding Target-Ids: sc-8`, `New threshold identified`, `Evaluation Passed Successfully`, exit 0. The file is **rewritten** so the threshold moves to the new result.
4. With a control going satisfied → not-satisfied: `Evaluation Failed against the following:` (a table with `SATISFIED TO NOT SATISFIED`), then `failed to meet established threshold`, exit 1. The threshold stays put.

`-s` adds a per-observation table (Satisfied, Change, New/Threshold Remarks). `evaluate -t <unknown>` exits 0, so check the target spelling. Controls with no observations only produce a warning.

## Evidence lookup

```bash
lula tools print --resources  -a ar.yaml -u <observation-uuid> [-o res.json]
lula tools print --validation -a ar.yaml -c component.yaml -u <observation-uuid> [-o v.yaml]
```

Pass an **observation** uuid (from `results[].observations[].uuid`), not a finding or related-observation id. `--resources` only works for results written with `--save-resources`. Otherwise you get `observation with uuid … not found`.

## Generators

```bash
lula generate component -c <catalog> -r ac-2,ac-2.1,sc-8 --component "Demo App" [--framework il4] \
     [--remarks statement|guidance|assessment-objective,...] [-p <profile>] -o new-component.yaml
lula generate profile -s <catalog-or-profile> (-i ids | -e ids | -a) -o profile.yaml
lula generate ssp -p profile.yaml -c comp1.yaml,comp2.yaml [--remarks ...] -o ssp.yaml
```

- `component`: implemented requirements carry a placeholder `description` and the control statement in `remarks`. A `generation` prop records the command. The control-implementation uuid is deterministic and the component uuid is random. **Re-running into an existing file appends a duplicate component** (merge is by component uuid; see SKILL rule 9). Generate fresh and copy the parts you need across.
- `profile`: unknown ids are kept without a warning. Without `-o` it writes `profile.yaml`, despite the help text saying stdout.
- `ssp`: controls come from the profile, and implementations are copied from the components. Ids that aren't in the catalog are dropped. Leaves `TODO` placeholders (`Search for TODO items`).
- None of the generators validates control ids. Check profiles with oscal-cli or trestle.

## Template and compose

```bash
lula tools template -f validation.tmpl.yaml [-r masked|constants|non-sensitive|all] [--set ...] [-o out.yaml]
lula tools compose  -f component.yaml [-r ...] [--render-validations] [--set ...] [-o out.yaml]
```

Render modes (observed): `masked` (default for template) renders everything and shows sensitive values as `********`. `constants` renders only `.const`. `non-sensitive` renders constants and non-sensitive variables. `all` renders everything **in clear**. `compose` without `-r` leaves templates as they are.

`compose` pulls every `file:`/remote validation into back-matter and rewrites the links to `#uuid`. `--render-validations` also renders templates inside those validations. Output defaults to `<name>-composed.yaml`. It doesn't rewrite relative `file-spec` paths inside validations, and it turns a bad-checksum link into a dangling `#uuid` without an error. Run the probe or `lula validate` on the composed file to catch that.

## Upgrade and lint

`lula tools upgrade -f doc -v 1.1.3 [-o out] [-r result.json]` validates against the given schema version and rewrites `oscal-version`. It writes to the input file unless you pass `-o`, and YAML formatting changes. It can't take 1.2.x documents down to 1.1.x.

## CI recipe

```bash
set -euo pipefail
lula tools lint -f compliance/component.yaml
lula validate -f compliance/component.yaml -o compliance/assessment-results.yaml \
  -t "$TARGET" --non-interactive --save-resources --run-tests
! grep -q 'pass: false' compliance/test-results-*.yaml        # validate doesn't fail on bad tests
lula evaluate -f compliance/assessment-results.yaml -t "$TARGET"   # exit 1 on regression
# commit compliance/assessment-results.yaml so the threshold persists
```

The `defenseunicorns/lula-action` GitHub actions (`setup`, `lint`, `validate` with a `threshold` input) wrap the same commands (docs).
