#!/usr/bin/env bash
# checkov-env.sh [dir]
#
# Read-only probe the checkov skill runs before scanning. It reports:
#   - which `checkov` binary will be used and its version, compared with the
#     version the skill was written against;
#   - whether a platform API key is set (without one, built-in checks have no
#     severity, so --check HIGH / --hard-fail-on HIGH silently do nothing);
#   - settings that silently change a run: CKV_* / BC_* / CHECKOV_* variables
#     and .checkov.yaml|.yml files in [dir], the working directory and $HOME
#     (all of them are merged);
#   - the hidden-path trap: an absolute [dir] containing "/." makes the
#     kubernetes runner scan nothing;
#   - which IaC types are present (Terraform, plan JSON, CloudFormation,
#     Kubernetes, Helm, Kustomize, Dockerfile, Serverless, Bicep/ARM, CI
#     pipelines) and whether helm / kustomize are on PATH when needed;
#   - custom-check directories and the mistakes that make checkov skip them
#     silently (no __init__.py for Python checks, YAML missing required
#     metadata, duplicate file names);
#   - inline suppressions (and ones without a reason), baseline files, and
#     stray report files that checkov would parse as input.
#
# Never runs a scan and writes nothing. Skips .git, node_modules, .terraform,
# .venv, .external_modules and other dot-directories (except .github). Always
# exits 0, even when checkov is missing. Read the output, not the exit status.
#
# Environment:
#   CHECKOV_BIN   use this checkov binary instead of the one on PATH.
set -u
dir="${1:-$PWD}"
TESTED_VERSION="3.4.14"   # keep in step with the version stated in SKILL.md

# --- Binary and version -------------------------------------------------------
bin="${CHECKOV_BIN:-$(command -v checkov 2>/dev/null || true)}"
if [ -n "$bin" ] && [ ! -x "$bin" ]; then
  echo "checkov: CHECKOV_BIN=$bin is not an executable"
  bin=""
elif [ -z "$bin" ]; then
  echo "checkov: NOT FOUND (not on PATH, CHECKOV_BIN unset)"
  echo "install: pip install checkov (venv or pipx), brew install checkov, or the bridgecrew/checkov image"
else
  ver="$("$bin" --version 2>/dev/null | tail -n 1)"
  echo "checkov: $bin"
  echo "version: ${ver:-unknown (checkov --version failed: broken venv?)}   (skill written against $TESTED_VERSION)"
  case "$ver" in
    3.*) ;;
    "") ;;
    *) echo "WARNING: not Checkov 3.x; flags and behaviour in the skill may not match" ;;
  esac
fi

# --- Platform key and environment overrides --------------------------------------
if [ -n "${BC_API_KEY:-}" ]; then
  echo "api key: BC_API_KEY is set (severities, platform policies; results are UPLOADED unless --skip-results-upload)"
else
  echo "api key: none -> built-in checks have severity null; gate on check IDs, not HIGH/CRITICAL"
fi
envs="$(env | grep -E '^(CKV_|BC_|CHECKOV_|PRISMA_API_URL=|LOG_LEVEL=|DOWNLOAD_EXTERNAL_MODULES=|EXTERNAL_MODULES_DIR=)' | grep -v '^CHECKOV_BIN=' || true)"
if [ -n "$envs" ]; then
  echo "env overrides (flag > env > config file):"
  # mask anything that looks like a credential
  printf '%s\n' "$envs" | sed -E 's/^((BC_API_KEY|[A-Z_]*(TOKEN|SECRET|PASSWORD|KEY))=).*/\1****/' | sed 's/^/  /'
fi

if [ ! -d "$dir" ]; then
  echo "dir: $dir is not a directory (checkov -d on it would log an ERROR and exit 0)"
  exit 0
fi
abs="$(cd "$dir" && pwd)"
echo "dir: $abs"

# --- Config files (all found are merged; later wins on conflict) ------------------
seen=""
for base in "$abs" "$PWD" "$HOME"; do
  for f in .checkov.yaml .checkov.yml; do
    p="$base/$f"
    [ -f "$p" ] || continue
    case " $seen " in *" $p "*) continue ;; esac
    seen="$seen $p"
    echo "config file: $p"
    sed 's/^/  /' "$p" | head -n 15
    if grep -Eq '^[[:space:]]*(soft-fail|no-fail-on-crash)[[:space:]]*:[[:space:]]*(true|True|yes)' "$p"; then
      echo "  WARNING: this config forces exit 0 (soft-fail / no-fail-on-crash)"
    fi
  done
done

# --- Inventory --------------------------------------------------------------------
pfind() { find "$abs" -mindepth 1 \( -name .git -o -name node_modules -o -name .terraform -o -name .venv -o -name venv \
          -o -name .external_modules -o -name .serverless -o \( -name '.?*' ! -name .github \) \) -prune \
          -o "$@" 2>/dev/null; }
count() { printf '%s' "$1" | grep -c . || true; }

