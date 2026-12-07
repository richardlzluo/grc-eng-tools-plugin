# Profiles, conversion, Metapath and Metaschema (oscal-cli 3.2.0)

## Resolving a profile

```bash
oscal-cli validate profile.json                                   # 1. catch unknown control ids first
oscal-cli resolve-profile --to=json --pretty-print profile.json resolved.json
oscal-cli validate resolved.json                                  # 2. the result is a catalog
```

- **`--to` is required**, even when the format stays the same.
- **Destination.** With no destination, the catalog goes to stdout (clean JSON/YAML/XML, no banner line). An existing destination needs `--overwrite`.
- **Remote input.** The profile can be a URL. Its relative hrefs then resolve against that URL. Resolving NIST's LOW profile straight from `raw.githubusercontent.com` works.
- **`--pretty-print`** writes keys in OSCAL order (`metadata` first). Without it the content is the same but in another order (`groups` before `metadata`). Use it whenever the output gets committed or diffed.
- **`--relative-to <uri>`** makes the generated `source-profile` link relative to that location (e.g. `--relative-to=file:/abs/path/out/` gives `../profiles/org.json`). Without it the link is `""`.
- **Metadata stamped on the result:** a new `uuid`, `last-modified` = now, the prop `resolution-tool: libOSCAL-Java`, and the profile's title and version. `oscal-version` is set to the tool's OSCAL version (1.2.3 in 3.2.0), even when the profile says 1.1.2. Because of `uuid` and `last-modified`, two runs never produce byte-identical files. Diff with those keys excluded.

### What resolution does and doesn't check

| Situation | Result |
|---|---|
| `with-ids` contains an id not in the catalog (`zz-99`, `ac-2.99`) | **Silently dropped**, exit 0. `validate profile.json` reports `oscal-profile-import-include-exclude-control-id-in-imported-catalog` (exit 1) |
| `set-parameters` names an unknown `param-id` | Exit 5: `Unable to apply the set-parameter at '/profile/modify[1]/set-parameter[1]'. The parameter 'ac-1_prm_2' does not exist in the resolved catalog.` |
| Import href can't be loaded | Exit 5: `Unable to resolve profile '…'. Unable to load resource '…'` |
| `#uuid` import whose first rlink is missing (other rlinks exist) | Exit 5. Other rlinks are not tried |

### IDs in NIST SP 800-53 rev5 (oscal-content)

- **Controls:** lower case with a dot for enhancements: `ac-2`, `ac-2.1`, `sc-28`.
- **Parameters:** mostly `<control>_odp.<nn>` with a zero-padded control number: `ac-01_odp.05`, `ac-02_odp.01`. A few legacy ids remain, such as `ac-1_prm_1`. Look them up rather than guessing:
  `python3 -c 'import json;c=json.load(open("NIST_SP-800-53_rev5_catalog.json"))["catalog"];g=[g for g in c["groups"] if g["id"]=="ac"][0];print([p["id"] for p in g["controls"][0]["params"]])'`
- **The LOW baseline** (rev5.2.0 content) resolves to 149 controls in 18 groups.

### Worked example: an organization baseline

`profiles/org.json`, importing the JSON catalog directly. This was run and checked.

```json
{ "profile": {
  "uuid": "6f0d2b5e-3c1a-4c55-9a51-0d6f3b1d2a10",
  "metadata": { "title": "Org baseline", "last-modified": "2026-12-07T00:00:00Z", "version": "1.0", "oscal-version": "1.1.2" },
  "imports": [ { "href": "../catalogs/NIST_SP-800-53_rev5_catalog.json",
      "include-controls": [ { "with-ids": ["ac-1", "ac-2", "ac-2.1", "sc-28"] } ] } ],
  "merge": { "as-is": true },
  "modify": {
    "set-parameters": [ { "param-id": "ac-01_odp.05", "values": ["annually"] } ],
    "alters": [ { "control-id": "sc-28", "adds": [ { "position": "ending",
        "props": [ { "name": "label", "ns": "https://example.org/ns", "value": "ORG-SC28" } ] } ] } ]
  } } }
```

`oscal-cli resolve-profile --to=json --pretty-print profiles/org.json out/org-resolved.json` gives a catalog containing controls `ac-1, ac-2, ac-2.1, sc-28`. `ac-01_odp.05` has `values: ["annually"]`, and `sc-28` ends with the added prop. `merge.as-is: true` keeps the catalog's group structure (`ac`, `sc`). Without a `merge` directive, controls come out flat.

