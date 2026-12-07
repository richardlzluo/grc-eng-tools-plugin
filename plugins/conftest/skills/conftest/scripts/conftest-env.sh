#!/usr/bin/env bash
# conftest-env.sh [dir]
#
# Read-only probe the conftest skill runs before acting. It reports:
#   - which `conftest` binary will be used, its version (and bundled OPA)
#     compared with the version the skill was written against;
#   - settings that silently change conftest's defaults: a conftest.toml /
#     conftest.yaml / conftest.yml / conftest.json in [dir], and CONFTEST_*
#     environment variables;
#   - the policy directory (from the config file, else ./policy, else any
#     directories holding .rego files), its packages and which of them hold
#     deny/violation/warn rules (only `main` is tested without -n), test and
#     exception rules, JSON/YAML files there (not loaded without -d), and two
#     rule shapes conftest gets wrong: boolean `deny if` (counted as passed)
#     and v0 `deny[msg] {` (needs --rego-version v0);
#   - the summary line of `conftest verify` when test files exist.
#
# Skips .git, node_modules, .venv and other dot-directories. Always exits 0,
# even when conftest is missing or verify fails, so it never blocks the skill.
# Read the output, not the exit status.
#
# Environment:
#   CONFTEST_BIN   use this conftest binary instead of the one on PATH.
set -u
dir="${1:-$PWD}"
TESTED_VERSION="0.71.1"   # keep in step with the version stated in SKILL.md

# --- Find the conftest binary ---------------------------------------------
bin="${CONFTEST_BIN:-$(command -v conftest 2>/dev/null || true)}"
if [ -n "$bin" ] && [ ! -x "$bin" ]; then
  echo "conftest: CONFTEST_BIN=$bin is not an executable"
  bin=""
elif [ -z "$bin" ]; then
  echo "conftest: NOT FOUND (not on PATH, CONFTEST_BIN unset)"
  echo "install: https://www.conftest.dev/install/ (brew install conftest, release binary, or openpolicyagent/conftest image)"
