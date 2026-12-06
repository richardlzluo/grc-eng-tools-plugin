# Governed documents: trestle author docs | folders | headers

These commands enforce structure on ordinary markdown (and on drawio metadata) in a git repo, typically in CI. A workspace made with `trestle init --govdocs` contains only `.trestle/`. Templates live in `.trestle/author/<task>/<version>/`, and the governed documents in `<root>/<task>/`.

All three commands take a positional action, `setup | create-sample | template-validate | validate`, plus `-tn/--task-name <task>`.

| Command | Template layout | Validates |
|---|---|---|
| `author docs` | One `template.md` per task, applied to every `<task>/*.md` (flat unless `-r`) | Markdown header keys and heading structure |
| `author folders` | A folder of templates (`*.md`, `*.drawio`). Every instance subfolder must contain all of them, with the same names | Structure and content per file |
| `author headers` | `template.md` and/or `template.drawio`, matched by extension. `-g/--global` uses `.trestle/author/__global__` across tasks | Headers/metadata only |

The `setup` action creates the template folder at version `0.0.1` unless you pass `-tv/--template-version`. `create-sample` copies the template into the task folder: `<task>_000.md` for `docs`, `sample_folder_N/` for `folders`. `headers` has no `create-sample`.

## Validation rules

**Header**: checked only with `-hv/--header-validate`. Use `-hov/--header-only-validate` to skip the body.
- The document must contain every template key, except keys starting with `x-trestle` and keys listed in `x-trestle-ignore: a, b`. Only keys are checked, not values.
- It must not add keys of its own.
- `x-trestle-template-version` must match. Otherwise `-tv` forces a version, which is meant for testing.

**Body headings**:
- Every template heading must be present, in the same order and hierarchy.
- No new top-level (`#`) headings.
- A template heading wrapped in `{}` (e.g. `# {Title}`) matches any text.
- `-gh/--governed-heading 'Name'`: the `**Key:** value` lines under that heading can't change.

**Other flags**:
- `-ig/--ignore '^_.*'`: regex for files and folders to skip.
- `-rv/--readme-validate`: include README.md, which is skipped by default.
- `-r/--recurse`: include subfolders (`docs`, `headers`).
- `-vtt/--validate-template-type`: choose each document's template by its `x-trestle-template-type` header rather than by file name. This allows several instances per template.
- `headers --exclude` is deprecated; use `--ignore`.

**drawio**: metadata is read from the first tab only (Edit → Edit Data).

## Upgrading a template version

```bash
trestle author docs setup -tn decisions -tv 0.1.1     # then copy the 0.1.0 template and add the new keys/headings
trestle author docs create-sample -tn decisions -tv 0.1.1
trestle author docs validate -tn decisions             # each doc is checked against the version in its header
```
