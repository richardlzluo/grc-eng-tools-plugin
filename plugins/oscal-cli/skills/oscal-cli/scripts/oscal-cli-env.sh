#!/usr/bin/env bash
# oscal-cli-env.sh [dir]
#
# Read-only probe the oscal-cli skill runs before acting. It reports:
#   - which `oscal-cli` binary will be used, its version and the liboscal-java
#     version, compared with the version the skill was written against, and
#     whether a Java runtime is reachable (oscal-cli is a Java tool);
#   - OSCAL documents under [dir] (JSON, XML, YAML): their model (catalog,
#     profile, component-definition, ssp, ap, ar, poam, mapping-collection)
#     and oscal-version;
#   - for each document that imports another (profile imports, SSP
#     import-profile, AP import-ssp, AR/POA&M import-ap/import-ssp), the href
#     oscal-cli will follow and whether it can be reached. Constraint
#     validation and profile resolution follow these hrefs and fail (exit 5)
#     when they can't. A "#uuid" href goes through the back-matter resource,
#     and oscal-cli uses only that resource's FIRST rlink;
#   - external constraint files (<metaschema-meta-constraints>) for `-c`.
#
# Nothing is validated, converted or downloaded: remote hrefs are listed, not
# fetched. The import check needs python3 (stdlib only); without it that part
# is skipped. Skips .git, node_modules, .venv and other dot-directories.
# Always exits 0, so it never blocks the skill. Read the output, not the exit
# status.
#
# Environment:
#   OSCAL_CLI_BIN   use this oscal-cli binary instead of the one on PATH.
set -u
dir="${1:-$PWD}"
TESTED_VERSION="3.2.0"   # keep in step with the version stated in SKILL.md

strip() { sed 's/\x1b\[[0-9;]*m//g'; }

# --- Find the binary and Java ----------------------------------------------
bin="${OSCAL_CLI_BIN:-$(command -v oscal-cli 2>/dev/null || true)}"
if [ -n "$bin" ] && [ ! -x "$bin" ]; then
  echo "oscal-cli: OSCAL_CLI_BIN=$bin is not an executable"
  bin=""
elif [ -z "$bin" ]; then
  echo "oscal-cli: NOT FOUND (not on PATH, OSCAL_CLI_BIN unset)"
  echo "install: zip from https://repo1.maven.org/maven2/dev/metaschema/oscal/oscal-cli-enhanced/$TESTED_VERSION/ (needs Java 11+, 17+ recommended), or the ghcr.io/metaschema-framework/oscal-cli image"
else
  echo "oscal-cli: $bin"
  # `--version` prints lines like "oscal-cli 3.2.0 built at ..." and
  # "liboscal-java 7.2.0 built at ...", with ANSI bold codes.
  vout="$("$bin" --version 2>&1 | strip)"
  ver="$(printf '%s\n' "$vout" | sed -n 's/^oscal-cli \([^ ]*\) .*/\1/p' | head -n 1)"
  lib="$(printf '%s\n' "$vout" | sed -n 's/^liboscal-java \([^ ]*\) .*/\1/p' | head -n 1)"
  src="$(printf '%s\n' "$vout" | sed -n 's/^oscal-cli .* at \(https:[^ ]*\).*/\1/p' | head -n 1)"
  if [ -z "$ver" ]; then
    echo "version: could not run it. Output:"
    printf '%s\n' "$vout" | head -n 4 | sed 's/^/  /'
    echo "hint: oscal-cli needs Java. 'Unable to locate a Java Runtime' means set JAVA_HOME or install a JRE 11+."
  else
    echo "version: $ver   liboscal-java: ${lib:-unknown}   (skill written against $TESTED_VERSION / liboscal-java 7.2.0)"
    case "$src" in
      *usnistgov*) echo "WARNING: this is NIST's usnistgov/oscal-cli build. The skill targets the metaschema-framework build; commands and flags differ." ;;
    esac
    case "$ver" in
      3.*) ;;
      *) echo "WARNING: not a 3.x release. Flags such as --threads, --sarif-timing, -o (SARIF) and the generic 'validate' may be missing." ;;
    esac
  fi
