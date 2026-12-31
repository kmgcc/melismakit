[English](TESTING.md) | [简体中文](../TESTING.md)

# Testing Guide

MelismaKit verification spans macOS and iOS / iPadOS across four layers: unit tests for decoding, formatting, and core logic; cross-platform rendering and state regressions; macOS Demo / Probe / Bench CLI tools; and pixel-parity checks comparing settled-blur caching against live re-filtering. See [Performance and Benchmarks](PERFORMANCE.md) for benchmark gates and timings.

## 1. Requirements

- macOS 15 or newer
- Xcode 16.3+ (Swift 6.1+ toolchain with an iOS 18+ Simulator runtime)

```sh
git clone https://github.com/kmgcc/melismakit.git
cd melismakit
swift package dump-package
bash script/check-architecture.sh --strict
```

## 2. Verification Commands

### Unified Entry Point (Local and CI)

Local verification and GitHub Actions CI run the exact same entry point:

```sh
bash script/verify.sh macos    # Debug strict build/tests, fixtures, architecture, docs/i18n, API compat, macOS consumer
bash script/verify.sh ios      # All 6 products iOS build, iOS Simulator tests, iOS consumer build & tests
bash script/verify.sh release  # Release strict build, benchmark gate, deterministic render probe (requires Metal)
bash script/verify.sh all      # Complete local verification
```

Both modes also build the Xcode `MelismaKit-Package` scheme used by the Swift Package Index. It links the internal executables as well as the public libraries, catching failures that individual library builds miss.

Reports are written to `.local/verify/<mode>-<commit>-<timestamp>/report.md` (untracked; summarize in PR descriptions) recording Commit SHA, OS/Xcode/Swift toolchain, target platform, commands, test counts/failures/skips, uncovered scope, and artifact paths. Override with `VERIFY_LOG_DIR` or `--report PATH`.

### macOS Individual Commands (SwiftPM)

```sh
# Strict Debug / Release builds
swift build --configuration debug -Xswiftc -warnings-as-errors
swift build --configuration release -Xswiftc -warnings-as-errors

# Standalone Swift 6 consumer verification (no @testable import)
swift build --package-path Examples/ConsumerSmoke --configuration release -Xswiftc -warnings-as-errors
swift test --package-path Examples/ConsumerSmoke --configuration debug -Xswiftc -warnings-as-errors

# Unit & regression tests
swift test --configuration debug

# Public API compatibility, bilingual docs, and architecture/privacy/supply-chain checks
bash script/check_api_compatibility.sh
python3 script/check_docs.py
bash script/check-architecture.sh --strict

# Verify DocC catalogs for all six public products
for product in MelismaModel MelismaKit MelismaFormats MelismaBackground MelismaControls MelismaStage; do
  xcodebuild docbuild -scheme "$product" -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO -quiet || exit 1
done

# AppKit Demo
swift run MelismaKitDemo
swift run MelismaKitDemo --ttml /path/to/lyrics.ttml

# Deterministic render probe (frame timings, cache stats, offscreen PNG)
swift run MelismaKitProbe Sources/MelismaKitDemo/Resources/complex.ttml /tmp/probe 10 760 720 --paused

# 120-line 120 fps benchmark & synthetic fixture checksum check
swift run -c release MelismaKitBench --scale 120
swift run --quiet MelismaKitBench --verify-fixtures
```

### iOS / iPadOS Commands (`xcodebuild`)

```sh
# Build all six public products without code signing
for product in MelismaModel MelismaKit MelismaFormats MelismaBackground MelismaControls MelismaStage; do
  xcodebuild build -scheme "$product" -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -quiet SWIFT_TREAT_WARNINGS_AS_ERRORS=YES || exit 1
done
(cd Examples/ConsumerSmoke && xcodebuild build -scheme ConsumerSmoke -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO -quiet)

# Run shared iOS Simulator test scheme (replace $UDID with an available iOS 18+ iPhone simulator)
xcrun simctl list devices available
xcodebuild test -scheme MelismaKitTests -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO
(cd Examples/ConsumerSmoke && xcodebuild test -scheme ConsumerSmoke -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO -quiet)
```

## 3. Test Suite Overview

The shared Xcode scheme `MelismaKitTests` covers all seven SwiftPM test targets (Model, TTML, Formats, Kit, Background, Controls, Stage). Key suites inside `MelismaKitTests` include:

