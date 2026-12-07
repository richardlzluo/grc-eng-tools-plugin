# trestle task

Tasks are transformers configured by an INI file. They are not configured by flags.

```bash
trestle task -l                         # list tasks
trestle task <task> -i                  # authoritative config keys and CSV/XLSX columns (prefer this over tutorials)
trestle task <task> -c path/to/task.ini # run; the INI needs a [task.<task>] section
```

Relative paths in the INI are resolved from the directory you run trestle in, normally the workspace root.

## Tasks in 5.2.1

| Task | Converts |
|---|---|
| `csv-to-oscal-cd` | CSV → component definition (the rules/checks mapping c2p consumes) |
| `csv-to-oscal-mc` | CSV → mapping collection |
| `xlsx-to-oscal-cd` | spreadsheet → component definition |
| `xlsx-to-oscal-profile` | spreadsheet → profile |
| `xlsx-to-oscal-poam` | POA&M spreadsheet → POA&M |
| `cis-xlsx-to-oscal-catalog`, `cis-xlsx-to-oscal-cd` | CIS benchmark spreadsheet → catalog / component definition |
| `ocp4-cis-profile-to-oscal-catalog`, `ocp4-cis-profile-to-oscal-cd` | OpenShift CIS profile → catalog / component definition |
| `oscal-catalog-to-csv` | catalog → CSV (`level = control\|statement`) |
| `oscal-profile-to-osco-profile` | profile → OpenShift Compliance Operator profile |
| `xccdf-result-to-oscal-ar`, `osco-result-to-oscal-ar` | XCCDF / OSCO scan results → partial assessment results |
| `tanium-result-to-oscal-ar` | Tanium results → partial assessment results |
| `aws-config-result-to-oscal-ar` | AWS Config `EvaluationResults` JSON → partial assessment results (only `.json`/`.jsn`, no recursion) |
| `base`, `pass-fail` | test/demo tasks |

The `*-to-oscal-ar` tasks write the `results` part of an assessment-results document, not a whole one. Validate that output with `trestle partial-object-validate -f out.json -e assessment-results.results`.

## csv-to-oscal-cd (from `-i`, 5.2.1)

```ini
[task.csv-to-oscal-cd]
title = My component definition
version = 1.0
csv-file = data/rules.csv
output-dir = component-definitions/my-cd     ; writes component-definition.json here
; component-definition = <existing cd to update>
; class.Rule_Id = scc_class
; output-overwrite = true
; validate-controls = warn                   ; on | warn | off(default): check controls exist in the resolved profile
```

CSV row 1 holds the column names, row 2 holds descriptions, and data starts on row 3. Required columns use a `$$` prefix, optional ones `$`, and a `#` prefix makes the column a comment that's ignored.
- Required: `$$Component_Title`, `$$Component_Description`, `$$Component_Type`, `$$Rule_Id`, `$$Rule_Description`, `$$Profile_Source`, `$$Profile_Description`, `$$Control_Id_List` (space-separated, e.g. `ia-2 ia-2.1`), `$$Namespace`.
- Optional: `$Check_Id`, `$Check_Description` (both required when `Component_Type` is `validation`), `$Target_Component`, `$Original_Risk_Rating`, `$Adjusted_Risk_Rating`, `$Risk_Adjustment`, `$Parameter_Id`, `$Parameter_Description`, `$Parameter_Value_Alternatives`. For more parameter sets, add a numbered suffix: `_1`, `_2`, ….
- `Profile_Source` can be `trestle://profiles/<name>/profile.json`. That lets `component-generate` name the source directory after the profile.

The tested sequence: write the CSV and INI, run `trestle task csv-to-oscal-cd -c cd.ini`, then `trestle validate -f component-definitions/<cd>/component-definition.json`, then `trestle author component-generate -n <cd> -o cd_md`.

## csv-to-oscal-mc

The required columns are `source_resource`, `target_resource`, `map_source_id_ref_list`, `map_target_id_ref_list` and `map_relationship`. Optional: `map_confidence_score`, `map_coverage`. Config keys: `title`, `version`, `csv-file`, `output-dir`, `output-overwrite`.

## xlsx-to-oscal-poam

Config keys: `xlsx-file` (required), `work-sheet-name` (default `Open POA&M Items`), `output-dir`, `title`, `version` (all required), `system-id`, `output-overwrite`, `validate-required-fields = on|warn|off`, `quiet`. The required columns are `POAM ID`, `Weakness Name`, `Weakness Description` and `Controls`. Many FedRAMP-style optional columns are supported; `-i` lists them.

## xccdf-result-to-oscal-ar

Config keys: `input-dir` and `output-dir` (required), `checking`, `output-overwrite`, `quiet`, `title`, `description`, `type`, `property-name-to-class = "target:scc_inventory_item_id, version:scc_check_version"`, `timestamp` (ISO 8601). There's also an optional `oscal-metadata.yaml` in the input directory that maps scan names to component and inventory subjects.
