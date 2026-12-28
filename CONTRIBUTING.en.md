[English](CONTRIBUTING.en.md) | [简体中文](CONTRIBUTING.md)

# Contributing

MelismaKit is a **Native Music UI Toolkit for Apple Platforms** targeting macOS 15+, iOS 18+, and iPadOS 18+, organized into six public library products.

Issues, discussions, and pull requests are welcome in **English or Chinese**. Bug fixes, tests, documentation improvements, performance work, and refinements to layout, rendering, and motion are all appreciated. Before you begin, please review [AGENTS.md](AGENTS.md), the [API Stability and Release Policy](Documentation/en/API_STABILITY.md), and the [Code of Conduct](CODE_OF_CONDUCT.en.md).

## Scope and Products

| Product | Responsibilities |
|---|---|
| `MelismaModel` | Format-agnostic lyric value types and timing semantics |
| `MelismaKit` | Lyric timing, Core Text layout, Metal rendering, interaction, and SwiftUI / AppKit / UIKit entry points |
| `MelismaFormats` | Auto-detection, parsing, repair, cleaning, side-track merging, export, and `LyricsConverter` across 8 formats |
| `MelismaBackground` | Artwork-driven fluid backdrop and reusable `BackdropRenderPass` |
| `MelismaControls` | Morphing play/pause button, skip relay controls, and `TransportControls` |
| `MelismaStage` | Single-canvas stage sharing one Metal layer between backdrop and lyrics |

Audio playback, music libraries and metadata, lyric scraping/fetching, artwork extraction, user accounts, host app preferences, and network protocols are out of scope. `MelismaTTML` is an internal target; Demo, Probe, Bench, Parity, Playground, and `specs/` are development and verification tools. Changes to supported formats (`TTML`, `LRC`, `LRC-A2`, `YRC`, `QRC`, `LYS`, `LYL`, `LQE`) belong in `MelismaFormats`.

## Development Environment

- macOS 15+ and Xcode 16.3+ (Swift 6.1+ toolchain with an iOS 18+ Simulator)
- Apple system frameworks only; do not add third-party package dependencies

```sh
git clone https://github.com/kmgcc/melismakit.git
cd melismakit
swift package dump-package
swift build --configuration debug -Xswiftc -warnings-as-errors
swift test --configuration debug
bash script/check-architecture.sh --strict
python3 script/check_docs.py
swift build --package-path Examples/ConsumerSmoke --configuration release -Xswiftc -warnings-as-errors
```

See the [Testing Guide](Documentation/en/TESTING.md) for iOS builds, simulator tests, Probe, Bench, and performance gates. Changes touching rendering, motion, layout, parsing, or public APIs should run the corresponding checks.

## Branches, Commits, and Pull Requests

- Do not develop directly on `main`. Branch from the latest `main` using `feat/`, `fix/`, `refactor/`, `docs/`, `perf/`, `ci/`, or `chore/` prefixes; use separate Git worktrees for parallel work.
- Iterative commits on a feature branch are fine—you do not need to squash locally. Maintainers squash-merge PRs so `main` keeps one meaningful commit per logical change.
- Follow Conventional Commits for commit messages and PR titles (for example, `fix(formats): ...` or `docs: ...`). Mark breaking changes with `!` or `BREAKING CHANGE:`. Keep each PR focused on one logical task; split large cross-module changes into independent PRs.
- Check `git status`, your current branch, and remote state before pushing. Never overwrite someone else's uncommitted edits, force-push shared branches, rewrite published history, or move/delete release tags.
- Local verification and GitHub Actions CI are composable paths. Merging does not strictly require remote CI when runners are unavailable, but scope-appropriate verification must run and be recorded in the PR (Commit SHA, environment, commands, test counts/failures/skips, and uncovered boundaries). If CI is triggered, follow it to completion: real failures must be fixed and re-verified; runner capacity or infrastructure cancellations may fall back to equivalent local verification with the blocker documented rather than reported as a CI pass.
- Use the repository PR template to document public API impact, cross-platform impact, visual/performance evidence, verification results, and unverified boundaries. Attach same-input before/after screenshots or recordings for visual or behavioral changes, and same-environment before/after benchmark numbers for performance changes.
- Rebase or merge updates to resolve conflicts before merge; delete the feature branch afterward.

## Public API and Versioning

1.x targets Swift source compatibility: do not remove or rename public symbols, or change parameter labels, types, or documented defaults. Additive optional parameters with defaults, new types, and new configuration options are normally MINOR; breaking changes belong only in the next MAJOR with migration notes and examples. Full rules live in the [API Stability and Release Policy](Documentation/en/API_STABILITY.md).

Before changing any public API, check:

- macOS, iOS, iPadOS, and Swift toolchain / OS version requirements;
- default configuration values and observable behavior;
- builds and tests across all six public products;
- external compilation in `Examples/ConsumerSmoke`;
- potential impact on known adopters such as Muci and MeloX;
- synchronization across Chinese and English docs, examples, `CHANGELOG.md` / `CHANGELOG.en.md`, and public DocC comments.

