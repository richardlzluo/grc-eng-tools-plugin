#!/usr/bin/env bash
# trestle-env.sh [dir]
#
# Read-only probe the trestle skill runs before acting. It reports:
#   - which `trestle` binary will be used, and its version compared with the
#     version the skill was written against;
#   - the trestle workspace (the nearest ancestor of [dir] that has a .trestle
#     directory), the OSCAL models already in it, and any beta features enabled.
# [dir] defaults to the current directory.
#
# Always exits 0, even when trestle or a workspace is missing, so it never
# blocks the skill. Read the output, not the exit status.
#
# Environment:
#   TRESTLE_BIN   use this trestle binary instead of searching for one.
set -u
dir="${1:-$PWD}"
TESTED_VERSION="5.2.1"   # keep in step with the version stated in SKILL.md

# --- Find the trestle binary ----------------------------------------------
# Order: $TRESTLE_BIN, then PATH, then common project-local virtualenvs
# (trestle is a Python package, often installed in a venv that isn't activated).
bin="${TRESTLE_BIN:-$(command -v trestle 2>/dev/null || true)}"
if [ -z "$bin" ]; then
  for c in "$dir/.venv/bin/trestle" "$dir/venv/bin/trestle" "$dir/venv.trestle/bin/trestle"; do
    [ -x "$c" ] && bin="$c" && break
  done
fi

if [ -z "$bin" ]; then
  echo "trestle: NOT FOUND (not on PATH, TRESTLE_BIN unset, no ./.venv/bin/trestle)"
  echo "install: pipx install compliance-trestle   # or: python3 -m pip install compliance-trestle (Python 3.11-3.14)"
else
  # `trestle version` prints e.g. "Trestle version v5.2.1 ..." on its first line.
  ver="$("$bin" version 2>/dev/null | head -n 1)"
  echo "trestle: $bin"
  echo "version: ${ver:-unknown}   (skill written against v$TESTED_VERSION)"
  # Warn on another major version: flags and OSCAL model types changed between majors.
  case "$ver" in
    *"version v5."*) ;;
    *"version v"*) echo "warning: not trestle 5.x; flags and model types may differ. Check '$bin <command> --help'." ;;
  esac
fi

# --- Find the workspace root ----------------------------------------------
# Like git with .git: walk up from $dir until a directory containing .trestle
# is found, stopping at /. An unreadable $dir leaves d empty and skips the loop.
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

# --- List the models in the workspace -------------------------------------
# trestle keeps each model as <root>/<model-type-dir>/<name>/, so the
# subdirectory names are the model names that commands take with -n.
# Hidden directories are skipped. Empty model-type directories print nothing.
for kind in catalogs profiles component-definitions system-security-plans assessment-plans assessment-results plan-of-action-and-milestones mapping-collections; do
  [ -d "$root/$kind" ] || continue
  names="$(find "$root/$kind" -mindepth 1 -maxdepth 1 -type d ! -name '.*' -exec basename {} \; 2>/dev/null | sort | tr '\n' ' ')"
  [ -n "$names" ] && echo "  $kind: $names"
done

# --- Beta features --------------------------------------------------------
# .trestle/config.ini stores beta state as: [beta] / enabled_features = a, b
# Print the value of the first enabled_features line, if any.
beta="$(sed -n 's/^[[:space:]]*enabled_features[[:space:]]*=[[:space:]]*//p' "$root/.trestle/config.ini" 2>/dev/null | head -n 1)"
[ -n "$beta" ] && echo "  beta enabled: $beta"
exit 0