fi

if [ ! -d "$dir" ]; then
  echo "dir: $dir is not a directory"
  exit 0
fi
dir="$(cd "$dir" && pwd)"
echo "dir: $dir"

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 not found: skipping the OSCAL document and import scan"
  exit 0
fi

# --- Scan documents and imports (stdlib python, read-only) -----------------
python3 -I - "$dir" <<'PY'
import json, os, re, sys
import xml.etree.ElementTree as ET
from urllib.parse import urlparse, unquote

root = sys.argv[1]
NS = "{http://csrc.nist.gov/ns/oscal/1.0}"
MODELS = {
    "catalog": "catalog", "profile": "profile",
    "component-definition": "component-definition",
    "system-security-plan": "ssp", "assessment-plan": "ap",
    "assessment-results": "ar", "plan-of-action-and-milestones": "poam",
    "mapping-collection": "mapping-collection",
}
SKIP = {"node_modules", "venv", "__pycache__", "target", "dist", "build"}
MAX_FILES = 400
try:
    import yaml  # optional
except Exception:
    yaml = None

docs, constraints, scanned, skipped_yaml = [], [], 0, 0
for d, subdirs, files in os.walk(root):
    subdirs[:] = sorted(s for s in subdirs if not s.startswith(".") and s not in SKIP)
    for f in sorted(files):
        ext = f.rsplit(".", 1)[-1].lower() if "." in f else ""
        if ext not in ("json", "xml", "yaml", "yml"):
            continue
        p = os.path.join(d, f)
        scanned += 1
        if scanned > MAX_FILES:
            break
        try:
            if os.path.getsize(p) > 50_000_000:
                continue
            with open(p, "rb") as fh:
                head = fh.read(4096).decode("utf-8", "replace")
        except OSError:
            continue
        if ext == "xml":
            if "metaschema-meta-constraints" in head:
                constraints.append(p); continue
            m = re.search(r"<([a-z-]+)[^>]*xmlns=\"http://csrc\.nist\.gov/ns/oscal/1\.0\"", head)
            if m and m.group(1) in MODELS:
                docs.append((p, "xml", m.group(1)))
        elif ext == "json":
            m = re.match(r"\s*\{\s*\"([a-z-]+)\"\s*:", head)
            if m and m.group(1) in MODELS:
                docs.append((p, "json", m.group(1)))
        else:
            m = re.search(r"^(?:---\s*\n)?([a-z-]+):\s*$", head, re.M)
            if m and m.group(1) in MODELS:
                docs.append((p, "yaml", m.group(1)))

rel = lambda p: os.path.relpath(p, root)
if not docs:
    print("OSCAL documents: none found (looked at %d json/xml/yaml files)" % min(scanned, MAX_FILES))
else:
    print("OSCAL documents (%d):" % len(docs))

def load(p, fmt, model):
    """Return the document body as a dict-like tree, or None."""
    if fmt == "json":
        with open(p, encoding="utf-8") as fh:
            return json.load(fh).get(model)
    if fmt == "yaml":
        if yaml is None:
            return None
        with open(p, encoding="utf-8") as fh:
            return (yaml.safe_load(fh) or {}).get(model)
    return ET.parse(p).getroot()

def imports_of(body, fmt, model):
    """List the import hrefs oscal-cli follows during constraint validation."""
    keys = {"profile": ["imports"], "ssp": ["import-profile"], "ap": ["import-ssp"],
            "ar": ["import-ap"], "poam": ["import-ssp"]}.get(MODELS[model], [])
    out = []
    if fmt == "xml":
        tags = {"imports": "import"}
        for k in keys:
            for el in body.findall(NS + tags.get(k, k)):
                if el.get("href"): out.append((tags.get(k, k), el.get("href")))
    else:
        for k in keys:
            v = body.get(k)
            for item in (v if isinstance(v, list) else [v] if v else []):
                if isinstance(item, dict) and item.get("href"):
                    out.append((k, item["href"]))
    return out

