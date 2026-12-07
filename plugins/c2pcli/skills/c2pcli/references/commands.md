# c2pcli 2.0.0-rc.1 command reference

Taken from `c2pcli <cmd> --help`. The only global flag is `--debug` (debug-level logging). `-h/--help` works everywhere.

| Command | Purpose | Flags |
|---|---|---|
| `oscal2policy` | Component definition or assessment plan → native policies, written to each plugin's `output-dir` | `-d/--component-definition <file>` with `-n/--name <framework>`, **or** `-a/--assessment-plan <file>`; `-c/--config-path` (default `c2p-config.yaml`); `-p/--plugin-dir` (default `c2p-plugins`) |
| `result2oscal` | Engine results in `policy-results-dir` → OSCAL assessment results | same input flags as above; `-c`; `-p`; `-o/--out` (default `./assessment-results.json`) |
| `oscal2posture` | Assessment results + definitions → compliance posture markdown | same input flags as above; `-c`; `-r/--assessment-results` (default `./assessment-results.json`); `--catalog <file>` (or `catalog:` in the config; required); `-o/--out` (default `-` = stdout); `--table` (summary table instead of detail). **No `-p`**: it doesn't run the plugins |
| `tools cd2ap` | Component definition → assessment plan | `-d/--component-definition` (req), `-n/--name` (req), `-o/--out` (default `./assessment-plan.json`) |
| `version` | Print version, commit and date | — |
| `completion bash\|zsh\|fish\|powershell` | Shell completion script | — |

Input rules for `oscal2policy`, `result2oscal` and `oscal2posture`:
- `-d` and `-a` are mutually exclusive. A `component-definition:` key in the config counts as `-d`.
- `-n` is required with `-d` and unused with `-a`.
- `-d` on the command line overrides the config's `component-definition:`.

## Output shapes

- **`oscal2policy` (Kyverno)**: `<output-dir>/<Rule_Id>/*.yaml`, a copy of the matching policy-resources folder. Each plugin also uses its `temp-dir` as scratch space.
- **`oscal2policy` (OCM)**: OCM `Policy`, `PolicySet`, `Placement`, `PlacementBinding` and a `ConfigMap` of parameters, written under `output-dir`.
- **`oscal2posture --table`**:
  ```
  ### Component: <target component title>
  | Control ID | Status | Failed Rules | Missing Rules | Passed Rules |
  | cm-8.3 | 🔴 Failed | allowed-base-images | - | - |
  ```
  Statuses seen: `🔴 Failed`, `🟡 Missing Results`. A rule whose `waived` property is `true` (trestle namespace) is reported as waived. If a waived rule passes, it's listed under Passed Rules.
- **Without `--table`**: per-control detail listing failed and passed rules, subject titles and failure reasons.

## Typical log lines (stderr)

```
[INFO]  c2pcli: Searching for plugins in <dir>
[INFO]  c2pcli.kyverno: plugin process exited: ...
[INFO]  c2pcli: Writing assessment results to <file>.
```
Errors appear as `Error: <message>` followed by the usage text, with exit code 1.