| Suite | Platforms | Coverage |
|---|---|---|
| `DecoderTests` / `DecoderRobustnessTests` | Both | TTML absolute/W3C timing, metadata, Ruby, translations, romanization, duets, background vocals, malformed XML, XXE defense, and deterministic XML mutation fuzzing |
| `RobustnessAndPerformanceTests` | Both | Input-size limits, structured cancellation, extreme timestamps, and deterministic fuzzing across all 8 formats verifying pipeline and export invariants |
| `TimelineTests` / `TimingPolicyTests` | Both | Playing/highlighted sets, scroll focus, interludes, lead-in, overlap repair, short-gap bridging, open-end fallback |
| `LyricsCueSheetTests` | Both | Parity with native preprocessing, source vs. display times, seek targets, interludes/outro, background construction |
| `LayoutTests` | Both | Font fallback, mixed-script baselines, CJK/Latin/digit/European/RTL/Emoji/combining-mark wrapping, Ruby/translation layout, reflow |
| `MotionTests` | Both | Spring trajectories, dynamic durations, emphasis envelopes, interlude sampling, exit curves |
| `BehaviorRegressionTests` | Both | Blur transitions, bidirectional cascade seeks, monotonic sweep masks, background vocals, catch-up, callbacks |
| `IncrementalInstallationTests` | Both | Layer retention and incremental layout across track switches |
| `SyntheticCorpusTests` | Both | Deterministic generator parity and multilingual layout/highlight/emphasis verification across `Fixtures/` |
| `IOSRenderingTests` | Both | Blur radius reporting, glow glyph counts, deterministic snapshots, touch interaction |
| `ShowcaseCaptureTests` | iOS | iOS showcase frame capture harness |

## 4. Synthetic Corpus and Demo Samples

- `Fixtures/` stores deterministic synthetic TTML files (word-timed, line-timed, Ruby, translations, romanization, duets, background vocals, interludes, long words, CJK + Latin + digits, European diacritics, RTL Arabic/Hebrew, Emoji ZWJ sequences, and Unicode combining characters), checksummed in `Fixtures/SHA256SUMS.txt`.
- `Sources/MelismaKitDemo/Resources/` stores visual showcase samples for Demo and Probe, separate from automated fixtures.

## 5. Probe and Pixel Parity Tools

- **`MelismaKitProbe`**: Deterministically steps a document and writes `frame.png`, `trace.json`, and `timing.json` for host-independent bug reproduction.
- **`MelismaKitParity`**: Compares Metal snapshots with `bakesSettledBlur` on vs. off (`swift run -c release MelismaKitParity transition` checks 150 frames across focus changes).

<a id="hardware"></a>
## 6. Physical Hardware Release Acceptance

CI proves only what ran on virtualized runners and simulators. **Simulators, manual 1/120 s stepping, and offscreen GPU benchmarks do not prove sustained 120 Hz on physical hardware.** Record commit SHA, device/chip, OS, refresh rate, viewport, build configuration, and raw numbers for each check:

- [ ] **Physical Mac (Release)**: Run `MelismaKitParity transition`, `MelismaKitBench --gpu --scene stage --seconds 5`, and `--present --seconds 10`. Verify standalone lyrics and `MelismaStage`, resizing, display switching, hide/reveal, hover, context menus, and scrolling.
- [ ] **Physical iPhone / iPad**: Verify at least one ProMotion device and one 60 Hz path (`CADisableMinimumFrameDurationOnPhone`, Low Power Mode off) with Instruments; verify scroll inertia, tap highlight, context menus, in-canvas Plus Lighter blending, orientation changes, and narrow-width wrapping.
- [ ] **Both platforms**: Run one pass with Reduce Motion off and one with Reduce Motion on across play, pause, variable speed, scrubbing, reverse cascade taps, empty lyrics, long words, Ruby, duets, translations, transparent snapshots, and artwork crossfades.
- [ ] **Resource lifecycle**: Repeatedly switch tracks, background/foreground, toggle fullscreen, and tear down views to confirm zero idle GPU work and bounded memory.

## 7. GitHub Actions CI

`.github/workflows/ci.yml` runs on PRs to `main`, pushes to `main`, `v*` tags, and manual `workflow_dispatch`:

- **`macOS`** (`script/verify.sh macos`): manifest, strict debug build/tests, fixtures, architecture/privacy/supply-chain checks (zero third-party deps, zero network imports, Required Reason API guard, `PrivacyInfo.xcprivacy`, `.spi.yml`, and Actions commit SHA pinning), bilingual docs/links check, API compatibility check, and macOS consumer build & tests.
- **`iOS`** (`script/verify.sh ios`): manifest, generic iOS builds for all six public products, iOS 18+ Simulator test suite, and iOS consumer build & tests.
- **`Release candidate`** (`script/verify.sh release`): runs on `v*` tags and manual dispatch; validates both `CHANGELOG.md` and `Documentation/en/CHANGELOG.md` via `script/check_release.py`, verifies Metal availability, runs Release strict build, benchmark gate, and deterministic render probe without creating or moving tags.

## 8. Principles for Writing Tests

- Keep pure logic (decoding, timing, layout, motion sampling) window-independent.
- Pass explicit `hostTime` and media timestamps instead of sleeping on wall-clock timers; test both normal motion and `reduceMotionOverride = true`.
- Drive rendering tests via `LyricsView.render(at:)` and `snapshotImage(scale:)` rather than display links.
- Use original synthetic text for new fixtures—never commit unlicensed commercial lyrics.
