# c2pcli plugin

Teaches Claude Code to use **c2pcli**, the Go CLI from [compliance-to-policy-go](https://github.com/oscal-compass/compliance-to-policy-go). It was written against **2.0.0-rc.1**, with the Kyverno and OCM plugins at 0.0.1.

## What it adds

One skill, `c2pcli`. Claude uses it automatically for compliance-to-policy work, or you can invoke it directly:

```
/c2pcli:c2pcli generate kyverno policies for nist_800_53 from component-definitions/k8s/component-definition.json
```

The skill folder contains:
- `skills/c2pcli/SKILL.md`: the pipeline (`oscal2policy` → deploy → `result2oscal` → `oscal2posture`, plus `tools cd2ap`) and the failure modes seen in testing
- `skills/c2pcli/references/`:
  - the full flag reference
  - the component-definition shape c2p needs, plus a tested compliance-trestle CSV recipe
  - Kyverno and OCM specifics
- `skills/c2pcli/scripts/c2pcli-env.sh`: finds c2pcli and the plugin directory, and checks each plugin manifest's sha256 against its executable
- `skills/c2pcli/scripts/ar-fixup.py`: makes c2pcli's assessment results pass strict OSCAL validators by filling empty finding titles/descriptions and setting the `import-ap` href

## Requirements

`c2pcli` must be on `PATH`, or named in `C2PCLI_BIN`, with the engine plugins in a plugin directory (`-p`, or `C2P_PLUGIN_DIR`). This plugin doesn't install them. Download the CLI and plugin archives from the [releases page](https://github.com/oscal-compass/compliance-to-policy-go/releases) and verify them against the release checksums file.

The v2.0.0-rc.1 plugin manifests ship with the wrong `sha256`, so c2pcli rejects the plugins until you correct it. `c2pcli-env.sh` detects this.

The OCM `oscal2policy` step also needs the kustomize PolicyGenerator plugin.

## Install

```bash
npx grc-engineering-tools install c2pcli
# or, in Claude Code:
/plugin marketplace add richardlzluo/grc-engineering-tools
/plugin install c2pcli@grc-engineering-tools
```
