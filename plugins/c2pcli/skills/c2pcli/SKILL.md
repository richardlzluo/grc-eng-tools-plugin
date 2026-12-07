---
name: c2pcli
description: Use c2pcli (Compliance-to-Policy Go, oscal-compass compliance-to-policy-go v2) to turn OSCAL component definitions or assessment plans into native policies for Kyverno or Open Cluster Management (OCM), to turn those engines' policy reports back into OSCAL Assessment Results, to render a control-level compliance posture, and to create an assessment plan from a component definition (`c2pcli tools cd2ap`). Use whenever a task mentions c2p, c2pcli, compliance-to-policy, generating Kyverno/OCM policies from OSCAL controls, or converting Kyverno PolicyReports / OCM policy status into OSCAL results.
argument-hint: "[what to do, e.g. 'generate kyverno policies for nist_800_53 from cd.json']"
allowed-tools: Bash(bash ${CLAUDE_SKILL_DIR}/scripts/c2pcli-env.sh*), Bash(python3 ${CLAUDE_SKILL_DIR}/scripts/ar-fixup.py *), Bash(c2pcli version*), Bash(c2pcli * --help*)
---

# c2pcli (Compliance-to-Policy, Go)

Written against **c2pcli 2.0.0-rc.1**, a pre-release with Kyverno and OCM plugins 0.0.1. The CLI internally validates against OSCAL 1.1.3 schemas but accepted 1.2.1 input in testing. This is the Go `c2pcli`, not the Python `c2p` package, whose CLI only has `version`/`tools`.

If the user typed `/c2pcli:c2pcli <request>`, treat `$ARGUMENTS` as the task.

## 1. Check the environment first

```bash
bash ${CLAUDE_SKILL_DIR}/scripts/c2pcli-env.sh [plugin-dir]
```

It finds `c2pcli` and its version, then locates the plugin directory: the argument, `$C2P_PLUGIN_DIR`, `./c2p-plugins`, or `c2p-plugins` next to the binary. For each plugin it checks that the executable's sha256 matches its manifest, and lists the config keys the plugin requires.

- **c2pcli not found**: don't install anything yourself. The binary and the plugins (`kyverno-plugin`, `ocm-plugin`) are separate archives on the GitHub release page. Verify them against the release's `*_checksums.txt`.
- **SHA256 MISMATCH**: c2pcli refuses the plugin with `failed to get plugin client for <id>: checksums did not match`. The v2.0.0-rc.1 release archives ship manifests whose `sha256` doesn't match the binaries. The fix is to set the manifest's `sha256` to the executable's actual hash. Do that only after confirming the executable matches the release checksums file, tell the user, and ask before editing files outside the project.
- **No plugin directory**: `oscal2policy` and `result2oscal` default to `./c2p-plugins` relative to the current directory. Always pass `-p <dir>` explicitly.

## 2. The pipeline

```
component-definition.json --(oscal2policy -d -n)--> native policies in output-dir --> [user deploys: kubectl / GitOps]
  (or assessment-plan.json via tools cd2ap, then -a)
engine state exported to policy-results-dir --(result2oscal)--> assessment-results.json --(oscal2posture)--> posture markdown
```

c2pcli never talks to a cluster. Deploying the policies and exporting results are separate steps (see `references/engines.md`). Don't run `kubectl` against a cluster unless the user asks.

```bash
c2pcli oscal2policy  -c c2p-config.yaml -d cd.json -n nist_800_53 -p ./c2p-plugins
c2pcli result2oscal  -c c2p-config.yaml -d cd.json -n nist_800_53 -p ./c2p-plugins -o assessment-results.json
c2pcli oscal2posture -c c2p-config.yaml -d cd.json -n nist_800_53 -r assessment-results.json --catalog catalog.json [--table] [-o posture.md]
c2pcli tools cd2ap   -d cd.json -n nist_800_53 -o assessment-plan.json
```

## 3. Rules that prevent most failures (all observed in testing)

1. **Config format** (`-c`, default `./c2p-config.yaml`):
   ```yaml
   component-definition: ./cd.json        # optional; -d overrides it
   catalog: ./catalog.json                # needed by oscal2posture unless --catalog is passed
   plugins:
     kyverno: {policy-dir: ..., policy-results-dir: ..., temp-dir: ..., output-dir: ...}
     ocm:     {policy-dir: ..., policy-results-dir: ..., temp-dir: ..., output-dir: ..., policy-set-name: ..., namespace: ...}
   advanced:
     max-plugin-timeout: 3
   ```
   The older `compliance:` / `policyResources:` format, still found in the repo's `internal/testdata`, is obsolete. Each plugin's required keys come from its manifest. A missing key fails with `required value not supplied for option "policy-dir"`. Without a config file there are no plugin settings, so commands that use plugins fail.