## Converting formats

```bash
oscal-cli convert --to=xml  cd.json cd.xml
oscal-cli convert --to=yaml cd.json cd.yaml
oscal-cli -q convert --to=json cd.yaml > cd.json     # stdout needs -q, or a 'Converting …' line comes first
oscal-cli convert --to=json --overwrite cd.xml cd.json
```

- **No validation happens.** A schema-invalid or constraint-invalid document converts with exit 0. Run `validate` before and after.
- **Key order.** Output keys are not in canonical OSCAL order (e.g. `components` before `metadata`). The content is the same.
- **JSON→XML and markdown.** Markup fields in JSON are Markdown. `convert --to=xml` parses them and **fails on bracket text** that looks like a link reference. NIST's rev5 catalog JSON trips on `AC-03(07)_ODP[01]`:
  `Unexpected error occurred: Link references are not supported by Metaschema. Perhaps you have an unescaped bracket in the following string? …`
  The exit code is 6, and the **destination is left truncated**: about 143 KB of well-formed but incomplete XML, where the full file is about 5.7 MB. Validating it reports bogus errors. Always check the exit code and `rm` the destination on failure. Workarounds:
  - Convert from the XML original. For NIST content, use the published XML.
  - Escape the brackets in the JSON markdown (`\[01\]`).
  - XML→JSON→XML round-trips cleanly, because oscal-cli escapes what it writes.
- **No stdin.** `-` is treated as a file name, and `/dev/stdin` fails format detection.

## Metapath queries

```bash
M=https://raw.githubusercontent.com/usnistgov/OSCAL/v1.1.3/src/metaschema/oscal_complete_metaschema.xml
oscal-cli metaschema metapath eval -m "$M" -i catalog.json -e "count(//control)"
oscal-cli metaschema metapath eval -m "$M" -i catalog.json -e "string-join(//control/@id ! string(), ',')"
oscal-cli metaschema metapath eval -m "$M" -i catalog.json -e "//control[@id='ac-1']/param[@id='ac-01_odp.05']/value ! string()"
oscal-cli metaschema metapath eval -e "1 + 1"      # no document: -m/-i not needed
```

- **The docs' form is wrong.** `oscal-cli metapath eval -e … file` gives exit 3 (`Unrecognized option: -e`). The command lives under `metaschema`. A document needs `-i` plus `-m` (exit 7 without `-m`).
- **Stdout is noisy.** `Loading '<module>'` lines (one per imported module), `Generating Java classes in: /tmp/…`, and class-name clash warnings come before the result. The result is the **last line(s)**: `… | tail -n 1` for a single value.
- **`-q` hides the result as well.** Don't use it here.
- **Node results** print as `file:…#/catalog/group[1]/control[1]/@id<ac-1>`. Markup fields print as a parse tree. Convert with `! string()` or `string-join(…)`.
- **Paths** use model names (`control`, `param`, `prop`, `part`), flags with `@`, and string literals in single quotes.
- **Cost.** Each call downloads and compiles the module (several seconds), so batch questions into one expression when you can. For simple JSON lookups, `jq` is faster. Metapath's real value is testing `-c` constraint expressions and querying XML.
- **OSCAL functions** (from `metaschema metapath list-functions`): `has-oscal-namespace(prop, 'ns')`, `resolve-profile(doc)`, `resolve-reference(uri[, media-type])`, plus XPath 3.1-style `fn:` functions.

## Metaschema module commands

For people extending OSCAL or writing their own Metaschema models:

```bash
oscal-cli metaschema validate "$M"                                         # module well-formed and valid
oscal-cli metaschema generate-schema --as=json <module.xml> schema.json    # or --as=xml for XSD; --inline-types
oscal-cli metaschema generate-diagram <module.xml> diagram.mmd           # Mermaid erDiagram text
oscal-cli metaschema validate-content -m <module.xml> doc.json             # same flags as validate
oscal-cli metaschema list-allowed-values <module.xml> [out.yaml]           # YAML of allowed-values by path
oscal-cli metaschema convert --to=xml -m <module.xml> doc.json doc.xml
```

All of these print `Generating Java classes in: …` and may warn about class-name clashes. Both are harmless. `oscal-cli list-allowed-values` (top level, deprecated) dumps OSCAL's own allowed values without needing a module.
