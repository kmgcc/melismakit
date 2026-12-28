[English](API_STABILITY.md) | [简体中文](../API_STABILITY.md)

# API Stability and Release Policy

This document defines MelismaKit's public API compatibility boundary, Semantic Versioning rules, deprecation policy, and release process. For module overviews see the [Documentation Index](README.md); for internal design see [Architecture](ARCHITECTURE.md).

## Public API Boundary

The stable public surface consists of all `public` declarations across the six `.library` products in `Package.swift`:

| Product | Stable Surface |
|---|---|
| `MelismaModel` | Format-agnostic lyric value types and timing semantics |
| `MelismaKit` | Lyric timing, layout, Metal rendering, SwiftUI/AppKit/UIKit entry points, and configuration |
| `MelismaFormats` | Format detection, parsing, repair, cleaning, merging, export, and `LyricsConverter` |
| `MelismaBackground` | Fluid artwork backdrop views, configuration, and `BackdropRenderPass` |
| `MelismaControls` | Morphing play/pause button, skip controls, and `TransportControls` |
| `MelismaStage` | Single-canvas backdrop + lyrics stage entry points and configuration |

`MelismaTTML` is an internal shared target and is not exported as a product. Demo, Probe, Bench, Parity, Playground, tests, Fixtures, and `specs/` are development and verification material, not part of the third-party contract.

Compatibility targets Swift source compatibility: upgrading an adopter project to a newer release within the same major version should compile without source changes. Binary ABI stability is not promised; exact per-pixel output, frame timings, glyph atlas page counts, and draw call counts are diagnostic telemetry rather than functional contracts. Advanced public hooks such as `render(at:)`, `onFrame`, `snapshotImage(scale:)`, and `BackdropRenderPass` still remain source-compatible.

## Versioning Rules

