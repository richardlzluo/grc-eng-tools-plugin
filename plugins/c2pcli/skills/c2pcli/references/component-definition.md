# Component definitions that c2pcli can use

c2p reads rules, checks and framework names from OSCAL **properties**, through oscal-sdk-go 0.0.9. A property is seen only if its `ns` contains:

```
https://oscal-compass.github.io/compliance-trestle/schemas/oscal
```

Suffixes such as `…/cd`, `…/cd/kubernetes` or `…/cd/kyverno` are fine. Properties in any other namespace are silently ignored.

## Minimal working shape (tested with 2.0.0-rc.1)

```json
{
  "component-definition": {
    "uuid": "…", "metadata": {"title": "…", "last-modified": "…", "version": "1.0", "oscal-version": "1.1.2"},
    "components": [
      {
        "uuid": "…", "type": "software", "title": "Kubernetes", "description": "Kubernetes",
        "props": [
          {"name": "Rule_Id",          "ns": "<TRESTLE_NS>/cd", "value": "allowed-base-images", "remarks": "rule_set_0"},
          {"name": "Rule_Description", "ns": "<TRESTLE_NS>/cd", "value": "Only approved base images", "remarks": "rule_set_0"}
        ],
        "control-implementations": [{
          "uuid": "…",
          "source": "https://…/NIST_SP-800-53_rev5_catalog.json",
          "description": "NIST r5",
          "props": [{"name": "Framework_Short_Name", "ns": "<TRESTLE_NS>", "value": "nist_800_53"}],
          "implemented-requirements": [{
            "uuid": "…", "control-id": "cm-8.3", "description": "",
            "statements": [{"statement-id": "cm-8.3_smt.a", "uuid": "…", "description": "",
              "props": [{"name": "Rule_Id", "ns": "<TRESTLE_NS>/cd", "value": "allowed-base-images"}]}]
          }]
        }]
      },
      {
        "uuid": "…", "type": "validation", "title": "Kyverno", "description": "Kyverno",
        "props": [
          {"name": "Rule_Id",           "ns": "<TRESTLE_NS>/cd", "value": "allowed-base-images", "remarks": "rule_set_1"},
          {"name": "Check_Id",          "ns": "<TRESTLE_NS>/cd", "value": "allowed-base-images", "remarks": "rule_set_1"},
          {"name": "Check_Description", "ns": "<TRESTLE_NS>/cd", "value": "Kyverno policy allowed-base-images", "remarks": "rule_set_1"}
        ]
      }
    ]
  }
}
```

**Target component** (any type except `validation`):
- Rules are declared as component-level properties.
- Properties that share a `remarks` tag form one rule set, e.g. `Rule_Id`, `Rule_Description` and any `Parameter_Id`/`Parameter_Description`/`Parameter_Value_Alternatives`.
- An implemented requirement, or one of its statements, links to a rule with a `Rule_Id` property.

**Validation component**:
- `title` selects the plugin, case-insensitively: `Kyverno` → `kyverno`, `OCM` → `ocm`.
- Its rule sets map `Rule_Id` → `Check_Id` (+ `Check_Description`).
- You need one validation component per engine. A file with several engines produces one merged posture.

**Framework short name** (the value passed as `-n`), taken in order:
1. the control implementation's `Framework_Short_Name` property in the trestle namespace;
2. otherwise, `<id>` parsed from a `source` of exactly three path parts, `<models>/<id>/<file>.json`, e.g. `profiles/nist-low/profile.json` → `nist-low`.

`trestle://profiles/nist-low/profile.json` doesn't parse: after path cleaning it has four parts. Neither does a URL. In those cases add the property.

**Waivers**: set a `waived` = `true` property (trestle namespace) on a rule that is expected to fail because of a known exception. The posture then reports it as waived instead of failed.

**Rule parameters**: OCM passes `Parameter_Id` values from the rule set into a generated `ConfigMap`.

## Recipe: generate one with compliance-trestle (tested with trestle 5.2.1)

This uses trestle's `csv-to-oscal-cd` task. Run it in a trestle workspace that contains the profile. Every row uses the trestle namespace, and the validation component is a row with `Component_Type` = `validation`.

`data/c2p.csv` (row 1 is the column names, row 2 the descriptions, data starts at row 3):

```csv
$$Component_Title,$$Component_Description,$$Component_Type,$$Rule_Id,$$Rule_Description,$$Profile_Source,$$Profile_Description,$$Control_Id_List,$$Namespace,$Check_Id,$Check_Description
A human readable name,Description,Type,Rule id,Rule description,Profile href,Profile description,Controls,Namespace,Check id,Check description
Kubernetes,Kubernetes cluster,Service,allowed-base-images,Only approved base images,profiles/nist-low/profile.json,NIST LOW,cm-8.3,https://oscal-compass.github.io/compliance-trestle/schemas/oscal/cd,,
Kyverno,Kyverno,validation,allowed-base-images,,,,,https://oscal-compass.github.io/compliance-trestle/schemas/oscal/cd,allowed-base-images,Kyverno policy allowed-base-images
```

`data/c2p.ini`:
```ini
[task.csv-to-oscal-cd]
title = Kubernetes rules for c2p
version = 1.0
csv-file = data/c2p.csv
output-dir = component-definitions/k8s-c2p
```

Run it:
```bash
trestle task csv-to-oscal-cd -c data/c2p.ini
c2pcli tools cd2ap -d component-definitions/k8s-c2p/component-definition.json -n nist-low -o assessment-plan.json
```

Two pitfalls:
- `Profile_Source` must be the plain relative path `profiles/<name>/profile.json`, not `trestle://…`. Otherwise c2p can't find a framework short name.
- csv-to-oscal-cd has no way to set a control-implementation property. An extra `Framework_Short_Name` column becomes a component property, which doesn't help.

trestle still accepts the relative source, so `trestle validate` and `trestle author component-generate` work on the result.
