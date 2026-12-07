#!/usr/bin/env bash
# c2pcli-env.sh [plugin-dir] — report the c2pcli install and check a C2P plugin directory.
# Read-only. Always exits 0; read the output, not the status.
# Plugin dir resolution: argument, then $C2P_PLUGIN_DIR, then ./c2p-plugins, then c2p-plugins next to the c2pcli binary.
set -u
TESTED_VERSION="2.0.0-rc.1"

bin="${C2PCLI_BIN:-$(command -v c2pcli 2>/dev/null || true)}"
if [ -z "$bin" ]; then
  echo "c2pcli: NOT FOUND (not on PATH, C2PCLI_BIN unset)"
  echo "install: download compliance-to-policy-go-cli_<os>_<arch>.tar.gz (+ plugin archives) from"
  echo "         https://github.com/oscal-compass/compliance-to-policy-go/releases and verify against the release checksums.txt"
else
  echo "c2pcli: $bin"
  ver="$("$bin" version 2>/dev/null | head -n 1)"
  echo "version: ${ver#version: }   (skill written against v$TESTED_VERSION)"
fi

real_bin=""
if [ -n "$bin" ]; then
  real_bin="$bin"
  # Resolve one level of symlink so we can look next to the real binary.
  if [ -L "$bin" ]; then
    t="$(readlink "$bin")"
    case "$t" in /*) real_bin="$t" ;; *) real_bin="$(dirname "$bin")/$t" ;; esac
  fi
fi

pdir=""
for cand in "${1:-}" "${C2P_PLUGIN_DIR:-}" "./c2p-plugins" "${real_bin:+$(dirname "$real_bin")/c2p-plugins}"; do
  [ -n "$cand" ] && [ -d "$cand" ] && { pdir="$cand"; break; }
done

if [ -z "$pdir" ]; then
  echo "plugin-dir: none found (c2pcli defaults to ./c2p-plugins relative to cwd; pass -p <dir> to oscal2policy/result2oscal)"
  exit 0
fi
pdir="$(cd "$pdir" && pwd)"
echo "plugin-dir: $pdir   (pass as: -p $pdir)"

found=0
for m in "$pdir"/c2p-*-manifest.json; do
  [ -e "$m" ] || continue
  found=1
  python3 -I - "$m" "$pdir" <<'EOF'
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
    have = hashlib.sha256(open(exe, "rb").read()).hexdigest()
    status = "sha256 OK" if have == want else f"SHA256 MISMATCH (manifest {want[:12]}..., file {have[:12]}...) -> c2pcli will fail 'checksums did not match'"
req = [c["name"] for c in d.get("configuration", []) if c.get("required")]
opt = [f'{c["name"]}={c.get("default","")}' for c in d.get("configuration", []) if not c.get("required")]
print(f"  plugin {pid}: {status}")
print(f"    config required: {', '.join(req) or '-'}" + (f"; optional: {', '.join(opt)}" if opt else ""))
EOF
done
[ "$found" = 1 ] || echo "  no c2p-*-manifest.json files in $pdir"
exit 0
