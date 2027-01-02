**Language / 语言:** **English** | [简体中文](README.md)

[![CI](https://img.shields.io/github/actions/workflow/status/kmgcc/melismakit/ci.yml?branch=main&style=flat-square)](https://github.com/kmgcc/melismakit/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/kmgcc/melismakit?display_name=tag&sort=semver&style=flat-square)](https://github.com/kmgcc/melismakit/releases)
[![License](https://img.shields.io/badge/license-AGPL--3.0--only-blue?style=flat-square)](LICENSE)
[![Platforms](https://img.shields.io/badge/platforms-macOS%2015%2B%20%7C%20iOS%2018%2B-blue?style=flat-square)](#platform-support-and-api-stability)

<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Documentation/images/brand/melismakit-wordmark-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="Documentation/images/brand/melismakit-wordmark-light.png">
    <img src="Documentation/images/brand/melismakit-wordmark-light.png" width="380" alt="MelismaKit">
  </picture>
</h1>

> **Native Music UI Toolkit for Apple Platforms**
>
> Native Swift UI components for macOS 15+, iOS 18+, and iPadOS 18+: word-timed lyrics rendering, artwork-driven fluid gradient backdrops, spring-animated transport controls, and multi-format lyric parsing and conversion.
>
> Built with Swift, Core Text, Metal, and Core Animation. Renders at the display refresh rate (up to 120 Hz on supported ProMotion devices). Six public products link independently, with zero third-party package dependencies and no network requests.

<p align="center">
  <img src="Documentation/images/playback.gif" width="688" alt="Side-by-side animated playback preview of MelismaKit showing word-level sweep, duet alignment, translations, fluid backdrop, and depth-of-field blur">
</p>

MelismaKit is still in its early stages. Through steady maintenance and iteration, we aim to grow it into a reliable, approachable native music UI toolkit for Apple platforms. Plenty of rough edges remain—feedback, bug reports, real-world integration stories, and pull requests are all welcome. Thank you to everyone following the project and helping it improve.

## Highlights

### Native Word-Timed Lyrics Rendering

Laid out with Core Text and rendered through a single Metal pipeline at the display refresh rate, up to 120 Hz on supported ProMotion devices. Glyphs are cached in a single-channel texture atlas, word sweep and edge fades are evaluated analytically in the shader, and emphasis glow and out-of-focus depth-of-field blur are computed per row.

- Supports smooth word-by-word sweep and discrete highlighting, long-syllable emphasis float and glow, independent background vocals, and three-dot interlude indicators.
- Supports duet split alignment, multi-language translations, Japanese Ruby annotations, word-aligned romanization, RTL scripts, and separate Latin/CJK fonts and weights.
- Provides SwiftUI declarative and controller-driven entry points alongside native AppKit / UIKit views with platform-native scrolling.

| | |
| :---: | :---: |
| <img src="Documentation/images/word-highlight.png" width="440" alt="Word sweep highlight and duet alignment"> | <img src="Documentation/images/ruby.png" width="440" alt="Japanese Ruby annotations and romanization above primary text"> |
| Word-level sweep and duet alignment | Japanese Ruby, translation, and romanization |
| <img src="Documentation/images/interlude-dots.png" width="440" alt="Three-dot interlude breathing indicator"> | <img src="Documentation/images/glow.png" width="440" alt="Long-syllable emphasis float and glow"> |
| Interlude three-dot breathing indicator | Long-syllable emphasis float, glow, and background vocals |

### Fluid Artwork Backdrop

A Metal fluid-mesh and downsampled Gaussian blur pipeline that extracts palettes from album artwork to render flowing gradient backdrops.

- Crossfades between covers with perceptual tone and contrast controls to help foreground lyrics remain legible over bright artwork.
- Responds to 4-band real-time audio energy and stops its render loop once paused transitions settle.

<p align="center">
  <img src="Documentation/images/backdrop-preview.png" width="688" alt="Three live Metal MelismaBackground fluid silk renders generated from distinct artwork palettes">
</p>

### Spring-Animated Transport Controls

Includes a morphing play/pause button, three-arrow vector relay skip buttons, and a three-button transport bar with platform-specific sizing for macOS and iOS/iPadOS.

- Spring choreography and vector morphing execute on the Core Animation render server.
- Supports multiple blend modes, configurable haptics, and Reduce Motion.

<p align="center">
  <img src="Documentation/images/controls.gif" width="680" alt="Animated demonstration of MelismaControls play/pause morphing and three-arrow skip relay">
</p>

### Multi-Format Lyric Pipeline & Single-Canvas Stage

- **Format Parsing & Conversion**: Pure Foundation implementation suitable for apps, extensions, and CLI tools. Use `LyricsImporter` for the wider input set. Supports auto-detection, timing/structure repair, credit cleaning, side-track merging, and diagnostic export for TTML, LRC, LRC-A2, YRC, QRC, LYS, LYL, LQE, plain-text KRC, SRT and WebVTT. Select the SPL profile explicitly for Salt Player lyrics.
- **Single-Canvas Stage**: Composites the fluid backdrop and word-timed lyrics into a single Metal layer and command stream, with a configurable backdrop frame stride (default: redraw every second frame).

## Six Public Products

| Product | Contents |
|---|---|
| `MelismaKit` | Lyric timing, Core Text layout, Metal rendering, and SwiftUI / AppKit / UIKit entry points |
| `MelismaModel` | Format-agnostic lyric value model, timing semantics, and metadata |
| `MelismaFormats` | Detection, parsing, repair, cleaning, merging, export, and one-step conversion for 12 input formats |
| `MelismaBackground` | Artwork-driven fluid backdrop and reusable `BackdropRenderPass` |
| `MelismaControls` | Morphing play/pause and skip controls plus `TransportControls` |
| `MelismaStage` | Single-canvas stage sharing one `CAMetalLayer` between backdrop and lyrics |

Link only the products your target needs. See [Getting Started](Documentation/en/GETTING_STARTED.md) for dependencies and minimal integration examples.

## Installation

Swift Package Manager (macOS 15+, iOS 18+ / iPadOS 18+, Swift 6.1+ toolchain):

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0")
]
```

Add `.product(name: "MelismaKit", package: "melismakit")` and any other required products to your target. Full installation, product selection, and integration code are in [Getting Started](Documentation/en/GETTING_STARTED.md) / [快速开始 (ZH)](Documentation/GETTING_STARTED.md).

## Platform Support and API Stability

| Area | Details |
|---|---|
| Platforms | macOS 15+, iOS 18+, iPadOS 18+ |
| Toolchain | Swift 6.1+ (Xcode 16.3+) |
| System frameworks | Metal for lyrics and backdrop; Core Animation for controls; Foundation only for models and format parsing |
| Third-party dependencies | None (Apple system frameworks only) |
| Privacy & permissions | No network requests, no telemetry, no system permissions; all six public modules bundle `PrivacyInfo.xcprivacy` |
| API compatibility | 1.x targets Swift source compatibility under SemVer; breaking changes wait for the next major release and published tags never move |

### Current Status and Known Limitations

- **Metal requirement**: Lyrics and backdrop views do not have a CPU rendering fallback; they remain blank in headless or non-Metal VMs. For pure parsing, link `MelismaFormats` or `MelismaModel` alone.
- **Display-space blending hardware**: Reading live backdrop pixels inside `MelismaStage` (for `Plus Lighter` and adaptive glow) requires Apple GPU family 7 (A14 / M1 or newer); simulators and older GPUs fall back to an approximation.
- **Resizing `lyricsFrame` while scrolling on iOS**: Changing `MelismaStage`'s `lyricsFrame` width or height during an active iOS drag or momentum scroll interrupts the scroll in 1.2.x; keep `lyricsFrame` steady while toolbars collapse or expand.
- **Verification and cadence**: Actual refresh rates depend on device, OS, and workload; CI and simulators cannot replace physical-device 120 Hz checks. MelismaKit is currently maintained by an independent maintainer—see the [Roadmap](Documentation/en/ROADMAP.md) for current priorities and [API Stability and Release Policy](Documentation/en/API_STABILITY.md) for versioning and release rules.

## Documentation & Examples

Installation, module guides, references, and complete integration examples are available in both English and Simplified Chinese:

| Document | Coverage |
|---|---|
| [Getting Started](Documentation/en/GETTING_STARTED.md) / [快速开始 (ZH)](Documentation/GETTING_STARTED.md) | Requirements, SPM / Xcode installation, module selection, and minimal examples |
| [Documentation Index](Documentation/en/README.md) / [文档总览 (ZH)](Documentation/README.md) | Full catalog of public guides and references |
| [Lyrics Guide](Documentation/en/LYRICS.md) | Lyric views, interaction, outro state, and view-independent cue sheets |
| [Configuration Reference](Documentation/en/CONFIGURATION.md) | Typography, palette, motion, effects, and platform defaults |
| [Background Guide](Documentation/en/BACKGROUND.md) | Artwork backdrop views, color grading, and audio energy reactivity |
| [Controls Guide](Documentation/en/CONTROLS.md) | Transport buttons, metrics, blend modes, and motion tuning |
| [Formats Guide](Documentation/en/FORMATS.md) | multi-format parser, repair/clean pipeline, side-track merge, and export |
| [Data Model Reference](Documentation/en/MODEL.md) | Format-agnostic lyric data structures and timing semantics |
| [Stage Guide](Documentation/en/STAGE.md) | Single-canvas backdrop + lyrics stage and frame stride |
| [Playback Integration](Documentation/en/PLAYBACK_INTEGRATION.md) | Clock synchronization, playback rate, seek transitions, and audio metering |
| [Architecture](Documentation/en/ARCHITECTURE.md) | Decoding, layout, Metal pipeline, glyph atlas, and caching design |
| [Performance & Benchmarks](Documentation/en/PERFORMANCE.md) | Frame budgets, benchmark methodology, and local regression checks |
| [Testing Guide](Documentation/en/TESTING.md) | Unit tests, deterministic render probes, and parity verification |
| [Changelog](Documentation/en/CHANGELOG.md) / [变更记录 (ZH)](CHANGELOG.md) | Release history and notable changes |
| [Contributing](CONTRIBUTING.md#contributing) | Development setup, branches and PRs, testing, docs, and licensing (bilingual, English & Chinese welcome) |
| [Security Policy](SECURITY.md#security-policy) | Supported versions and private vulnerability reporting (bilingual) |
| [Code of Conduct](CODE_OF_CONDUCT.md#code-of-conduct) | Community expectations and reporting (bilingual) |
| [API Stability & Release Policy](Documentation/en/API_STABILITY.md) | Public API boundary, SemVer, deprecation, release steps, and SPI requirements |
| [Roadmap](Documentation/en/ROADMAP.md) / [公开路线图 (ZH)](Documentation/ROADMAP.md) | Current priorities, mid-term exploration, and explicit non-goals (no unconfirmed release dates) |

- **Interactive Playground**: Open `MelismaPlayground.xcodeproj` under [Examples/MelismaPlayground](Examples/MelismaPlayground/README.en.md) ([简体中文](Examples/MelismaPlayground/README.md)) to preview all modules live on macOS, iOS, and iPadOS and tune settings interactively. The UI is localized in English and Simplified Chinese and follows the system language by default.

## Projects Using MelismaKit

- **[Muci](https://player.kmgccc.cn)** ([GitHub](https://github.com/kmgcc/Muci)): Native local music player for macOS powered by MelismaKit for word-timed lyrics, fluid cover backdrops, and transport controls.
- **[MeloX](https://melox.luoxe.cn)** ([GitHub](https://github.com/youshen2/MeloX)): Native third-party NetEase Cloud Music client for iOS and macOS using MelismaKit for word-timed lyrics rendering.
- **[Melody](https://github.com/ili098/Melody)**: Third-party NetEase Cloud Music player for iOS based on Kumone, using MelismaKit for word-timed lyrics and transport controls.
- **[EchoNest](https://github.com/lauranthao/EchoNest)**: iOS music player supporting local and remote music libraries.
- **[Cyanic](https://github.com/AuqarX/Cyanic)**: Multiplatform music player using MelismaKit on iOS.
- **[LyricKt](https://github.com/Zennmn/LyricKt)**: Native Android lyrics component written in Kotlin, adapting selected lyric animations from MelismaKit.

If your app ships with MelismaKit, feel free to open a pull request or issue with your project name, link, and integration notes—real-world feedback also helps prioritize fixes and edge cases.

## Related Projects

- **[apple-like-waves](https://github.com/kmgcc/apple-like-waves)**: Audio spectrum visualizer inspired by Apple's system animations, available for Swift and the web, designed to complement music player interfaces alongside MelismaKit.
- **[AMLL TTML Database](https://github.com/amll-dev/amll-ttml-db)**: A community-maintained database of word-timed lyrics. Explore lyrics and contribute through [AMLL Hub](https://hub.amll.dev/) to help grow the word-timed lyrics ecosystem.

## Acknowledgments and License

MelismaKit's lyric layout, motion curves, and format rules draw inspiration from [AMLL (Apple Music-like Lyrics)](https://github.com/amll-dev/applemusic-like-lyrics) and are reimplemented and extended natively for Apple platforms using Swift, Metal, Core Text, and Core Animation. Thanks to [@Steve-xmh](https://github.com/Steve-xmh) and the AMLL contributors.

Distributed under the **GNU Affero General Public License v3.0 (AGPL-3.0-only)**. See [LICENSE](LICENSE) for full terms and [NOTICE](NOTICE) for copyright attribution and third-party notices.