else
  # `conftest --version` prints "Conftest: 0.71.1" and "OPA: 1.21.1".
  vout="$("$bin" --version 2>/dev/null)"
  ver="$(printf '%s\n' "$vout" | sed -n 's/^Conftest: //p')"
  opa="$(printf '%s\n' "$vout" | sed -n 's/^OPA: //p')"
  echo "conftest: $bin"
  # The default Rego syntax, read from help: `(default "v1")` on --rego-version.
  regodef="$("$bin" test --help 2>/dev/null | sed -n 's/.*--rego-version.*(default "\([^"]*\)").*/\1/p')"
  echo "version: ${ver:-unknown}   opa: ${opa:-unknown}   default rego: ${regodef:-unknown (no --rego-version flag)}   (skill written against $TESTED_VERSION, rego v1)"
  [ "${regodef:-}" != "v1" ] && echo "WARNING: this conftest doesn't default to Rego v1; the skill's v1 examples may not parse. Upgrade or adapt."
fi

# --- Settings that change defaults ----------------------------------------
envs="$(env | grep '^CONFTEST_' | grep -v '^CONFTEST_BIN=' || true)"
if [ -n "$envs" ]; then
  echo "env overrides (flag > env > config file):"
  printf '%s\n' "$envs" | sed 's/^/  /'
fi

if [ ! -d "$dir" ]; then
  echo "dir: $dir is not a directory"
  exit 0
fi
dir="$(cd "$dir" && pwd)"
echo "dir: $dir"

cfg=""
for f in conftest.toml conftest.yaml conftest.yml conftest.json; do
  [ -f "$dir/$f" ] && { cfg="$dir/$f"; break; }
done
policy_cfg=""
if [ -n "$cfg" ]; then
  echo "config file: ${cfg#$dir/} (read only when conftest runs from $dir, or via -c)"
  sed 's/^/  /' "$cfg" | head -n 12
  # Simple `policy = "x"` / `policy: x` forms only.
  policy_cfg="$(sed -n 's/^[[:space:]]*"\{0,1\}policy"\{0,1\}[[:space:]]*[=:][[:space:]]*"\{0,1\}\([^",]*\)"\{0,1\}.*/\1/p' "$cfg" | head -n 1)"
fi

# --- Locate policies -------------------------------------------------------
# find wrapper that skips directories which never hold policy.
pfind() { local root="$1"; shift; find "$root" -mindepth 1 \( -name .git -o -name node_modules -o -name .venv -o -name venv -o -name '.?*' \) -prune -o "$@" 2>/dev/null; }
pdir=""
for cand in "${CONFTEST_POLICY:-}" "$policy_cfg" policy; do
  [ -n "$cand" ] || continue
  case "$cand" in /*) p="$cand" ;; *) p="$dir/$cand" ;; esac
  [ -d "$p" ] && { pdir="$p"; break; }
done

if [ -z "$pdir" ]; then
  others="$(pfind "$dir" -type f -name '*.rego' -print | xargs -I{} dirname {} 2>/dev/null | sort -u | head -n 5)"
  echo "policy dir: none at ./policy (conftest's default -p)"
  [ -n "$others" ] && { echo "directories with .rego files (pass with -p):"; printf '%s\n' "$others" | sed "s|^$dir/|  |"; }
  exit 0
fi
echo "policy dir: ${pdir#$dir/}"

rego="$(pfind "$pdir" -type f -name '*.rego' -print)"
tests="$(printf '%s\n' "$rego" | grep '_test\.rego$' || true)"
srcs="$(printf '%s\n' "$rego" | grep -v '_test\.rego$' | grep . || true)"
n_rego=$(printf '%s' "$rego" | grep -c . || true)
n_test=$(printf '%s' "$tests" | grep -c . || true)
echo "rego files: $n_rego (tests: $n_test)"

# Packages, and whether each holds rules conftest reports.
rule_re='^(deny|violation|warn)(_[A-Za-z0-9]+)*([[:space:]]|\[|$)'
if [ -n "$srcs" ]; then
  summary="$(printf '%s\n' "$srcs" | while IFS= read -r f; do
    pkg="$(sed -n 's/^package[[:space:]]\{1,\}\([^[:space:]]*\).*/\1/p' "$f" | head -n 1)"
    n=$(grep -Ec "$rule_re" "$f" || true)
    echo "$pkg $n"
  done | awk '{c[$1]+=$2} END {for (p in c) print p, c[p]}' | sort)"
  echo "packages (rule heads named deny/violation/warn):"
  printf '%s\n' "$summary" | head -n 15 | sed 's/^/  /'
  if [ -n "${CONFTEST_NAMESPACE:-}" ] || { [ -n "$cfg" ] && grep -Eq '^[[:space:]]*"?(namespace|all-namespaces)"?[[:space:]]*[=:]' "$cfg"; }; then
    echo "NOTE: namespace set by env/config (shown above); conftest tests only those packages unless -n is given"
  elif ! printf '%s\n' "$summary" | grep -q '^main [1-9]'; then
    echo "NOTE: no deny/violation/warn rules in package main: pass -n <pkg> or --all-namespaces, or conftest reports '0 tests'"
  fi

  # Rule shapes conftest mishandles (see SKILL.md rule 3 and 11).
  boolrules="$(printf '%s\n' "$srcs" | tr '\n' '\0' | xargs -0 grep -HnE '^(deny|violation|warn)(_[A-Za-z0-9]+)*[[:space:]]+(if|:=|=)' 2>/dev/null || true)"
  if [ -n "$boolrules" ]; then
    echo "WARNING: non-set deny/warn rules (counted as PASSED when they fire); use 'deny contains msg if':"
    printf '%s\n' "$boolrules" | head -n 5 | sed "s|^$dir/|  |"
  fi
  v0="$(printf '%s\n' "$srcs" | tr '\n' '\0' | xargs -0 grep -lE '^(deny|violation|warn)(_[A-Za-z0-9]+)*\[[^]]*\][[:space:]]*\{' 2>/dev/null || true)"
  if [ -n "$v0" ]; then
    echo "WARNING: v0 Rego (deny[msg] {) in: $(printf '%s\n' "$v0" | sed "s|^$dir/||" | head -n 3 | tr '\n' ' ')-> use --rego-version v0, or migrate"
  fi
  if printf '%s\n' "$srcs" | tr '\n' '\0' | xargs -0 grep -qE '^exception[[:space:]]' 2>/dev/null; then
    echo "exceptions: defined (exempted results are counted under 'exceptions')"
  fi
fi

datafiles="$(pfind "$pdir" -type f \( -name '*.json' -o -name '*.yaml' -o -name '*.yml' \) -print)"
if [ -n "$datafiles" ]; then
  echo "JSON/YAML under the policy dir (NOT loaded as data unless passed with -d):"
  printf '%s\n' "$datafiles" | head -n 5 | sed "s|^$dir/|  |"
fi

# --- Unit tests -------------------------------------------------------------
# `conftest verify` only evaluates; it writes nothing.
if [ -n "$bin" ] && [ "$n_test" -gt 0 ]; then
  out="$(cd "$dir" && "$bin" verify --no-color -p "$pdir" 2>&1)"
  line="$(printf '%s\n' "$out" | grep -E '^[0-9]+ tests?,' | tail -n 1)"
  if [ -n "$line" ]; then
    echo "conftest verify: $line"
  else
    echo "conftest verify: ERROR"
    printf '%s\n' "$out" | head -n 6 | sed "s|$dir/||g; s/^/  /"
  fi
fi
exit 0
