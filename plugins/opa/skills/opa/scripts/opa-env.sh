#!/usr/bin/env bash
# opa-env.sh [dir]
#
# Read-only probe the opa skill runs before acting. It reports:
#   - which `opa` binary will be used, its version compared with the version
#     the skill was written against, and its default Rego version;
#   - for [dir] (default: current directory): the number of Rego policy and test
#     files, their packages, any bundle .manifest files, data.json/data.yaml
#     files, and other JSON/YAML files sitting next to .rego files (opa loads
#     those as data when given the directory, which can cause "merge error");
#   - the result of `opa check` on the directory, flagging v0 Rego syntax.
#
# Skips .git, node_modules, .venv and other dot-directories. Always exits 0,
# even when opa is missing or the check fails, so it never blocks the skill.
# Read the output, not the exit status.
#
# Environment:
#   OPA_BIN   use this opa binary instead of the one on PATH.
set -u
dir="${1:-$PWD}"
TESTED_VERSION="1.21.4"   # keep in step with the version stated in SKILL.md

# --- Find the opa binary --------------------------------------------------
bin="${OPA_BIN:-$(command -v opa 2>/dev/null || true)}"
if [ -z "$bin" ]; then
  echo "opa: NOT FOUND (not on PATH, OPA_BIN unset)"
  echo "install: https://www.openpolicyagent.org/docs/#1-download-opa (static binary) or: brew install opa"
else
  # `opa version` prints "Version: 1.21.4" and "Rego Version: v1" among other lines.
  ver="$("$bin" version 2>/dev/null | sed -n 's/^Version: //p')"
  rego="$("$bin" version 2>/dev/null | sed -n 's/^Rego Version: //p')"
  echo "opa: $bin"
  echo "version: ${ver:-unknown}   rego: ${rego:-unknown}   (skill written against $TESTED_VERSION, rego v1)"
  # OPA 0.x defaults to Rego v0 syntax, so the skill's v1 examples won't parse there.
  case "$ver" in
    0.*) echo "WARNING: OPA 0.x defaults to Rego v0; v1 syntax needs 'import rego.v1'. Upgrade or adapt." ;;
  esac
fi

if [ ! -d "$dir" ]; then
  echo "dir: $dir is not a directory"
  exit 0
fi
dir="$(cd "$dir" && pwd)"
echo "dir: $dir"

# --- Scan the project -----------------------------------------------------
# One find over the tree, pruning directories that never hold policy.
files="$(find "$dir" \( -name .git -o -name node_modules -o -name .venv -o -name venv -o -name '.?*' \) -prune -o -type f \
  \( -name '*.rego' -o -name '.manifest' -o -name '*.json' -o -name '*.yaml' -o -name '*.yml' \) -print 2>/dev/null)"

rego="$(printf '%s\n' "$files" | grep '\.rego$' || true)"
tests="$(printf '%s\n' "$rego" | grep '_test\.rego$' || true)"
n_rego=$(printf '%s' "$rego" | grep -c . || true)
n_test=$(printf '%s' "$tests" | grep -c . || true)
echo "rego files: $n_rego (tests: $n_test)"

if [ "$n_rego" -gt 0 ]; then
  # Packages: the first `package` line of each file, deduplicated.
  pkgs="$(printf '%s\n' "$rego" | while IFS= read -r f; do sed -n 's/^package[[:space:]]\{1,\}\([^[:space:]]*\).*/\1/p' "$f" | head -n 1; done | sort -u)"
  echo "packages: $(printf '%s' "$pkgs" | tr '\n' ' ' | cut -c1-600)"
fi

manifests="$(printf '%s\n' "$files" | grep '/\.manifest$' || true)"
[ -n "$manifests" ] && printf 'bundle manifest: %s\n' $manifests

datafiles="$(printf '%s\n' "$files" | grep -E '/data\.(json|ya?ml)$' || true)"
[ -n "$datafiles" ] && echo "data files: $(printf '%s' "$datafiles" | grep -c .) ($(printf '%s' "$datafiles" | head -n 3 | sed "s|^$dir/||" | tr '\n' ' '))"

# Other JSON/YAML in directories that also contain .rego: loaded as data by
# `opa eval -d <dir>` / `opa test <dir>`.
if [ "$n_rego" -gt 0 ]; then
  regodirs="$(printf '%s\n' "$rego" | xargs -I{} dirname {} | sort -u)"
  mixed="$(printf '%s\n' "$files" | grep -E '\.(json|ya?ml)$' | grep -vE '/data\.(json|ya?ml)$' | while IFS= read -r f; do
    d="$(dirname "$f")"; printf '%s\n' "$regodirs" | grep -qxF "$d" && echo "$f"; done || true)"
  if [ -n "$mixed" ]; then
    echo "WARNING: non-data JSON/YAML next to .rego files (loaded as data with -d <dir>; may cause 'merge error'):"
    printf '%s\n' "$mixed" | head -n 5 | sed "s|^$dir/|  |"
  fi
fi

# --- Compile check --------------------------------------------------------
# `opa check` is read-only: it parses and compiles, nothing is written.
if [ -n "$bin" ] && [ "$n_rego" -gt 0 ]; then
  out="$(printf '%s\n' "$rego" | tr '\n' '\0' | xargs -0 "$bin" check 2>&1)"
  if [ -z "$out" ]; then
    echo "opa check: OK"
  else
    echo "opa check: ERRORS"
    printf '%s\n' "$out" | head -n 8 | sed "s|$dir/||g; s/^/  /"
    printf '%s' "$out" | grep -q '`if` keyword is required' && echo "  -> v0 Rego syntax; migrate with opa fmt --v0-v1 (SKILL.md rule 7) or pass --v0-compatible"
  fi
fi
exit 0
