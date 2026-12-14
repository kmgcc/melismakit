#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

baseline="${API_BASELINE_REF:-}"
if [[ -z "$baseline" ]]; then
  baseline="$(git tag --list 'v*' --sort=-version:refname | grep -Ev -- '-' | head -n 1 || true)"
fi

if [[ -z "$baseline" ]]; then
  echo "No stable v* tag found for API comparison." >&2
  exit 1
fi

echo "Comparing public API against ${baseline}."
swift package diagnose-api-breaking-changes "${baseline}"