def first_rlink(body, fmt, uuid):
    if fmt == "xml":
        for r in body.findall(NS + "back-matter/" + NS + "resource"):
            if r.get("uuid") == uuid:
                links = [l.get("href") for l in r.findall(NS + "rlink")]
                return links
        return None
    for r in (body.get("back-matter") or {}).get("resources", []):
        if r.get("uuid") == uuid:
            return [l.get("href") for l in r.get("rlinks", [])]
    return None

def reach(base, href):
    u = urlparse(href)
    if u.scheme in ("http", "https"):
        return "remote (fetched at validate/resolve time; needs network)"
    if u.scheme == "file":
        path = unquote(u.path)
    elif u.scheme:
        return "scheme '%s' (not checked)" % u.scheme
    else:
        path = os.path.normpath(os.path.join(os.path.dirname(base), unquote(u.path)))
    if os.path.exists(path):
        return "ok"
    shown = rel(path) if path.startswith(root + os.sep) else path
    return "MISSING -> validate/resolve-profile will exit 5 (looked for %s)" % shown

MAX_SHOWN = 40
problems = 0
for i, (p, fmt, model) in enumerate(docs):
    quiet = i >= MAX_SHOWN   # past the cap, report only import problems
    try:
        body = load(p, fmt, model)
    except Exception as e:
        if not quiet:
            print("  %s  [%s, %s]  NOT PARSEABLE: %s" % (rel(p), MODELS[model], fmt, str(e)[:120]))
        problems += 1
        continue
    if body is None:
        if not quiet:
            print("  %s  [%s, %s]  (PyYAML not installed: imports not checked)" % (rel(p), MODELS[model], fmt))
        continue
    if fmt == "xml":
        ov = body.findtext(NS + "metadata/" + NS + "oscal-version")
    else:
        ov = (body.get("metadata") or {}).get("oscal-version")
    if quiet:
        if imports_of(body, fmt, model):
            print("  %s  [%s]" % (rel(p), MODELS[model]))
    else:
        print("  %s  [%s, %s, oscal-version %s]" % (rel(p), MODELS[model], fmt, ov or "?"))
    for kind, href in imports_of(body, fmt, model):
        if href.startswith("#"):
            links = first_rlink(body, fmt, href[1:])
            if links is None:
                print("      %s %s -> no back-matter resource with that uuid (exit 5)" % (kind, href)); problems += 1; continue
            if not links:
                print("      %s %s -> resource has no rlink (exit 5)" % (kind, href)); problems += 1; continue
            status = reach(p, links[0])
            extra = "  (other rlinks are NOT tried: %s)" % ", ".join(links[1:]) if len(links) > 1 and status.startswith("MISSING") else ""
            print("      %s %s -> first rlink %s: %s%s" % (kind, href, links[0], status, extra))
        else:
            status = reach(p, href)
            print("      %s %s: %s" % (kind, href, status))
        if status.startswith("MISSING"):
            problems += 1

if len(docs) > MAX_SHOWN:
    print("  (%d more documents not listed; those with imports are shown above)" % (len(docs) - MAX_SHOWN))
if problems:
    print("NOTE: %d import problem(s). Fix the paths (or the first rlink) before validating; --disable-constraint-validation skips ALL OSCAL constraint checks, not just imports." % problems)
if constraints:
    print("external constraint files (pass with -c, AFTER the document path):")
    for c in constraints[:10]:
        print("  " + rel(c))
if scanned > MAX_FILES:
    print("(scan stopped after %d files)" % MAX_FILES)
PY
exit 0
