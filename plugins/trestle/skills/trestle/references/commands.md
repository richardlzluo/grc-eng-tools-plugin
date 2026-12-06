# trestle 5.2.1 command reference

Generated from `trestle <cmd> --help` for v5.2.1. Every command also accepts `-h`, `-v/--verbose` and `-tr/--trestle-root <dir>`. Those are omitted below unless they behave differently.

`<type>` is one of: `assessment-plan`, `assessment-results`, `catalog`, `component-definition`, `mapping-collection`, `plan-of-action-and-milestones`, `profile`, `system-security-plan`.

Workspace directories (plural forms): `catalogs/`, `profiles/`, `component-definitions/`, `system-security-plans/`, `assessment-plans/`, `assessment-results/`, `plan-of-action-and-milestones/`, `mapping-collections/`. `dist/` holds the assembled single files.

## Workspace and models

| Command | Purpose | Flags |
|---|---|---|
| `init` | Create a workspace in cwd | `-fl/--full` (default: models + `dist/` + govdocs), `-loc/--local` (models only, no `dist/`), `-gd/--govdocs` (`.trestle/` only) |
| `import` | Copy an OSCAL file/URL into the workspace (validates first; source must be outside the workspace; extension must be .json/.yaml/.yml) | `-f/--file` (req, path or URL), `-o/--output` (req, model name), `-r/--regenerate` (new UUIDs) |
| `create` | New sample model, or add an element into an existing file | `-t/--type <type>` + `-o/--output <name>` for a new model; `-f/--file <file>` + `-e/--element <path>` to add an element; `-iof/--include-optional-fields`; `-x/--extension json\|yaml\|yml` |
| `remove` | Remove an element from a file (reverse of `create -f -e`) | `-f/--file` (req), `-e/--element` (req) |
| `replicate` | Copy a model already in the workspace | positional `<type>`; `-n/--name` (req), `-o/--output` (req), `-r/--regenerate` |
| `describe` | Show what a file or element contains | `-f/--file` (req), `-e/--element` (no `*` or `,`) |
| `split` | Break a model into sub-files | `-f/--file`, `-e/--element` (comma list; `.*` suffix = one file per list item). Without `-f`, the file is inferred from cwd and element |
| `merge` | Reverse of split; run from the model directory | `-e/--element` (req; at least 2 parts, last merges into second-last; `'catalog.*'` = everything) |
| `assemble` | Join split files into `dist/<plural>/<name>.<ext>` | positional `<type>`; `-n/--name <name>` or `-t/--type` (all models of the type); `-x/--extension json\|yaml\|yml` |
| `validate` | Validate (duplicates, oscal_version, refs, catalog param ids, links) | exactly one of `-f/--file <path>`, `-t/--type <type>` (optionally with `-n/--name`), `-a/--all`; `-q/--quiet`. Non-zero exit on failure |
| `partial-object-validate` | Validate a fragment file (needn't be in a workspace) | `-f/--file` (req), `-e/--element` (req, absolute path e.g. `assessment-results.results`), `-nv/--no-validators` |
| `href` | List or change a profile's import hrefs | `-n/--name <profile>` (req); no `-hr` = list (0-indexed); `-hr/--href <uri>` sets; `-i/--item N` picks which import |
| `version` | trestle + OSCAL version, or a model's metadata version | `-n/--name`, `-t/--type` |
| `canonicalize` | RFC 8785 canonical JSON (any JSON, no OSCAL parsing) | `-f/--file` (req), `-o/--output` (default stdout) |
| `task` | Run a transformer task | positional `task`; `-l/--list`; `-i/--info` (prints required config keys); `-c/--config <ini>` |
| `beta` | Manage beta features | positional `help\|query\|enable\|disable` and `[feature\|all]`; `--verbose` (descriptions) and `-v` (logging) are different flags |

`href` URIs: `trestle://<plural>/<name>/<type>.json` (relative to the workspace root), `https://` (credentials allowed; CA bundle from `REQUESTS_CA_BUNDLE` or `CURL_CA_BUNDLE`), `sftp://` (key from ssh-agent or `SSH_KEY`, no passphrase), `file:///abs/path`.

## author

| Command | Purpose | Flags |
|---|---|---|
| `author catalog-generate` | Catalog → one markdown file per control | `-n/--name` (req), `-o/--output <md dir>` (req), `-fo/--force-overwrite`, `-y/--yaml-header <file>`, `-ohv/--overwrite-header-values` |
| `author catalog-assemble` | Markdown → catalog | `-m/--markdown` (req), `-o/--output` (req), `-n/--name <parent catalog>` (default = output), `-sp/--set-parameters`, `-r/--regenerate`, `-vn/--version <v>` |
| `author profile-generate` | Profile → markdown of its resolved controls, with the profile's adds and set-params editable | `-n/--name` (req), `-o/--output` (req), `-y`, `-fo`, `-ohv`, `-s/--sections 'short:Long Title,…'`, `-rs/--required-sections short,…` |
| `author profile-assemble` | Markdown → profile | `-m/--markdown` (req), `-o/--output` (req), `-n/--name` (parent; default = output; a parent must exist), `-sp`, `-r`, `-vn`, `-s/--sections`, `-rs/--required-sections` (fail if empty), `-as/--allowed-sections` (fail if others present) |
| `author profile-resolve` | Profile → resolved profile catalog (JSON) | `-n/--name` (req), `-o/--output` (req, catalog name), `-sv/--show-values`, `-sl/--show-labels`, `-bf/--bracket-format '[.]'`, `-vap/--value-assigned-prefix`, `-vnap/--value-not-assigned-prefix`, `-lp/--label-prefix` |
| `author profile-inherit` | Parent profile + leveraged SSP → controls-delta profile | `-s/--ssp` (req), `-p/--profile` (req), `-o/--output` (req), `-vn/--version` |
| `author component-generate` | Component definition → markdown per component/source | `-n/--name` (req), `-o/--output` (req), `-fo` |
| `author component-assemble` | Markdown → component definition | `-m/--markdown` (req), `-o/--output` (req, may overwrite the original), `-n/--name`, `-r`, `-vn` |
| `author ssp-generate` | Profile (+ compdefs) → SSP markdown | `-p/--profile` (req; name or href), `-o/--output` (req), `-cd/--compdefs a,b`, `-ls/--leveraged-ssp <name\|href>`, `-y`, `-fo`, `-ohv`, `-iap/--include-all-parts` |
| `author ssp-assemble` | SSP markdown → SSP JSON | `-m/--markdown` (req), `-o/--output` (req), `-cd/--compdefs a,b`, `-n/--name` (parent SSP), `-r`, `-vn` |
| `author ssp-filter` | Trim an SSP | `-n/--name` (req), `-o/--output` (req), `-p/--profile`, `-c/--components 'a:b'` (colon-delimited), `-is/--implementation-status a,b`, `-co/--control-origination a,b`, `-r`, `-vn` |
| `author jinja` | Render a Jinja template with OSCAL context | `-i/--input` (req), `-o/--output` (req), `-lut/--look-up-table <yaml>`, `-elp/--external-lut-prefix`, `-ssp/--system-security-plan` (needs `-p`), `-p/--profile`, `-dp/--docs-profile` (one page per control), `-nc/--number-captions`, `-bf`, `-vap`, `-vnap` |
| `author docs` / `folders` / `headers` | Markdown/drawio governance | positional `validate\|template-validate\|setup\|create-sample`; see `govdocs.md` |

Note the separators: `-cd` and `-is`/`-co` lists are comma-separated, but `ssp-filter -c` component lists are colon-separated.

## Signing (beta: enable once, or pass `--beta` per run)

| Command | Feature | Flags |
|---|---|---|
| `sign` | `json-signing` | `-f/--file` (req), `--private-key` (req, PEM), `-o/--output <envelope>` (req), `--key-password-env VAR`, `--overwrite`, `--digest-algorithm` (default SHA-256), `--subject-name` |
| `verify` | `json-signing` | `-f/--file` (req), `--signature` (req), `--public-key` (req), `--digest-algorithm` (restrict), `--subject-name` |
| `generate-manifest` | `json-manifest-signing` | `-f/--file` (req, primary model), `-o/--output` (req), `--include a.json,b.json`, `--allow-private-uris`, `--overwrite` |
| `sign-manifest` | `json-manifest-signing` | `--manifest` (req), `--private-key` (req), `-o/--output` (req), `--key-password-env`, `--overwrite`, `--digest-algorithm` |
| `verify-manifest` | `json-manifest-signing` | `--manifest` (req), `--signature` (req), `--public-key` (req), `--digest-algorithm` |

Digest algorithms: `SHA-224`, `SHA-256`, `SHA-384`, `SHA-512`, `SHA3-224`, `SHA3-256`, `SHA3-384`, `SHA3-512`.

## Exit codes observed (5.2.1)

| Situation | Code |
|---|---|
| success (including "no changes, not written") | 0 |
| general command error (e.g. import from inside the workspace, missing component definition on ssp-assemble) | 1 |
| validation failure | 4 |
| not inside a trestle workspace | 5 |

`verify` prints nothing on success.
