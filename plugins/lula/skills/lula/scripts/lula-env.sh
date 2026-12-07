#!/usr/bin/env bash
# lula-env.sh [dir]
#
# Read-only probe the lula skill runs before acting. It reports:
#   - which `lula` binary will be used and its version, compared with the
#     version the skill was written against (Lula 1, v0.16.0);
#   - settings that silently change lula's behaviour: a lula-config.yaml in
#     [dir] (lula reads it from the CURRENT directory), LULA_CONFIG, and the
#     NAMES of LULA_* environment variables (values are never printed, since
#     LULA_VAR_* often holds secrets);
#   - whether a kubeconfig exists (the kubernetes domain needs a cluster; it
#     is not contacted here);
#   - OSCAL documents under [dir]: model and oscal-version. lula 0.16.0 only
#     reads OSCAL 1.0.x-1.1.3; current NIST oscal-content (1.2.x) fails with
#     "error creating catalog" / "version 1.2.3 is not supported";
#   - for each component definition: its control-implementation sources and
#     framework props (the -t targets), and every rel: lula link with whether
#     it resolves (back-matter uuid present, file: target exists, checksum
#     matches, and the linked validation's relative file-spec paths exist
#     relative to the COMPONENT's directory, which is where `lula validate`
#     looks). Broken links become silent not-satisfied results;
#   - Lula validation files: domain/provider types, executable requests and
#     create-resources (which make `lula validate` prompt or skip), and
#     schema traps: Rego with no blank line (fails the rego pattern), Rego v1
#     keywords without `import rego.v1` (lula bundles OPA 0.70, Rego v0),
#     non-RFC-4122 uuids;
#   - assessment-results files: number of results and threshold per target.
#
# Nothing is validated, fetched or executed. Deep checks need python3 with
# PyYAML; without it only the file list is shown. Skips .git, node_modules,
# .venv and other dot-directories. Always exits 0, so it never blocks the
# skill. Read the output, not the exit status.
#
# Environment:
#   LULA_BIN   use this lula binary instead of the one on PATH.
set -u
dir="${1:-$PWD}"
TESTED_VERSION="v0.16.0"   # keep in step with the version stated in SKILL.md

# --- Find the binary ---------------------------------------------------------
bin="${LULA_BIN:-$(command -v lula 2>/dev/null || true)}"
if [ -n "$bin" ] && [ ! -x "$bin" ]; then
  echo "lula: LULA_BIN=$bin is not an executable"
elif [ -z "$bin" ]; then
  echo "lula: NOT FOUND (not on PATH, LULA_BIN unset)"
  echo "install: release binary from https://github.com/defenseunicorns-labs/lula1/releases/tag/$TESTED_VERSION, or 'brew tap defenseunicorns/tap && brew install lula'"
else
  # `lula version` prints just the tag, e.g. "v0.16.0".
  ver="$("$bin" version 2>/dev/null | tr -d '[:space:]')"
  echo "lula: $bin"
  echo "version: ${ver:-unknown}   (skill written against $TESTED_VERSION, Lula 1)"
  case "$ver" in
    v0.*) ;;
    "") echo "WARNING: could not read the version" ;;
    *) echo "WARNING: not a Lula 1 v0.x release. Lula 2 is a different tool; commands in this skill may not exist." ;;
  esac
fi

if [ ! -d "$dir" ]; then
  echo "dir: $dir is not a directory"
  exit 0
fi
dir="$(cd "$dir" && pwd)"
echo "dir: $dir"

# --- Config and environment --------------------------------------------------
if [ -f "$dir/lula-config.yaml" ]; then
  echo "lula-config.yaml: present (only read when lula runs with this as the current directory)"
  sed -n 's/^\([a-z_]*\):.*/  key: \1/p' "$dir/lula-config.yaml" | head -n 12
fi
[ -n "${LULA_CONFIG:-}" ] && echo "LULA_CONFIG: $LULA_CONFIG"
envs="$(env | sed -n 's/^\(LULA_[A-Za-z0-9_]*\)=.*/\1/p' | grep -v -e '^LULA_BIN$' -e '^LULA_ENV_PYTHON$' | tr '\n' ' ')"
[ -n "$envs" ] && echo "LULA_* env set (values hidden): $envs"
kc="${KUBECONFIG:-$HOME/.kube/config}"
if [ -f "${kc%%:*}" ]; then
  echo "kubeconfig: ${kc%%:*} exists (kubernetes-domain validations will use its current context)"