tf="$(pfind -type f -name '*.tf' -print)"
jsons="$(pfind -type f -name '*.json' -size -20000k -print)"
yamls="$(pfind -type f \( -name '*.yaml' -o -name '*.yml' \) -print)"
plans="$(printf '%s\n' "$jsons" | grep . | tr '\n' '\0' | xargs -0 grep -l '"resource_changes"' 2>/dev/null || true)"
cfn="$( { printf '%s\n' "$yamls" "$jsons"; } | grep . | tr '\n' '\0' | xargs -0 grep -lE 'AWSTemplateFormatVersion|"?Type"?:[[:space:]]*"?AWS::' 2>/dev/null || true)"
k8s="$(printf '%s\n' "$yamls" | grep . | tr '\n' '\0' | xargs -0 grep -lE '^apiVersion:' 2>/dev/null | tr '\n' '\0' | xargs -0 grep -lE '^kind:' 2>/dev/null || true)"
charts="$(pfind -type f -name Chart.yaml -print)"
kusts="$(pfind -type f \( -name kustomization.yaml -o -name kustomization.yml -o -name Kustomization \) -print)"
dockerfiles="$(pfind -type f \( -name Dockerfile -o -name 'Dockerfile.*' -o -name '*.Dockerfile' \) -print)"
sls="$(pfind -type f \( -name serverless.yml -o -name serverless.yaml \) -print)"
bicep="$(pfind -type f -name '*.bicep' -print)"
arm="$(printf '%s\n' "$jsons" | grep . | tr '\n' '\0' | xargs -0 grep -l 'deploymentTemplate.json' 2>/dev/null || true)"
gha="$(pfind -type f -path '*/.github/workflows/*' \( -name '*.yml' -o -name '*.yaml' \) -print)"
glci="$(pfind -type f -name '.gitlab-ci.yml' -print)"

echo "IaC found (framework names for --framework):"
[ -n "$tf" ]          && echo "  terraform:      $(count "$tf") .tf files in $(printf '%s\n' "$tf" | xargs -n1 dirname | sort -u | grep -c .) dirs"
[ -n "$plans" ]       && echo "  terraform_plan: $(count "$plans") plan JSON: $(printf '%s\n' "$plans" | sed "s|^$abs/||" | head -n 3 | paste -sd ' ' -)"
[ -n "$cfn" ]         && echo "  cloudformation: $(count "$cfn") templates"
[ -n "$k8s" ]         && echo "  kubernetes:     $(count "$k8s") manifests (YAML with apiVersion + kind)"
[ -n "$charts" ]      && echo "  helm:           $(count "$charts") charts (Chart.yaml)"
[ -n "$kusts" ]       && echo "  kustomize:      $(count "$kusts") kustomizations"
[ -n "$dockerfiles" ] && echo "  dockerfile:     $(count "$dockerfiles") Dockerfiles"
[ -n "$sls" ]         && echo "  serverless:     $(count "$sls")"
[ -n "$bicep" ]       && echo "  bicep:          $(count "$bicep")"
[ -n "$arm" ]         && echo "  arm:            $(count "$arm")"
[ -n "$gha" ]         && echo "  github_actions: $(count "$gha") workflows"
[ -n "$glci" ]        && echo "  gitlab_ci:      $(count "$glci")"
if [ -z "$tf$plans$cfn$k8s$charts$kusts$dockerfiles$sls$bicep$arm$gha$glci" ]; then
  echo "  none recognised (checkov would report nothing and exit 0)"
fi

if [ -n "$k8s$charts$kusts" ]; then
  case "$abs" in
    */.*)
      echo "WARNING: this absolute path contains '/.': 'checkov -d $abs' scans NO Kubernetes manifests (exit 0)."
      echo "         Use a relative path (cd there; checkov -d .), -f, or CKV_IGNORE_HIDDEN_DIRECTORIES=false." ;;
  esac
fi
if [ -n "$charts" ] && ! command -v helm >/dev/null 2>&1; then
  echo "WARNING: Helm charts present but 'helm' is not on PATH: charts are NOT rendered; raw templates get scanned as plain YAML"
fi
if [ -n "$kusts" ] && ! command -v kustomize >/dev/null 2>&1; then
  echo "WARNING: kustomizations present but 'kustomize' is not on PATH: overlays are NOT built"
fi
# A module source that doesn't start with ./ or ../ is remote (registry, git, http).
if [ -n "$tf" ] && printf '%s\n' "$tf" | head -n 200 | tr '\n' '\0' | xargs -0 grep -hE '^[[:space:]]*source[[:space:]]*=[[:space:]]*"[^.]' 2>/dev/null | grep -q .; then
  echo "NOTE: remote Terraform module sources found: not scanned unless --download-external-modules true (network)"
fi

