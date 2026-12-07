# Validating OSCAL with oscal-cli 3.2.0

## What `validate` does

1. **Detect** the format (extension, then content sniffing; `--as` overrides) and the model (root key/element: `catalog`, `profile`, `component-definition`, `system-security-plan`, `assessment-plan`, `assessment-results`, `plan-of-action-and-milestones`, `mapping-collection`).
2. **Schema validation** against the OSCAL JSON Schema (JSON/YAML) or XSD (XML). Findings are `[CRITICAL]`. Skip with `--disable-schema-validation`.
3. **Parse** into the OSCAL object model. Malformed datatypes (bad UUID, bad date) and XML elements in the wrong place fail here with **exit 2** and a single message, not a list. Unknown JSON keys are reported on stdout as `Skipping unhandled JSON field 'x'`; the schema phase reports them as errors too.
4. **Constraint validation**: OSCAL's own Metaschema constraints plus any `-c` files. Findings are `[ERROR]`, `[WARNING]` or `[INFO]` with a constraint id. Skip with `--disable-constraint-validation`.

With the model-specific command (`oscal-cli component-definition validate`), schema and constraint findings both appear in one run. Example from a file missing `metadata.title` that also has a duplicate component:

```
FATAL: [CRITICAL] [#/component-definition/metadata] #/component-definition/metadata: required key [title] not found [file:…/bad-both.json]
[ERROR] [/component-definition/components/1] oscal-index-system-component-uuid: Index 'index-system-component-uuid' has duplicate key for items at paths '/component-definition/component[1]' and '/component-definition/component[2]'
The file 'file:…/bad-both.json' is invalid.
```

## Generic vs model-specific validate

The generic `validate` validates JSON/YAML against the combined schema (a `oneOf` over all models). When the document is schema-invalid, every branch reports, so you get lines like:

```
FATAL: [CRITICAL] [#] #: #: only 1 subschema matches out of 2
FATAL: [CRITICAL] [#] #: required key [profile] not found
FATAL: [CRITICAL] [#] #: extraneous key [component-definition] is not permitted
…
```

Those are noise. Re-run with the model's own command to see what's actually wrong:

| Root key | Command |
|---|---|
| `catalog` | `oscal-cli catalog validate` |
| `profile` | `oscal-cli profile validate` |
| `component-definition` | `oscal-cli component-definition validate` |
| `system-security-plan` | `oscal-cli ssp validate` |
| `assessment-plan` | `oscal-cli ap validate` |
| `assessment-results` | `oscal-cli ar validate` |
| `plan-of-action-and-milestones` | `oscal-cli poam validate` |

These print a deprecation notice but work. Running the wrong model's command is a quick way to confirm a mismatch (`required key [catalog] not found`).

Enum violations still show some `oneOf` lines within the model. Look for the line that names the value (`robot is not a valid enum value`).

## Imports and cross-document constraints

OSCAL constraints load the documents a file imports:

| Document | Follows | Example check |
|---|---|---|
| profile | `imports[].href` → catalog or profile | `oscal-profile-import-include-exclude-control-id-in-imported-catalog`: every `with-ids` exists |
| SSP | `import-profile.href` → profile (resolved) | control ids in the SSP exist in the baseline |
| AP | `import-ssp.href` → SSP | |
| AR | `import-ap.href` → AP (and its SSP and profile) | |
| POA&M | `import-ssp.href` → SSP | |