2. **Relative paths in the config resolve from the current directory, not from the config file.** Run from the project root or use absolute paths.
3. **`-n` selects a control implementation by framework short name.** A control implementation's short name is:
   - its `Framework_Short_Name` property, when that property's `ns` contains `https://oscal-compass.github.io/compliance-trestle/schemas/oscal`; or
   - otherwise, `<id>` parsed from a source of exactly `<models>/<id>/<model>.json` (e.g. `profiles/nist-low/profile.json` gives `nist-low`).

   A `trestle://…` or `https://…` source is **not** parsed, despite the upstream docs saying otherwise. Either way, a wrong name fails with `framework X is not in control implementations`.
4. **Every property c2p reads (`Rule_Id`, `Check_Id`, `Framework_Short_Name`, parameters) must use the trestle namespace above**, e.g. `…/schemas/oscal/cd`. Rules in another namespace are invisible, and the run fails with `failed to find rules for component "X"`.
5. **A component of `type: validation` picks the plugin by its title**, matched case-insensitively to the plugin id (`Kyverno` → `kyverno`, `OCM` → `ocm`). It maps `Rule_Id` → `Check_Id`. An unknown title fails with `failed to find plugin "<title>"`. A component definition with no validation component fails with a schema error (`assessment-assets/components: minItems`).
6. **`-a` and `-d` are mutually exclusive.** A config file's `component-definition:` key also counts as `-d`, so when using `-a`, use a config without that key. With `-d`, `-n` is required (`"name" option is not set`).
7. **Kyverno and OCM resolve policies differently.** Kyverno `oscal2policy` copies `<policy-dir>/<Rule_Id>/`. OCM copies `<policy-dir>/<Check_Id>/`, which must contain `policy-generator.yaml`. Kyverno `result2oscal` matches reports by `Check_Id`, which must be the Kyverno policy name. A check with no results shows as `🟡 Missing Results` in the posture rather than as an error. Details in `references/engines.md`.
8. **OCM `oscal2policy` needs the kustomize PolicyGenerator plugin** installed under `$KUSTOMIZE_PLUGIN_HOME`, `$XDG_CONFIG_HOME/kustomize/plugin` or `~/.config/kustomize/plugin`. Without it the run fails with `unable to find plugin root`. OCM `result2oscal` doesn't need it.
9. **Assessment results from c2pcli aren't strictly valid OSCAL.** Findings have an empty `title` and `description`, which trestle and oscal-cli reject. When run with `-d`, `import-ap.href` is also `REPLACE_ME`; with `-a` it points at the plan. If the results will be imported, validated or shared, run the fixup:
   ```bash
   python3 ${CLAUDE_SKILL_DIR}/scripts/ar-fixup.py assessment-results.json                       # dry run
   python3 ${CLAUDE_SKILL_DIR}/scripts/ar-fixup.py assessment-results.json -o assessment-results.json [--import-ap ./assessment-plan.json]
   ```
   Assessment plans from `cd2ap` carry `import-ssp.href: REPLACE_ME`, so full oscal-cli constraint validation of the chain fails until a real SSP is linked.
10. **Exit codes**: 0 on success, 1 on any error. Errors print `Error: …` followed by the usage text, so read the first `Error:` line. Progress logs go to stderr with `[INFO]`. Add `--debug` (a global flag) for the full schema-validation detail.

## 4. Building a component definition for c2p

See `${CLAUDE_SKILL_DIR}/references/component-definition.md` for the exact JSON shape, plus a tested recipe for generating one with compliance-trestle's `csv-to-oscal-cd` task. In short: one target component carries the rules and the control mappings, and one `validation` component per engine carries `Rule_Id`→`Check_Id`, all in the trestle namespace.

## 5. Reference files

- `${CLAUDE_SKILL_DIR}/references/commands.md`: every command and flag in 2.0.0-rc.1.
- `${CLAUDE_SKILL_DIR}/references/component-definition.md`: required structure, namespaces, parameters, waivers, and the trestle CSV recipe.
- `${CLAUDE_SKILL_DIR}/references/engines.md`: per-engine Kyverno and OCM details (directory layout, result file names, how to export them), plus the plugin manifest format.

## 6. Reporting back

List the commands you ran, the files they produced (policies directory, assessment results, posture), and the control-level outcome from `--table`, including any `Missing Results`. Say whether `ar-fixup.py` was applied. Never claim policies were deployed or evaluated against a live cluster unless you actually did that with the user's go-ahead.
