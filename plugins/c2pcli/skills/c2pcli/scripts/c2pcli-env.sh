#!/usr/bin/env bash
# c2pcli-env.sh [plugin-dir]
#
# Read-only probe the c2pcli skill runs before acting. It reports:
#   - which `c2pcli` binary will be used, and its version compared with the
#     version the skill was written against;
#   - the C2P plugin directory c2pcli should be given with -p, and for each
#     plugin manifest in it: whether the plugin executable exists, whether its
#     sha256 matches the manifest, and which configuration keys it needs.
#
# c2pcli refuses to launch a plugin whose sha256 doesn't match its manifest
# ("checksums did not match"). The 2.0.0-rc.1 release archives shipped with
# wrong values, so this check catches the most common setup failure early.
#
# Plugin directory, first one that exists:
#   1. the [plugin-dir] argument
#   2. $C2P_PLUGIN_DIR
#   3. ./c2p-plugins (c2pcli's own default, relative to the current directory)
#   4. c2p-plugins next to the real c2pcli binary (where release archives unpack)
#
# Always exits 0, even when c2pcli or plugins are missing, so it never blocks
# the skill. Read the output, not the exit status.
#
# Environment:
#   C2PCLI_BIN       use this c2pcli binary instead of the one on PATH.
#   C2P_PLUGIN_DIR   plugin directory to check (see order above).
# Needs python3 for the manifest check.
set -u
TESTED_VERSION="2.0.0-rc.1"   # keep in step with the version stated in SKILL.md

# --- Find the c2pcli binary -----------------------------------------------
bin="${C2PCLI_BIN:-$(command -v c2pcli 2>/dev/null || true)}"
if [ -z "$bin" ]; then
  echo "c2pcli: NOT FOUND (not on PATH, C2PCLI_BIN unset)"
  echo "install: download compliance-to-policy-go-cli_<os>_<arch>.tar.gz (+ plugin archives) from"
  echo "         https://github.com/oscal-compass/compliance-to-policy-go/releases and verify against the release checksums.txt"
else
  echo "c2pcli: $bin"
  # `c2pcli version` prints "version: 2.0.0-rc.1, commit: ..., date: ...";
  # strip the leading "version: " label.
  ver="$("$bin" version 2>/dev/null | head -n 1)"
  echo "version: ${ver#version: }   (skill written against v$TESTED_VERSION)"
fi

# --- Locate the real binary -----------------------------------------------
# c2pcli is often a symlink (e.g. ~/.local/bin/c2pcli -> the unpacked release),
# and the plugins sit next to the target, not the link. Only one level of
# symlink is followed: macOS readlink has no -f, and one level covers the
# usual layout.
real_bin=""
if [ -n "$bin" ]; then
  real_bin="$bin"
  if [ -L "$bin" ]; then
    t="$(readlink "$bin")"
    # A relative link target is relative to the link's own directory.
    case "$t" in /*) real_bin="$t" ;; *) real_bin="$(dirname "$bin")/$t" ;; esac
  fi
fi

# --- Pick the plugin directory --------------------------------------------
# First existing candidate wins. Empty candidates (unset argument or variable,
# or no binary) are skipped.
pdir=""
for cand in "${1:-}" "${C2P_PLUGIN_DIR:-}" "./c2p-plugins" "${real_bin:+$(dirname "$real_bin")/c2p-plugins}"; do
  [ -n "$cand" ] && [ -d "$cand" ] && { pdir="$cand"; break; }
done

if [ -z "$pdir" ]; then
  echo "plugin-dir: none found (c2pcli defaults to ./c2p-plugins relative to cwd; pass -p <dir> to oscal2policy/result2oscal)"
  exit 0
fi
# Make it absolute so the printed `-p` value works from any directory.
pdir="$(cd "$pdir" && pwd)"
echo "plugin-dir: $pdir   (pass as: -p $pdir)"

# --- Check each plugin manifest -------------------------------------------
# Each plugin ships c2p-<id>-manifest.json alongside its executable. The
# manifest names the executable (relative to the plugin dir), its expected
# sha256, and its configuration keys. Python does the JSON parsing and
# hashing. It runs with -I (isolated mode) so nothing from the current
# directory or PYTHON* variables can change its behaviour.
found=0
for m in "$pdir"/c2p-*-manifest.json; do
  [ -e "$m" ] || continue   # the glob matched nothing and was left as-is
  found=1
  python3 -I - "$m" "$pdir" <<'PY'
import hashlib, json, os, sys
m, pdir = sys.argv[1], sys.argv[2]
try:
    d = json.load(open(m))
except Exception as e:
    print(f"  {os.path.basename(m)}: unreadable ({e})"); sys.exit(0)
pid = d.get("metadata", {}).get("id", "?")
exe = os.path.join(pdir, d.get("executablePath", ""))
want = d.get("sha256", "")
if not os.path.isfile(exe):
    status = f"MISSING executable {d.get('executablePath')}"
else:
    # This is the comparison c2pcli makes before it starts the plugin.
    have = hashlib.sha256(open(exe, "rb").read()).hexdigest()
    status = "sha256 OK" if have == want else f"SHA256 MISMATCH (manifest {want[:12]}..., file {have[:12]}...) -> c2pcli will fail 'checksums did not match'"
# Required keys must be set in the c2pcli config file's plugin section.
# Optional keys are shown with their defaults.
req = [c["name"] for c in d.get("configuration", []) if c.get("required")]
opt = [f'{c["name"]}={c.get("default","")}' for c in d.get("configuration", []) if not c.get("required")]
print(f"  plugin {pid}: {status}")
print(f"    config required: {', '.join(req) or '-'}" + (f"; optional: {', '.join(opt)}" if opt else ""))
PY
done
[ "$found" = 1 ] || echo "  no c2p-*-manifest.json files in $pdir"
exit 0