How hrefs are resolved:
- They are relative to the document's own location. The working directory doesn't matter.
- `#<uuid>` points to `back-matter.resources[uuid]`. **Only the first `rlink` is used.** No fallback to other rlinks or media types.
- `http(s)` URLs are fetched at validation time.
- A zip URL (NIST's `ssp-example.json` points at `…/archive/refs/tags/v1.3.0.zip`) can't be read as OSCAL.

An unreachable target gives exit 5 with no findings:

```
FODC0002: An error occurred while evaluating the expression 'resolve-profile(doc(resolve-uri(…resolve-reference(import-profile/@href))))/catalog': Unable to retrieve the resource identified by the URI '…'.
```

Your options:
1. **Lay the files out so the href resolves.** For NIST profiles, mirror `nist.gov/SP800-53/rev5/{xml,json}/` and include the XML catalog, which is the first rlink.
2. **Change the href** (or the first rlink) to the local catalog or profile.
3. **Validate without imports**: `--disable-constraint-validation`. This is schema-only and also skips duplicate-UUID, reference and `-c` checks. Report that limitation.

The probe script lists every import and whether its target exists.

Profile validation resolves the profile, which costs time: about 15 s for the 800-53 LOW baseline, against about 4 s for the full catalog on its own.

## External constraints (`-c`)

Organization rules, FedRAMP-style rules and policy-as-code on OSCAL content go in a `metaschema-meta-constraints` file:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<metaschema-meta-constraints xmlns="http://csrc.nist.gov/ns/oscal/metaschema/1.0">
  <context>
    <metapath target="/component-definition/component"/>
    <constraints>
      <expect id="org-component-has-owner" target="." level="ERROR"
              test="exists(responsible-role[@role-id='asset-owner'])">
        <message>Component { @uuid } has no responsible-role 'asset-owner'.</message>
      </expect>
      <expect id="org-component-type" target="." level="ERROR"
              test="@type = ('software', 'hardware')">
        <message>Component { @uuid } has type '{ @type }'; only software or hardware allowed.</message>
      </expect>
      <expect id="org-component-asset-id" target="." level="WARNING"
              test="exists(prop[@name='asset-id'])">
        <message>Component { @uuid } has no asset-id prop.</message>
      </expect>
    </constraints>
  </context>
</metaschema-meta-constraints>
```

```bash
oscal-cli validate cd.json -c org-constraints.xml            # document BEFORE -c
oscal-cli validate cd.json -c base.xml -c fedramp.xml        # several files
oscal-cli validate -c org-constraints.xml -- cd.json         # or end options with --
```

Output for the file above, run on NIST's example component definition (exit 1):

```
[ERROR] [/component-definition/components/0] org-component-has-owner: Component 91f646c5-… has no responsible-role 'asset-owner'.
[ERROR] [/component-definition/components/0] org-component-type: Component 91f646c5-… has type 'service'; only software or hardware allowed.
[WARNING] [/component-definition/components/0] org-component-asset-id: Component 91f646c5-… has no asset-id prop.
```

Writing rules:
- **Structure.** `<context>` holds one or more `<metapath target="…"/>`, then `<constraints>`. Contexts can nest. `<import href="…"/>` and `<namespace-binding>` are allowed at the top. The XSD is `schema/xml/metaschema-meta-constraints.xsd` inside `metaschema-core-*.jar`.
- **Paths.** Targets and tests are Metapath. Use model names, which in JSON are the singular forms: `component` for the `components` array, `prop` for `props`, `responsible-role` for `responsible-roles`. Flags use `@` (`@uuid`, `@type`, `@name`, `@value`).
- **Constraint types.** `expect` (a boolean `test`), `allowed-values`, `matches` (`regex` or `datatype`), `has-cardinality` (`min-occurs`/`max-occurs`), `index`/`index-has-key`, `is-unique`. `level` is `CRITICAL`, `ERROR`, `WARNING`, `INFORMATIONAL` or `DEBUG`.
- **`allowed-values` can't narrow OSCAL's lists.** External enums are merged with the built-in ones. A value OSCAL already allows (component `type: service`) passes even with `allow-other="no"`. Use `expect` with an explicit list.
- **Messages.** `{ expr }` is evaluated against the target. Markup-line and markup-multiline fields (`title`, `description`, `remarks`) print as a parse tree (`Document[0, 7] Paragraph[0, 7] Text…`). `string()` doesn't help, and `normalize-space(title)` errors with `MPTY0004` (exit 5). Interpolate flags and plain string fields. For the same reason, `<matches target="title" regex="…">` is tested against that parse-tree text (`Document[0, 7]…`), not the title. Don't use `matches` on markup fields.
- **A context that matches nothing passes silently.** The same goes for a misspelled root (`/component-definitionz/…`). Confirm every rule id appears in `-o r.sarif --sarif-include-pass`.
- **A test with a syntax error** prints a stack trace (`InvalidMetapathGrammarException: MPST0003`) and exits 1. That looks like a finding, so read stderr.
- **Try expressions first.** `oscal-cli metaschema metapath eval -m <OSCAL metaschema> -i doc.json -e "<test>"` (see profiles-convert-metapath.md).
- **Exit codes.** WARNING and INFORMATIONAL findings exit 0. ERROR and CRITICAL exit 1.

## SARIF

```bash
oscal-cli validate ssp.json -c org.xml -o ssp.sarif                    # failures only
oscal-cli validate ssp.json -o ssp.sarif --sarif-include-pass          # plus passes (rule coverage)
```

- SARIF 2.1.0. `runs[0].tool.driver.name` is `oscal-cli`, with `version` 3.2.0. `rules[]` lists the constraints evaluated, and each result's `ruleId` is the constraint id. Schema findings all share `ruleId: "schema-valid"` and have no location.
- Each result has `kind` (`fail`/`pass`), `level` (`error`/`warning`/`note`/`none`), `message.text`, and `locations[0]` with a `logicalLocations[0].decoratedName` path and a `physicalLocation` (relative `uri`, `startLine`/`startColumn`).
- **A failed WARNING constraint has `kind: "pass"`, `level: "warning"`.** To count real problems, select `level in (error, warning)` and ignore `kind`.
- With `-o`, the console only shows `Validating …` and `The file … is invalid.` The exit code is unchanged.

Summarise a SARIF file:

```bash
python3 -c 'import json,sys,collections
r=json.load(open(sys.argv[1]))["runs"][0]["results"]
c=collections.Counter((x["level"],x["ruleId"]) for x in r if x["level"] in ("error","warning"))
[print(l,i,n) for (l,i),n in c.most_common()]' ssp.sarif
```

## CI recipe

```bash
#!/usr/bin/env bash
# Validate every OSCAL JSON file. Findings (exit 1) fail the job; tool errors (>=2) fail it louder.
set -u; status=0; mkdir -p sarif
while IFS= read -r f; do
  oscal-cli -q validate "$f" -c constraints/org.xml -o "sarif/$(basename "$f" .json).sarif"
  rc=$?
  case $rc in
    0) echo "ok      $f" ;;
    1) echo "INVALID $f"; [ $status -lt 1 ] && status=1 ;;
    *) echo "ERROR($rc) $f (could not validate: missing import, bad args or unparseable)"; status=2 ;;
  esac
done < <(find oscal -name '*.json' -not -path '*/dist/*')
exit $status
```

Notes:
- **Pin the version.** Use the zip from Maven Central (`dev.metaschema.oscal:oscal-cli-enhanced:<ver>:zip:oscal-cli`) or the image `ghcr.io/metaschema-framework/oscal-cli:<ver>`. `:latest` only moves on tagged releases, and `:develop` follows the develop branch. In a container, mount the repo and pass container paths: `docker run --rm -v "$PWD:/data" ghcr.io/metaschema-framework/oscal-cli:3.2.0 validate /data/ssp.json`.
- **Import targets must exist in CI too.** Remote hrefs need network access. Vendor catalogs into the repo, or point hrefs at local copies.
- **Each call starts a JVM** (about 0.7 s minimum). For hundreds of files, run them in parallel (`xargs -P`). `--threads` only parallelises constraint checks inside one file.
- **Upload SARIF** with GitHub's `github/codeql-action/upload-sarif` to show findings in code scanning. Remember the warning `kind` quirk when you gate on SARIF instead of the exit code.
