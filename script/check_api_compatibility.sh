#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

current_tag=""
if [[ "${GITHUB_REF:-}" == refs/tags/* ]]; then
  current_tag="${GITHUB_REF#refs/tags/}"
fi

baseline="${API_BASELINE_REF:-}"
if [[ -z "$baseline" ]]; then
  baseline="$(git tag --list 'v*' --sort=-version:refname | grep -Ev -- '-' | grep -Fvx -- "${current_tag}" | head -n 1 || true)"
fi

if [[ -z "$baseline" ]]; then
  echo "No previous stable v* tag found; skipping public API comparison."
  exit 0
fi

echo "Comparing public API against ${baseline}."
swift package diagnose-api-breaking-changes "${baseline}"
