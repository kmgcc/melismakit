#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODE="strict"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --strict) MODE="strict"; shift ;;
        --phase) MODE="phase-${2:-all}"; shift 2 ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
done

FAILURES=0

fail() {
    echo "FAIL: $1" >&2
    FAILURES=$((FAILURES + 1))
}

pass() {
    echo "PASS: $1"
}

check_no_matches() {
    local label="$1"
    local pattern="$2"
    shift 2
    local existing=()
    for p in "$@"; do
        [[ -e "$p" ]] && existing+=("$p")
    done
    if [[ ${#existing[@]} -eq 0 ]]; then
        return 0
    fi
    if rg -n "$pattern" "${existing[@]}" >/tmp/melisma_arch_hit.txt 2>/dev/null; then
        fail "$label"
        head -n 20 /tmp/melisma_arch_hit.txt >&2
    else
        pass "$label"
    fi
}

LIB_DIRS=(
    "$ROOT/Sources/MelismaModel"
    "$ROOT/Sources/MelismaTTML"
    "$ROOT/Sources/MelismaKit"
    "$ROOT/Sources/MelismaFormats"
    "$ROOT/Sources/MelismaBackground"
    "$ROOT/Sources/MelismaControls"
)

echo "=== MelismaKit 1.0 Static Architecture Gate ($MODE) ==="

# 1. Zero @_exported import across all library targets
check_no_matches "Zero @_exported import in library targets" '@_exported\s+import' "${LIB_DIRS[@]}"

# 2. Pure Foundation boundary for MelismaModel, MelismaTTML, MelismaFormats
for mod in MelismaModel MelismaTTML MelismaFormats; do
    if [[ -d "$ROOT/Sources/$mod" ]]; then
        check_no_matches "$mod pure Foundation (no UI/rendering imports)" \
            '^\s*(public\s+)?import\s+(AppKit|UIKit|SwiftUI|CoreText|CoreImage|QuartzCore|Metal|MetalKit|MetalPerformanceShaders|Accelerate|NaturalLanguage|AVFoundation|MediaPlayer|MusicKit)\b' \
            "$ROOT/Sources/$mod"
    fi
done

# 3. Single TTMLDecoder definition (only in Sources/MelismaTTML)
if [[ -d "$ROOT/Sources/MelismaTTML" ]]; then
    DECODER_FILES="$(rg -l 'struct\s+TTMLDecoder\b' "${LIB_DIRS[@]}" 2>/dev/null || true)"
    COUNT="$(echo "$DECODER_FILES" | sed '/^$/d' | wc -l | tr -d ' ')"
    if [[ "$COUNT" != "1" ]] || [[ "$DECODER_FILES" != *"/Sources/MelismaTTML/"* ]]; then
        fail "Single TTMLDecoder definition in Sources/MelismaTTML (found $COUNT: $DECODER_FILES)"
    else
        pass "Single TTMLDecoder definition in Sources/MelismaTTML"
    fi
fi

# 4. Zero cross-module / audio / third-party imports in MelismaBackground & MelismaControls
if [[ -d "$ROOT/Sources/MelismaBackground" ]]; then
    check_no_matches "MelismaBackground independence" \
        '^\s*(public\s+)?import\s+(MelismaKit|MelismaModel|MelismaTTML|MelismaFormats|MelismaControls|AVFoundation|MediaPlayer|MusicKit|MotionKit)\b' \
        "$ROOT/Sources/MelismaBackground"
fi

if [[ -d "$ROOT/Sources/MelismaControls" ]]; then
    check_no_matches "MelismaControls independence" \
        '^\s*(public\s+)?import\s+(MelismaKit|MelismaModel|MelismaTTML|MelismaFormats|MelismaBackground|AVFoundation|MediaPlayer|MusicKit|MotionKit)\b' \
        "$ROOT/Sources/MelismaControls"
    check_no_matches "MelismaControls zero private CAFilter strings" \
        '"(plusL|plusD|destOut|sourceAtop|multiplyBlendMode)"' \
        "$ROOT/Sources/MelismaControls"
fi

# 5. Zero bare print( in library targets
check_no_matches "Zero bare print() in library targets" '\bprint\s*\(' "${LIB_DIRS[@]}"

# 6. Host-leak symbols (strict or phase >= 2)
if [[ "$MODE" == "strict" || "$MODE" == "phase-2" || "$MODE" == "phase-3" || "$MODE" == "phase-5" ]]; then
    check_no_matches "Zero host-specific symbols in library targets" \
        '\b(KMGCCC_[A-Z0-9_]+|currentPlayer|coverBlurProfile|coverBlurRenderLayer|coverBlurHideActiveMainLine|coverBlurSuppressEmphasisGlow|coverBlurGenericMode|coverBlurThemeColor|fullscreenAppleStyleMode|fullscreenLyricDodgeMode|LDDC)\b' \
        "${LIB_DIRS[@]}"
fi

# 7. Package.swift public products check (strict or phase >= 1)
if [[ "$MODE" == "strict" || "$MODE" == "phase-1" || "$MODE" == "phase-2" || "$MODE" == "phase-3" || "$MODE" == "phase-5" ]]; then
    if python3 - "$ROOT" "$MODE" <<'PY'
import json, subprocess, sys
root, mode = sys.argv[1], sys.argv[2]
out = subprocess.check_output(["swift", "package", "dump-package"], cwd=root, text=True)
data = json.loads(out)
products = [(p["name"], list(p["type"].keys())[0]) for p in data["products"]]
execs = [name for name, kind in products if kind == "executable"]
if execs:
    print(f"FAIL: Executable products exposed publicly: {execs}", file=sys.stderr)
    sys.exit(1)
libs = sorted(name for name, kind in products if kind == "library")
if mode == "strict":
    expected = sorted(["MelismaModel", "MelismaKit", "MelismaFormats", "MelismaBackground", "MelismaControls", "MelismaStage"])
    if libs != expected:
        print(f"FAIL: Expected public library products {expected}, got {libs}", file=sys.stderr)
        sys.exit(1)
print(f"PASS: Package products clean ({libs})")
PY
    then
        :
    else
        FAILURES=$((FAILURES + 1))
    fi
fi

rm -f /tmp/melisma_arch_hit.txt
if [[ "$FAILURES" -gt 0 ]]; then
    echo "Architecture gate FAILED with $FAILURES issue(s)." >&2
    exit 1
fi
echo "Architecture gate PASSED."
