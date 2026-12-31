"""Static checks for Apple CI and local builds. Only Python 3 and SwiftPM required."""

import argparse
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
MODULES = {
    "MelismaModel": set(),
    "MelismaTTML": {"MelismaModel"},
    "MelismaFormats": {"MelismaModel", "MelismaTTML"},
    "MelismaKit": {"MelismaModel", "MelismaTTML"},
    "MelismaBackground": set(),
    "MelismaControls": set(),
    "MelismaStage": {"MelismaKit", "MelismaBackground"},
}
PUBLIC_MODULES = [name for name in MODULES if name != "MelismaTTML"]
PURE = {"MelismaModel", "MelismaTTML", "MelismaFormats"}
UI = {"AppKit", "UIKit", "SwiftUI", "CoreText", "CoreImage", "QuartzCore", "Metal",
      "MetalKit", "MetalPerformanceShaders", "Accelerate", "NaturalLanguage"}
MEDIA = {"AVFoundation", "MediaPlayer", "MusicKit", "MotionKit"}
NETWORK = {"Network", "CFNetwork", "WebKit"}
IMPORT = re.compile(r"^\s*(?:@\w+\s+)*(?:(?:public|package|internal|private|fileprivate)\s+)?"
                    r"import\s+(?:(?:typealias|struct|class|enum|protocol|let|var|func)\s+)?(\w+)")
HOST = re.compile(r"\b(KMGCCC_[A-Z0-9_]+|currentPlayer|coverBlurProfile|coverBlurRenderLayer|"
                  r"coverBlurHideActiveMainLine|coverBlurSuppressEmphasisGlow|coverBlurGenericMode|"
                  r"coverBlurThemeColor|fullscreenAppleStyleMode|fullscreenLyricDodgeMode|LDDC)\b")
REQUIRED_REASON_API = re.compile(
    r"\b(?:systemUptime|mach_absolute_time|mach_continuous_time|UserDefaults|NSUserDefaults)\b"
)
ACTION_USES = re.compile(r"^\s*-?\s*uses:\s*([^\s#]+)")
PINNED_ACTION = re.compile(r"^[^@\s]+@[0-9a-f]{40}$")


def source_errors(phase):
    decoders = []
    for name, dependencies in MODULES.items():
        directory = ROOT / "Sources" / name
        if phase is None and not directory.is_dir():
            yield f"Missing source directory: {name}"
        forbidden = (set(MODULES) - dependencies - {name}) | NETWORK
        if name in PURE:
            forbidden |= UI | MEDIA
        if name in {"MelismaBackground", "MelismaControls"}:
            forbidden |= MEDIA
        if name == "MelismaBackground":
            # A compute pass in every frame keeps about 40 MB of driver buffers resident.
            forbidden.add("MetalPerformanceShaders")
        for src in sorted(directory.rglob("*.swift")):
            path = src.relative_to(ROOT)
            for number, line in enumerate(src.read_text(encoding="utf-8").splitlines(), 1):
                loc = f"{path}:{number}"
                stripped = line.lstrip()
                match = IMPORT.search(line)
                if match and match[1] in forbidden:
                    yield f"{loc}: forbidden dependency {match[1]}"
                if not stripped.startswith("//") and REQUIRED_REASON_API.search(line):
                    yield (
                        f"{loc}: direct Required Reason API call; avoid it or update "
                        f"PrivacyInfo.xcprivacy and review privacy policy"
                    )
                if re.search(r"struct\s+TTMLDecoder\b", line):
                    decoders.append(name)
                if re.search(r"@_exported\s+import|\bprint\s*\(", line):
                    yield f"{loc}: exported import or bare print"
                if name == "MelismaControls" and re.search(
                    r'"(plusL|plusD|destOut|sourceAtop|multiplyBlendMode)"', line
                ):
                    yield f"{loc}: private filter name"
                if (phase is None or phase >= 2) and HOST.search(line):
                    yield f"{loc}: host-specific symbol"
    if (ROOT / "Sources/MelismaTTML").is_dir() and decoders != ["MelismaTTML"]:
        yield f"Expected one TTMLDecoder in MelismaTTML, found definitions in {decoders}"