Releases follow [Semantic Versioning 2.0.0](https://semver.org/):

- **MAJOR**: Incompatible public API or documented default behavior changes—such as removing or renaming symbols, changing parameter labels or types, changing defaults in a way that breaks existing integrations, removing public enum cases, adding protocol requirements without defaults, dropping a platform, or raising minimum OS / Swift toolchain versions.
- **MINOR**: Backward-compatible new capabilities, types, configuration options, opt-in behavior toggles, and compatible improvements.
- **PATCH**: Backward-compatible bug fixes and security fixes that preserve public APIs and documented defaults.

Adding optional parameters with defaults, new types, or new configuration fields is typically MINOR; actual source compatibility is judged by the standalone consumer build and API digester checks. Adding cases to public enums can break exhaustive `switch` statements and is treated as MAJOR when incompatible. Changes to internal targets, private implementations, or non-public diagnostic data are not public API changes so long as observable public behavior is preserved.

For 1.x, minimum platform and toolchain requirements are fixed at macOS 15, iOS 18, iPadOS 18, and Swift 6.1+. Rendering requires Metal, controls require Core Animation, and data models and format pipelines depend only on Foundation. 120 Hz ProMotion behavior depends on hardware, OS, workload, and host configuration; simulators and CI cannot substitute for physical-device verification.

## Deprecation and Migration

Public APIs slated for removal are first marked `@available(*, deprecated, message:)` in a MINOR release with documented replacements in both guides and changelogs, then retained for at least one MINOR release before removal in the next MAJOR. Security vulnerabilities or unfixable correctness bugs may shorten this window, with the rationale documented in the release notes.

Pull requests must document their public API impact. Breaking changes require migration examples and belong exclusively in the next MAJOR—never bypass checks by deleting tests, skipping verification, or rewriting published tags.

## Compatibility Checks

Both local verification and CI compare all six public products against the latest stable tag using SwiftPM's API digester:

```sh
bash script/verify.sh macos   # Includes API compatibility checks
bash script/check_api_compatibility.sh
```

`script/verify.sh macos` and the CI `macOS` job run the exact same command and print per-product results. On tag pushes, the current stable tag is excluded so comparison runs against the previous stable tag; when no earlier stable tag exists, the check logs a skip explicitly. During next-MAJOR development, maintainers may set `API_BASELINE_REF` (locally or as a repository Actions variable) to the latest tag of the previous major version while preserving the full diff and migration notes in the PR; routine 1.x development keeps this variable unset.

## Release Process and Bilingual Release Notes

Maintainers cut releases from reviewed, verified commits on `main`:

1. Land feature and fix PRs with scope-appropriate local and/or CI verification evidence (formal releases prioritize both environments), keeping `CHANGELOG.md`, `Documentation/en/CHANGELOG.md`, Chinese and English documentation, and examples in sync.
2. **Release rehearsal**: Add the target version to **both** `CHANGELOG.md` and `Documentation/en/CHANGELOG.md` (each with a `## [x.y.z] - YYYY-MM-DD` heading and bottom compare link). Run `python3 script/check_release.py --version <version> --dry-run` locally to verify working-tree state, dual changelogs, `LICENSE`/`NOTICE`, `.spi.yml`, and all six `PrivacyInfo.xcprivacy` manifests. Then run **Actions -> CI -> Run workflow** with the candidate version (or `bash script/verify.sh all` locally). Manual dispatch runs `macOS`, `iOS`, and `Release candidate` checks without creating or moving tags.
3. **Tagging**: Once verified, create an annotated tag `vX.Y.Z` (or `vX.Y.Z-rc.N` for release candidates) on that exact commit on `main`. Signed annotated tags (`git tag -s vX.Y.Z -m "MelismaKit X.Y.Z"` using SSH or GPG) are recommended and can be verified with `python3 script/check_release.py --tag vX.Y.Z --require-main --require-signed-tag`; unsigned annotated tags (`git tag -a`) are allowed when signing keys are not yet configured, while lightweight tags are rejected. Tags are immutable and pushing them triggers full CI and `Release candidate` checks again.
4. **Publication and evidence**: Publish the GitHub Release only after the tag's verification passes (keep it as a Draft until complete). If remote CI runners fail for infrastructure reasons, record the blocker and complete equivalent local verification without fabricating CI status. Publish **bilingual GitHub Release Notes** (Simplified Chinese and English sections drawn from `CHANGELOG.md` and `Documentation/en/CHANGELOG.md`), listing public API impact, platform support, verification results, and unverified boundaries.
5. **Failure handling and follow-up fixes**: Never delete or move a pushed tag if an issue surfaces after tagging. Land the fix on `main` and cut a new RC (`vX.Y.Z-rc.2`) or patch release (`vX.Y.(Z+1)`), noting the superseding release in the release notes.

`main` is protected by pull-request rules, linear history, squash-only merges, resolved conversations, no force-pushes or deletions, and automatic branch deletion after merge (0 required approvals for single-maintainer ergonomics). Local verification and CI are composable paths: branch protection does not require remote status checks, but verification remains mandatory with recorded evidence. `v*` tags are protected against updates, moves, and deletion.

## Swift Package Index and DocC

Baseline listing requirements for [Swift Package Index](https://swiftpackageindex.com/add-a-package):

- Publicly accessible repository;
- Valid `Package.swift` at repository root;
- Swift 5.0 or newer;
- At least one Semantic Versioning tag;
- Valid JSON output from `swift package dump-package`;
- Package URL with scheme and `.git` suffix;
- Clean build on the latest Swift toolchain;
- Compliance with the Swift Package Index code of conduct.

MelismaKit meets all baseline requirements and now includes `.spi.yml` (declaring `documentation_targets` for all six public products) along with `.docc` documentation catalogs for each product (verifiable locally with `xcodebuild docbuild`). Submit with `https://github.com/kmgcc/melismakit.git` when ready.

## Related Documents

- [Contributing](../../CONTRIBUTING.md#contributing)
- [Testing Guide](TESTING.md)
- [Security Policy](../../SECURITY.md#security-policy)
- [Code of Conduct](../../CODE_OF_CONDUCT.md#code-of-conduct)
