#!/usr/bin/env bash
# Fail if git diff vs base exceeds 150 total insertions+deletions.
# Override: ALLOW_LARGE_CHANGE=1 when PR labeled large-change-approved.
set -euo pipefail

MAX_CHURN="${MAX_CHURN:-150}"
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || {
  echo "error: not inside a git repository" >&2
  exit 2
}
cd "$ROOT"

resolve_base() {
  local ref
  if [[ -n "${BASE_REF:-}" ]]; then
    git rev-parse --verify --quiet "$BASE_REF" >/dev/null || { echo "error: BASE_REF='$BASE_REF' not found" >&2; return 1; }
    echo "$BASE_REF"; return 0
  fi
  for ref in main master origin/main origin/master; do
    if git rev-parse --verify --quiet "$ref" >/dev/null; then
      echo "$ref"
      return 0
    fi
  done
  return 1
}

BASE="$(resolve_base)" || {
  echo "error: could not find main/master (or BASE_REF)" >&2
  exit 2
}

# shortstat against merge-base so stacked branches aren't penalized for upstream commits
MERGE_BASE="$(git merge-base HEAD "$BASE")"
STAT="$(git diff --shortstat "$MERGE_BASE"...HEAD)"

INSERTIONS=0
DELETIONS=0
if [[ "$STAT" =~ ([0-9]+)[[:space:]]+insertion ]]; then
  INSERTIONS="${BASH_REMATCH[1]}"
fi
if [[ "$STAT" =~ ([0-9]+)[[:space:]]+deletion ]]; then
  DELETIONS="${BASH_REMATCH[1]}"
fi

CHURN=$((INSERTIONS + DELETIONS))

echo "Base: $BASE (merge-base ${MERGE_BASE:0:12})"
echo "Diff: ${STAT:-0 files changed}"
echo "Churn: $CHURN (insertions + deletions); limit $MAX_CHURN"

if (( CHURN > MAX_CHURN )); then
  if [[ "${ALLOW_LARGE_CHANGE:-}" =~ ^(1|true|TRUE|yes|YES)$ ]]; then
    echo "✅ Diff size OK via large-change-approved ($CHURN > $MAX_CHURN)"; exit 0
  fi
  echo "❌ Diff too large: $CHURN > $MAX_CHURN — split or add label large-change-approved." >&2
  exit 1
fi

echo "✅ Diff size OK ($CHURN ≤ $MAX_CHURN)"
exit 0
