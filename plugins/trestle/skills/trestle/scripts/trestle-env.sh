#!/usr/bin/env bash
# trestle-env.sh [dir] — report the trestle install and the trestle workspace that contains [dir] (default: cwd).
# Read-only. Always exits 0 so it can run as a context probe; read the output, not the status.
set -u
dir="${1:-$PWD}"
TESTED_VERSION="5.2.1"

bin="${TRESTLE_BIN:-$(command -v trestle 2>/dev/null || true)}"
if [ -z "$bin" ]; then
  # Common project-local venv locations.
  for c in "$dir/.venv/bin/trestle" "$dir/venv/bin/trestle" "$dir/venv.trestle/bin/trestle"; do
    [ -x "$c" ] && bin="$c" && break
  done
fi

if [ -z "$bin" ]; then
  echo "trestle: NOT FOUND (not on PATH, TRESTLE_BIN unset, no ./.venv/bin/trestle)"
  echo "install: pipx install compliance-trestle   # or: python3 -m pip install compliance-trestle (Python 3.11-3.14)"
else
  ver="$("$bin" version 2>/dev/null | head -n 1)"
  echo "trestle: $bin"
  echo "version: ${ver:-unknown}   (skill written against v$TESTED_VERSION)"
  case "$ver" in
    *"version v5."*) ;;
    *"version v"*) echo "warning: not trestle 5.x; flags and model types may differ. Check '$bin <command> --help'." ;;
  esac
fi

# Walk up from $dir looking for a .trestle directory.
root=""
d="$(cd "$dir" 2>/dev/null && pwd)" || d=""
while [ -n "$d" ]; do
  if [ -d "$d/.trestle" ]; then root="$d"; break; fi
  [ "$d" = "/" ] && break
  d="$(dirname "$d")"
done

if [ -z "$root" ]; then
  echo "workspace: none (no .trestle above $dir); run 'trestle init' in the intended root, or pass -tr <root>"
  exit 0
fi

echo "workspace: $root"
for kind in catalogs profiles component-definitions system-security-plans assessment-plans assessment-results plan-of-action-and-milestones mapping-collections; do
  [ -d "$root/$kind" ] || continue
  names="$(find "$root/$kind" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -exec basename {} \; 2>/dev/null | sort | tr '\n' ' ')"
  [ -n "$names" ] && echo "  $kind: $names"
done
# .trestle/config.ini stores beta state as: [beta] / enabled_features = a, b
beta="$(sed -n 's/^[[:space:]]*enabled_features[[:space:]]*=[[:space:]]*//p' "$root/.trestle/config.ini" 2>/dev/null | head -n 1)"
[ -n "$beta" ] && echo "  beta enabled: $beta"
exit 0