Document units, defaults, threading constraints, and platform availability for every new public API. Internal targets, diagnostic counters, and Bench/Probe outputs are not part of the third-party contract.

## Testing and Verification

Local verification and CI share `script/verify.sh`, which writes a report under `.local/verify/` capturing the Commit SHA, macOS/Xcode/Swift versions, target platform, commands, test counts/failures/skips, and uncovered scope:

```sh
bash script/verify.sh macos   # Debug strict build & tests, fixtures, architecture, docs, API compat, macOS consumer
bash script/verify.sh ios     # iOS builds for all 6 products, iOS Simulator tests, iOS consumer
bash script/verify.sh release # Release strict build, benchmark gate, deterministic render probe (requires Metal)
bash script/verify.sh all     # Complete local verification
```

You can also run individual checks as needed:

```sh
swift build --configuration debug --build-tests -Xswiftc -warnings-as-errors
swift test --configuration debug
bash script/check-architecture.sh --strict
python3 script/check_docs.py
swift build --package-path Examples/ConsumerSmoke --configuration release -Xswiftc -warnings-as-errors
```

Choose local, remote, or combined verification to match the scope of your change. Formal releases, major architectural refactors, and public API changes should prioritize both environments when runners are available, and any unverified boundaries must be stated honestly.

When touching iOS/UIKit, shared layout, Metal, blur, glow, or touch paths, run the simulator suite described in the [Testing Guide](Documentation/en/TESTING.md). Attach same-environment before/after benchmark data (`script/bench_gate.py`) for performance changes, and same-input screenshots or recordings for visual changes, stating clearly whether physical-device testing was performed. Never present compilation or simulator checks as physical-device 120 Hz verification.

Never delete tests, weaken assertions, suppress warnings, or skip checks just to turn verification green.

## Documentation and Copy

- Simplified Chinese is the primary maintenance language and default GitHub entry point, while English documentation (`README.en.md`, `CHANGELOG.en.md`, `CONTRIBUTING.en.md`, `SECURITY.en.md`, `CODE_OF_CONDUCT.en.md`, `Documentation/en/*.md`, and `Examples/MelismaPlayground/README.en.md`) is maintained in parallel with equivalent technical completeness.
- Whenever you add or change a public feature, API, configuration option, or guide, update both the Chinese and English documentation, both `CHANGELOG.md` and `CHANGELOG.en.md`, and the public English DocC comments.
- Update existing topic guides before creating new files. Every public document should serve a clear, long-term audience; do not place internal plans, audit logs, or temporary verification notes under `Documentation/`.
- Document only implemented, verified capabilities. Include hardware, OS, build configuration, and measurement methodology with performance claims; state limitations explicitly rather than promising unverified speedups or "always 120 Hz".
- Keep existing README preview assets and project showcases unless an asset is broken, has licensing issues, or maintainers explicitly replace it.
- Use relative links inside Markdown files and run `python3 script/check_docs.py` (which checks links, anchors, and Chinese/English document pairing). Keep issue forms and PR templates bilingual and aligned with all six public products.
- Write clear, natural technical prose in both Chinese and English rather than literal word-for-word translation.

## License and Attribution

MelismaKit is distributed under **AGPL-3.0-only**; see [LICENSE](LICENSE). Do not change the license or remove copyright, upstream attribution, or modification notices from `LICENSE`, `NOTICE`, the READMEs, or documentation.

AMLL attribution and modification details are consolidated in [NOTICE](NOTICE), the READMEs, and documentation—do not duplicate per-file AMLL headers in source files.

When porting code from other projects, record the exact source, license, and scope of modifications in `NOTICE` or the relevant guide. Fixtures, examples, screenshots, recordings, audio, and fonts must record their origin and license; do not commit unlicensed commercial lyrics, artwork, audio, or images. Report security issues privately following [SECURITY.en.md](SECURITY.en.md).

## Releases

Maintainers execute releases from verified commits on `main` using version metadata checks (`script/check_release.py` validating both `CHANGELOG.md` and `CHANGELOG.en.md`), release candidate verification, annotated tags, and bilingual GitHub Releases. Published tags are never moved; post-release fixes ship in new versions. See the [API Stability and Release Policy](Documentation/en/API_STABILITY.md) for the complete checklist and Swift Package Index criteria.

## Documentation Entry Points

- [English README](README.en.md) / [简体中文 README](README.md)
- [Getting Started](Documentation/en/GETTING_STARTED.md) / [快速开始](Documentation/GETTING_STARTED.md)
- [Documentation Index](Documentation/en/README.md) / [文档索引](Documentation/README.md)
- [Testing Guide](Documentation/en/TESTING.md)
- [LICENSE](LICENSE) and [NOTICE](NOTICE)