# --- Custom checks ------------------------------------------------------------------
ydefs="$(printf '%s\n' "$yamls" | grep . | tr '\n' '\0' | xargs -0 grep -lE '^definition:' 2>/dev/null | tr '\n' '\0' | xargs -0 grep -lE '^metadata:' 2>/dev/null || true)"
pychecks="$(pfind -type f -name '*.py' -print | tr '\n' '\0' | xargs -0 grep -lE 'scan_resource_conf|scan_spec_conf|scan_entity_conf|get_inspected_key' 2>/dev/null || true)"
if [ -n "$ydefs$pychecks" ]; then
  echo "custom checks (load with --external-checks-dir <dir>):"
  printf '%s\n' "$ydefs" "$pychecks" | grep . | xargs -n1 dirname | sort -u | while IFS= read -r d; do
    ny=$(printf '%s\n' "$ydefs" | grep -c "^$d/[^/]*$" || true)
    np=$(printf '%s\n' "$pychecks" | grep -c "^$d/[^/]*$" || true)
    echo "  ${d#$abs/}: $ny YAML, $np Python"
    if [ "$np" -gt 0 ] && [ ! -f "$d/__init__.py" ]; then
      echo "    WARNING: no __init__.py -> the Python checks here are silently NOT loaded"
    fi
  done
  printf '%s\n' "$ydefs" | grep . | while IFS= read -r f; do
    miss=""
    for k in id name category; do grep -Eq "^[[:space:]]+$k:" "$f" || miss="$miss $k"; done
    [ -n "$miss" ] && echo "  WARNING: ${f#$abs/} lacks metadata:$miss -> skipped with only a log warning"
    grep -Eq '^definition:[[:space:]]*$' "$f" && grep -A1 -E '^definition:' "$f" | tail -n 1 | grep -Eq '^[[:space:]]*-' \
      && echo "  WARNING: ${f#$abs/} has a list under definition: (must be one mapping)"
  done
  dups="$(printf '%s\n' "$ydefs" "$pychecks" | grep . | xargs -n1 basename | sort | uniq -d)"
  [ -n "$dups" ] && echo "  WARNING: duplicate check file names (only the first loads): $(printf '%s ' $dups)"
  ids="$( { printf '%s\n' "$ydefs" | grep . | tr '\n' '\0' | xargs -0 sed -n 's/^[[:space:]]*id:[[:space:]]*"\{0,1\}\([^"]*\)"\{0,1\}.*/\1/p' 2>/dev/null
            printf '%s\n' "$pychecks" | grep . | tr '\n' '\0' | xargs -0 sed -n 's/.*id[[:space:]]*=[[:space:]]*"\([A-Za-z0-9_]*\)".*/\1/p' 2>/dev/null; } | sort)"
  [ -n "$ids" ] && echo "  check IDs: $(printf '%s\n' "$ids" | head -n 12 | tr '\n' ' ')"
  dupids="$(printf '%s\n' "$ids" | uniq -d)"
  [ -n "$dupids" ] && echo "  WARNING: duplicate check IDs: $(printf '%s ' $dupids)"
fi

# --- Suppressions, baselines, stray outputs ----------------------------------------------
# JSON only for CloudFormation templates: old checkov reports quote skip comments in code blocks.
srcs="$(printf '%s\n' "$tf" "$yamls" "$dockerfiles" "$cfn" | grep . | sort -u || true)"
if [ -n "$srcs" ]; then
  skips="$(printf '%s\n' "$srcs" | tr '\n' '\0' | xargs -0 grep -HnE 'checkov:skip=|checkov\.io/skip[0-9]+:' 2>/dev/null || true)"
  if [ -n "$skips" ]; then
    echo "inline suppressions: $(count "$skips")"
    noreason="$(printf '%s\n' "$skips" | grep -E 'checkov:skip=[A-Za-z0-9_,]+[[:space:]]*$|checkov\.io/skip[0-9]+:[[:space:]]*[A-Za-z0-9_]+[[:space:]]*$' || true)"
    [ -n "$noreason" ] && { echo "  without a reason (reported as 'No comment provided'):"; printf '%s\n' "$noreason" | head -n 5 | sed "s|^$abs/|    |"; }
    lower="$(printf '%s\n' "$skips" | grep -E 'checkov:skip=[a-z]' || true)"
    [ -n "$lower" ] && { echo "  WARNING: lowercase IDs are ignored:"; printf '%s\n' "$lower" | head -n 3 | sed "s|^$abs/|    |"; }
  fi
fi
bl="$(find "$abs" -maxdepth 3 -name .checkov.baseline -not -path '*/node_modules/*' 2>/dev/null)"
[ -n "$bl" ] && echo "baseline: $(printf '%s\n' "$bl" | sed "s|^$abs/||" | tr '\n' ' ')(use with --baseline; hides known findings)"
stray="$( { pfind -type f \( -name results.sarif -o -name 'results_*.json' -o -name 'results_*.sarif' -o -name '*_iac.csv' \) -print
            printf '%s\n' "$jsons" | grep . | tr '\n' '\0' | xargs -0 grep -l '"check_type"' 2>/dev/null; } | sort -u)"
if [ -n "$stray" ]; then
  echo "WARNING: earlier checkov reports inside the scan tree (JSON is parsed as input -> parsing errors); move them or --skip-path:"
  printf '%s\n' "$stray" | head -n 5 | sed "s|^$abs/|  |"
fi
exit 0