else
  echo "kubeconfig: none. Kubernetes-domain validations will be not-satisfied ('unable to connect to the cluster')"
fi

# --- Scan documents (python, read-only) -------------------------------------
# Deep checks need PyYAML; LULA_ENV_PYTHON can name a python that has it.
py="${LULA_ENV_PYTHON:-python3}"
if ! command -v "$py" >/dev/null 2>&1; then
  echo "$py not found: skipping the document scan"
  exit 0
fi
"$py" -I - "$dir" <<'PY'
import hashlib, json, os, re, sys

root = sys.argv[1]
try:
    import yaml
except Exception:
    yaml = None

SKIP = {"node_modules", "venv", "__pycache__", "target", "dist", "build"}
MODELS = ("catalog", "profile", "component-definition", "system-security-plan",
          "assessment-plan", "assessment-results", "plan-of-action-and-milestones")
UUID_RE = re.compile(r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$")
REGO_PATTERN = re.compile(r".*\S\s\n.*")
SUPPORTED = re.compile(r"^1\.(0\.\d+|1\.[0-3])$")
NS = "https://docs.lula.dev/oscal/ns"
MAX_FILES = 400

if yaml is not None:
    class L(yaml.SafeLoader):
        pass
    L.yaml_implicit_resolvers = {k: [r for r in v if r[0] != "tag:yaml.org,2002:timestamp"]
                                 for k, v in yaml.SafeLoader.yaml_implicit_resolvers.items()}

def load_all(p):
    with open(p, encoding="utf-8") as fh:
        text = fh.read()
    if p.endswith(".json"):
        return [json.loads(text)], text
    if yaml is None:
        return None, text
    # Templated files ({{ ... }}) may not parse; that is fine.
    return [d for d in yaml.load_all(text, Loader=L) if d is not None], text

rel = lambda p: os.path.relpath(p, root)
files = []
for d, subdirs, names in os.walk(root):
    subdirs[:] = sorted(s for s in subdirs if not s.startswith(".") and s not in SKIP)
    for n in sorted(names):
        if n.rsplit(".", 1)[-1].lower() in ("yaml", "yml", "json"):
            files.append(os.path.join(d, n))
files = files[:MAX_FILES]

if yaml is None:
    print("PyYAML not available: basic scan only (set LULA_ENV_PYTHON to a python with PyYAML for validation checks)")
    for p in files:
        try:
            text = open(p, encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        m = re.search(r'^\s*\{?\s*"?(' + "|".join(MODELS) + r')"?\s*:', text[:4096], re.M)
        if m:
            v = re.search(r'oscal-version"?\s*:\s*"?([0-9.]+)', text)
            ov = v.group(1) if v else "?"
            flag = "" if SUPPORTED.match(ov) else "   <-- NOT readable by lula 0.16.0 (max 1.1.3)"
            print("  %s  [%s, oscal-version %s]%s" % (rel(p), m.group(1), ov, flag))
            # rel: lula links: an href within a few lines of `rel: lula`
            for hm in re.finditer(r'href"?\s*:\s*[\'"]?([^\'"\s,}]+)[\'"]?(?:[^\n]*\n){0,3}?[^\n]*rel"?\s*:\s*[\'"]?lula[\'"]?\s*$', text, re.M):
                href = hm.group(1)
                status = "?"
                if href.startswith("#"):
                    status = "ok" if re.search(r'uuid"?\s*:\s*[\'"]?' + re.escape(href[1:]), text) else "MISSING back-matter resource"
                elif href.startswith("file:"):
                    path = href[5:].partition("@")[0]
                    full = path if os.path.isabs(path) else os.path.join(os.path.dirname(p), path)
                    status = "ok" if os.path.exists(full) else "MISSING file"
                elif href.startswith(("http:", "https:")):
                    status = "remote"
                print("      link %s: %s" % (href, status))
        elif re.search(r"^provider:\s*$", text, re.M) and re.search(r"^domain:\s*$", text, re.M):
            print("  %s  [lula validation]" % rel(p))
    sys.exit(0)

def check_validation(v, where, base_dir):
    """Print one line per problem found in a Lula validation dict."""
    out = []
    if not isinstance(v, dict):
        return ["not a mapping"]
    meta = v.get("metadata") or {}
    u = meta.get("uuid")
    if u is not None and not UUID_RE.match(str(u)):
        out.append("metadata.uuid %r is not an RFC 4122 v1-5 uuid (schema rejects it; use `lula tools uuidgen`)" % u)
    dom = v.get("domain") or {}
    prov = v.get("provider") or {}
    dtype, ptype = dom.get("type"), prov.get("type")
    if dtype == "api":
        for r in (dom.get("api-spec") or {}).get("requests") or []:
            if isinstance(r, dict) and r.get("executable"):
                out.append("api request %r is executable: `lula validate` prompts (hangs in CI) unless --confirm-execution; --non-interactive skips it (not-satisfied)" % r.get("name"))
            if isinstance(r, dict) and str(r.get("method", "get")).lower() == "post":
                out.append("api request %r uses POST" % r.get("name"))
    if dtype == "kubernetes":
        ks = dom.get("kubernetes-spec") or {}
        if ks.get("create-resources"):
            out.append("kubernetes create-resources: WRITES to the cluster")
    if dtype == "file":
        for fp in (dom.get("file-spec") or {}).get("filepaths") or []:
            path = (fp or {}).get("path", "")
            if path and "{{" not in path and "://" not in path:
                full = path if os.path.isabs(path) else os.path.join(base_dir, path)
                if not os.path.exists(full):
                    out.append("file-spec path %r not found (relative to %s)" % (path, rel(base_dir) or "."))
    if ptype == "opa":
        rego = (prov.get("opa-spec") or {}).get("rego") or ""
        if rego and not REGO_PATTERN.search(rego):
            out.append("rego has no blank line: fails the schema pattern '.*\\S\\s\\n.*' ('schema is invalid'). Add an empty line")
        if re.search(r"^\s*\w[\w.\[\]\"]*\s*(\:?=\s*.*)?\s+if\b", rego, re.M) and "rego.v1" not in rego and "future.keywords" not in rego:
            out.append("rego uses `if` without `import rego.v1`: lula bundles OPA 0.70 (Rego v0), so this fails to compile")
        for mname, mpath in ((prov.get("opa-spec") or {}).get("modules") or {}).items():
            full = mpath if os.path.isabs(mpath) else os.path.join(base_dir, mpath)
            if not os.path.exists(full):
                out.append("opa module %s -> %s not found" % (mname, mpath))
    return ["%s %s/%s" % (where, dtype or "?", ptype or "?")] + ["    ! " + o for o in out]

problems = 0
validations, oscal_docs = [], []
for p in files:
    try:
        docs, text = load_all(p)
    except Exception:
        continue
    for i, d in enumerate(docs or []):
        if not isinstance(d, dict):
            continue
        model = next((m for m in MODELS if m in d), None)
        if model:
            oscal_docs.append((p, model, d[model]))
        elif "provider" in d and "domain" in d:
            validations.append((p, i, d))

if not oscal_docs and not validations:
    print("OSCAL documents / Lula validations: none found (looked at %d json/yaml files)" % len(files))

for p, model, body in oscal_docs:
    ov = str(((body or {}).get("metadata") or {}).get("oscal-version", "?"))
    flag = "" if SUPPORTED.match(ov) else "   <-- NOT readable by lula 0.16.0 (max 1.1.3)"
    print("%s  [%s, oscal-version %s]%s" % (rel(p), model, ov, flag))
    if not SUPPORTED.match(ov):
        problems += 1
    if model == "component-definition":
        base = os.path.dirname(p)
        bm = {r.get("uuid"): r for r in ((body.get("back-matter") or {}).get("resources") or []) if isinstance(r, dict)}
        sources, frameworks, links = set(), set(), 0
        for comp in body.get("components") or []:
            for ci in comp.get("control-implementations") or []:
                sources.add(ci.get("source"))
                for pr in ci.get("props") or []:
                    if pr.get("name") == "framework" and pr.get("ns") == NS:
                        frameworks.add(pr.get("value"))
                for ir in ci.get("implemented-requirements") or []:
                    lula_links = [l for l in ir.get("links") or [] if l.get("rel") == "lula"]
                    if not lula_links:
                        print("    %s: no rel: lula link -> reported not-satisfied" % ir.get("control-id"))
                    for l in lula_links:
                        links += 1
                        href = l.get("href", "")
                        status = "ok"
                        if href.startswith("#"):
                            if href[1:] not in bm:
                                status = "MISSING back-matter resource"
                        elif href.startswith("file:"):
                            path, _, csum = href[5:].partition("@")
                            full = path if os.path.isabs(path) else os.path.join(base, path)
                            if not os.path.exists(full):
                                status = "MISSING file (%s)" % rel(full)
                            else:
                                if csum:
                                    data = open(full, "rb").read()
                                    algos = {32: "md5", 40: "sha1", 64: "sha256", 128: "sha512"}
                                    a = algos.get(len(csum))
                                    if not a or hashlib.new(a, data).hexdigest() != csum.lower():
                                        status = "CHECKSUM MISMATCH (lula reports 'validation #<uuid> not found')"
                                # `lula validate` resolves file-spec paths and opa
                                # modules against the COMPONENT's directory.
                                if status == "ok" and os.path.dirname(os.path.abspath(full)) != os.path.abspath(base):
                                    try:
                                        vdocs, _ = load_all(full)
                                    except Exception:
                                        vdocs = []
                                    for vd in vdocs or []:
                                        if not isinstance(vd, dict):
                                            continue
                                        rels = [((fp or {}).get("path") or "") for fp in ((vd.get("domain") or {}).get("file-spec") or {}).get("filepaths") or []]
                                        rels += list((((vd.get("provider") or {}).get("opa-spec") or {}).get("modules") or {}).values())
                                        for rp in rels:
                                            if rp and "{{" not in rp and "://" not in rp and not os.path.isabs(rp) \
                                                    and not os.path.exists(os.path.join(base, rp)):
                                                status = ("PATH TRAP: %r exists for `dev validate` but `lula validate` looks for %s "
                                                          "(relative to the component) -> NOT evaluated" % (rp, rel(os.path.join(base, rp))))
                                                break
                        elif href.startswith(("http:", "https:")):
                            status = "remote (fetched at validate time)"
                        else:
                            status = "unrecognised href (needs '#uuid', 'file:' or 'http(s):')"
                        if status.startswith(("MISSING", "CHECKSUM", "unrec", "PATH TRAP")):
                            problems += 1
                        print("    %s -> %s: %s" % (ir.get("control-id"), href, status))
        print("    targets (-t): sources=%s frameworks=%s" % (sorted(s for s in sources if s), sorted(f for f in frameworks if f)))
        for u, r in bm.items():
            desc = r.get("description") or ""
            if "provider:" in desc and "domain:" in desc and "{{" not in desc:
                try:
                    v = yaml.load(desc, Loader=L)
                except Exception as e:
                    print("    back-matter %s: validation does not parse: %s" % (u, str(e)[:100])); problems += 1
                    continue
                lines = check_validation(v, "    back-matter %s" % u, base)
                problems += sum(1 for x in lines if "! " in x)
                if len(lines) > 1:
                    print("\n".join(lines))
    if model == "assessment-results":
        per = {}
        for r in body.get("results") or []:
            props = {pr.get("name"): pr.get("value") for pr in r.get("props") or [] if pr.get("ns") == NS}
            per.setdefault(props.get("target", "?"), []).append(props.get("threshold"))
        for t, th in per.items():
            print("    target %s: %d result(s), threshold flags (newest first) %s" % (t, len(th), th))

for p, i, v in validations:
    where = "%s%s" % (rel(p), "" if i == 0 else " (doc %d)" % (i + 1))
    lines = check_validation(v, where + "  [lula validation]", os.path.dirname(p))
    if v.get("tests"):
        lines[0] += "  tests=%d" % len(v["tests"])
    problems += sum(1 for x in lines if "! " in x)
    print("\n".join(lines))

if problems:
    print("NOTE: %d problem(s) flagged above. Most of them make lula report not-satisfied (exit 0) rather than fail." % problems)
PY
exit 0