def governance_errors(phase):
    if phase is not None:
        return
    # Verify every public library module ships a valid PrivacyInfo.xcprivacy manifest.
    for name in PUBLIC_MODULES:
        manifest = ROOT / "Sources" / name / "PrivacyInfo.xcprivacy"
        if not manifest.is_file():
            yield f"Missing privacy manifest: {manifest.relative_to(ROOT)}"
            continue
        try:
            parsed = plistlib.loads(manifest.read_bytes())
        except Exception as exc:
            yield f"{manifest.relative_to(ROOT)}: invalid plist ({exc})"
            continue
        if not isinstance(parsed, dict) or parsed.get("NSPrivacyTracking") is not False:
            yield f"{manifest.relative_to(ROOT)}: expected NSPrivacyTracking = false"
        if parsed.get("NSPrivacyCollectedDataTypes") != []:
            yield f"{manifest.relative_to(ROOT)}: expected empty NSPrivacyCollectedDataTypes"

    # Verify Swift Package Index configuration exists.
    spi = ROOT / ".spi.yml"
    if not spi.is_file():
        yield "Missing .spi.yml at repository root"

    # Verify every external GitHub Action in workflows is pinned to a 40-char commit SHA.
    workflows_dir = ROOT / ".github" / "workflows"
    if workflows_dir.is_dir():
        for workflow in sorted(workflows_dir.glob("*.y*ml")):
            rel = workflow.relative_to(ROOT)
            for number, line in enumerate(workflow.read_text(encoding="utf-8").splitlines(), 1):
                match = ACTION_USES.match(line)
                if not match:
                    continue
                ref = match.group(1).strip("'\"")
                if ref.startswith("./"):
                    continue
                if not PINNED_ACTION.match(ref):
                    yield f"{rel}:{number}: GitHub Action '{ref}' must be pinned to a full 40-char commit SHA"


def package_errors(phase):
    if phase == 0:
        return
    data = json.loads(subprocess.check_output(["swift", "package", "dump-package"], cwd=ROOT))
    if data.get("dependencies"):
        yield f"Expected zero third-party package dependencies, got {data['dependencies']}"
    if any("library" not in p["type"] for p in data["products"]):
        yield "Only library products may be exported"
    if phase is not None:
        return
    products = {p["name"]: p["targets"] for p in data["products"]}
    expected = {name: [name] for name in MODULES if name != "MelismaTTML"}
    if products != expected:
        yield f"Expected products {expected}, got {products}"
    targets = {t["name"]: t for t in data["targets"]}
    for name, allowed in MODULES.items():
        if name not in targets:
            yield f"Missing target {name}"
            continue
        actual = {next(iter(d.values()))[0] for d in targets[name]["dependencies"]}
        if actual != allowed:
            yield f"{name}: expected dependencies {allowed}, got {actual}"
    tests = sorted(t["name"] for t in targets.values() if t["type"] == "test")
    if not {name + "Tests" for name in MODULES}.issubset(tests):
        yield f"Missing test target for a library module: {tests}"
    scheme = ET.parse(ROOT / ".swiftpm/xcode/xcshareddata/xcschemes/MelismaKitTests.xcscheme")
    for tag, attr, value in [("BuildActionEntry", "buildForTesting", "YES"),
                             ("TestableReference", "skipped", "NO")]:
        selected = sorted(ref.attrib["BlueprintName"] for ref in
                          scheme.findall(f".//{tag}[@{attr}='{value}']/BuildableReference"))
        if selected != tests:
            yield f"iOS scheme {tag}: expected {tests}, got {selected}"


def main():
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--strict", action="store_true", help="Check all release rules (default)")
    mode.add_argument("--phase", type=int, choices=range(6), help="Legacy staged checks")
    phase = parser.parse_args().phase
    errors = list(source_errors(phase)) + list(package_errors(phase)) + list(governance_errors(phase))
    for error in errors:
        print("FAIL:", error, file=sys.stderr)
    if not errors:
        print("Architecture gate passed.")
    return int(bool(errors))


if __name__ == "__main__":
    sys.exit(main())
