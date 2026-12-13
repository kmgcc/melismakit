#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
exec python3 script/check_architecture.py "$@"
