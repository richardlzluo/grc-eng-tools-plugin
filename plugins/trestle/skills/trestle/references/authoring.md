# trestle author: markdown authoring in depth

Source: the trestle 5.2.1 docs (tutorials/Trestle_authoring/ssp_profile_catalog_authoring.md, trestle_author_jinja.md), checked against real runs.

## The cycle

`*-generate` converts JSON to one markdown file per control, in `<out>/<group>/<control>.md`. You or the user edit the markdown. `*-assemble` converts it back to JSON. Repeat as needed:

- Regenerating into an existing directory keeps the prose already there. If a part is removed from the source JSON, its prose is lost on the next generate.
- `-fo/--force-overwrite` deletes the output directory's markdown first. Run assemble before using it.
- Assemble compares against an existing output and writes only if something changed. The comparison happens after `-vn` is applied and before `-r` regenerates UUIDs.
- `-n/--name` on assemble names the parent JSON, whose metadata, back-matter and so on are kept. It defaults to `--output`. The first catalog-assemble from an original catalog should pass `-n orig`. Later runs can omit it.

```
trestle author catalog-generate -n orig_catalog -o md_catalog
trestle author catalog-assemble -n orig_catalog -m md_catalog -o assembled_catalog
trestle author catalog-assemble -m md_catalog -o assembled_catalog      # later cycles
```

## YAML header keys

| Key | Where | Meaning |
|---|---|---|
| `x-trestle-set-params` | catalog / profile / ssp | Parameters. Catalog: `values:` (applied with `catalog-assemble -sp`). Profile: `values:` = incoming values (read-only), `profile-values:` = this profile's SetParameters (applied with `profile-assemble -sp`). SSP: `ssp-values:` = the SSP's SetParameters |
| `x-trestle-global` | all | `sort-id` (ordering), `profile: {title, href}` |
| `x-trestle-sections` | profile | `short_name: Long Title` mapping for added guidance parts |
| `x-trestle-add-props` | profile / ssp | List of `{name, value, ns?, smt-part?}`. `smt-part: b.` attaches to a statement part |
| `x-trestle-comp-def-rules` | component / ssp | Rules per component (read-only) |
| `x-trestle-rules-params` | component / ssp | Rule parameters, with `options` (read-only) |
| `x-trestle-comp-def-rules-param-vals` | component / ssp | Rule parameter values. Add `component-values:` (component-generate) or `ssp-values:` (ssp-generate) to change them |
| `x-trestle-param-values` | component | Resolved control parameter values (informational) |
| `x-trestle-statement`, `x-trestle-leveraging-comp` | ssp inheritance view | Leveraged statement UUIDs (don't edit) and mapped local components (by title) |

A `values:` entry can be a single string on the same line or a `-` list. Use `-y/--yaml-header file.yaml` on generate to merge extra header content into every control. By default the markdown's own values win; `-ohv` makes the supplied file win.

## Catalog markdown

`# ac-1 - \[Access Control\] Policy and Procedures`: the bracketed text is the group title. Statement items keep their labels in brackets (`\[a.\]`, `\[(a)\]`). Parameters appear as `{{ insert: param, ac-1_prm_1 }}`. You can add items and controls. You can't remove existing controls or add groups when updating an existing catalog. You can't create new controls that contain controls.

## Profile markdown

Everything above `# Editable Content` is the control as received and is read-only. Below it:
- `## Control <Title>` adds a new part after the statement. Lower heading levels (`###`, `####`) make subparts.
- `## Part a.` adds a subpart under the top-level statement part labelled `a.`.
- Part names are snake_case versions of the title, unless `-s 'short:Long Title'` or the `x-trestle-sections` header maps them.
- `-rs` on generate adds prompts for required sections. On assemble it fails if they're empty. `-as` on assemble fails if any other section is present.
- Only headings GitHub would render count. Headings inside HTML comments or tags, code blocks, links or blockquotes are ignored.

## Component definition markdown

The output goes to `<out>/<component title>/<source name>/<group>/<control>.md`. The source name is the workspace profile or catalog name, or `source_001`… for external URIs. Each control file has the prose under `## What is the solution and how is it implemented?`, then `### Rules:` (read-only) and `### Implementation Status: <status>`, plus `## Implementation for part X.` sections where rules or prose exist. Rules and parameters are stored as component properties (`Rule_Id`, `Rule_Description`, `Parameter_Id`, `Parameter_Description`, `Parameter_Value_Alternatives`), linked by a shared `remarks` tag. You can't create new rule associations from markdown.

## SSP markdown

Generated from a profile plus optional component definitions. Parameter values are substituted into the statement in brackets. Per control:

```
## What is the solution and how is it implemented?
### This System
<prose for the whole system>
#### Implementation Status: planned
### <Component title>
<prose for this component>
#### Rules:
  - rule_id            (read-only)
#### Implementation Status: implemented
______________________________________________________________________
## Implementation for part a.
...
```

- The status must be one of `implemented`, `partial`, `planned`, `alternative`, `not-applicable`.
- By default, parts are written out only when a component has a rule for them. `-iap/--include-all-parts` writes every part for `This System`.
- If no component definitions are given, the only component is `This System`. Any component you add later must exist in a component definition that you pass to `ssp-assemble -cd`.
- To make the final document, run `trestle assemble system-security-plan -n <name>`. For a formatted document, use `author jinja`.

### Inheritance (leveraged authorizations)

`ssp-generate … -ls/--leveraged-ssp <provider_ssp>` adds `<md>/inheritance/<leveraged component>/<control>_<stmt>/<uuid>.md` files. There are three kinds: provided-only, responsibility-only, and shared. In each one, set `x-trestle-leveraging-comp: - name: <local component title>` and fill in `# Satisfied Statement Description`. Files left as `REPLACE_ME` are skipped. Don't change the UUIDs. `ssp-assemble` picks up the inheritance directory automatically.

`profile-inherit -p parent -s leveraged_ssp -o delta` builds a profile that imports the parent and excludes controls that are fully inherited. A control counts as fully inherited when every component has provided statements, no responsibility statements, and status `implemented`.

### ssp-filter

`trestle author ssp-filter -n my_ssp -p my_profile -c 'comp_a:comp_b' -is 'planned,partial' -co 'customer-configured' -o culled`. Control origination values are `system-specific`, `inherited`, `customer-configured`, `customer-provided` and `organization`. Component names ignore case and spaces. The filter fails if the profile references a control the SSP lacks, or if a named component is missing.

## profile-resolve parameter display

`-sv` substitutes values. Where there's no value it shows the choices, or else the label. `-bf '[.]'` wraps each value, with the dot standing for the value. `-vap 'ACME Assignment:'` and `-vnap 'Assignment:'` add a prefix depending on whether a value is assigned. `-sl` with `-lp 'Label:'` shows labels instead of values. All the value-display options require `-sv`.

## jinja

`trestle author jinja -i tmpl.md.jinja -o out.md [-p profile] [-ssp ssp] [-lut lut.yaml -elp a.b] [-dp]`
- `-p` exposes `catalog` (resolved) and `catalog_interface`. `-ssp` adds `ssp_md_writer` and requires `-p`.
- Custom tags: `{% md_clean_include 'f.md' heading_level=2 %}`, `{% mdsection_include 'f.md' '# Heading' %}`, `{% md_datestamp format='%B %d, %Y' newline=false %}`.
- Filters: `as_list`, `get_default`, `first_or_none`, `get_party`, `parties_for_role`, `diagram_href`.
- `-dp` renders the template once per control into `<out>/<group>/<control>.md`, with `control_writer.write_control_with_sections(control, profile, group_title, [sections], {titles})` available.
