[English](README.md) | [简体中文](../README.md)

# MelismaKit Documentation Index

This index catalogs all public documentation for MelismaKit 1.x, organized by getting started, module guides, playback integration, and engineering references. Supported platforms are macOS 15+, iOS 18+, and iPadOS 18+ (Swift 6.1+ toolchain). Simplified Chinese is the primary maintenance language ([中文文档索引](../README.md)); English guides are maintained in parallel with equivalent coverage.

## Getting Started

| Document | Contents |
|---|---|
| [Project Home (README)](../../README.en.md) / [简体中文](../../README.md) | Toolkit overview, visual previews, product catalog, and minimal examples |
| [Getting Started](GETTING_STARTED.md) / [快速开始](../GETTING_STARTED.md) | SwiftPM & Xcode installation, choosing products by use case, first SwiftUI integrations, and troubleshooting |

## Module Guides

| Product | Document | Contents |
|---|---|---|
| `MelismaKit` | [Lyrics Guide](LYRICS.md) | `LyricsPlayer`, `LyricsView`, `LyricsController`, interaction callbacks, context menus, outro visibility, and `LyricsCueSheet` |
| `MelismaKit` | [Configuration Reference](CONFIGURATION.md) | Every `LyricsConfiguration` option across all 8 groups, macOS/iOS defaults, and common presets |
| `MelismaBackground` | [Background Guide](BACKGROUND.md) | `MelismaBackdropView`, `FluidBackdropView`, color grading, crossfades, and audio energy reactivity |
| `MelismaControls` | [Controls Guide](CONTROLS.md) | `TransportControls`, `PlayPauseButton`, `SkipButton`, metrics, blend modes, and haptic feedback |
| `MelismaFormats` | [Formats Guide](FORMATS.md) | 8-format parser, 8-stage pipeline, repair & cleaning options, side-track merging, and lossy export diagnostics |
| `MelismaModel` | [Data Model Reference](MODEL.md) | `LyricsDocument`, `LyricGroup`, `LyricLine`, `LyricWord`, `LyricRange` semantics, and metadata keys |
| `MelismaStage` | [Stage Guide](STAGE.md) | `MelismaStage`, `MelismaStageView`, backdrop frame stride, `lyricsFrame`, [Plus Lighter on iOS](STAGE.md#plus-lighter-looks-unchanged-on-ios), and GPU resource release |

## Integration & Examples

| Document / Project | Contents |
|---|---|
| [Playback Integration](PLAYBACK_INTEGRATION.md) | Clock extrapolation and synchronization, playback rate, seek choreography, multi-surface controllers, and audio metering |
| [MelismaPlayground App](../../Examples/MelismaPlayground/README.en.md) / [简体中文](../../Examples/MelismaPlayground/README.md) | Five-page macOS / iOS / iPadOS interactive tuning app, Now Playing demo, EN/ZH localization, and Performance HUD |
| [ConsumerSmoke Contract Package](../../Examples/ConsumerSmoke) | Standalone external Swift 6 package verifying all six public products and `LyricsCueSheet` APIs |

## Architecture, Performance & Testing

| Document | Contents |
|---|---|
| [Architecture](ARCHITECTURE.md) | Decoding, timeline, Core Text layout, Metal rendering pipeline, glyph atlas, and blur caching |
| [Performance & Benchmarks](PERFORMANCE.md) | Offscreen GPU & presentation timings, benchmark CLI, and local regression verification |
| [Testing Guide](TESTING.md) | Unified macOS/iOS verification entry point, unit tests, deterministic render probes, benchmarks, and parity checks |
| [API Stability & Release Policy](API_STABILITY.md) | Public API boundary, SemVer, deprecation lifecycle, bilingual release process, and Swift Package Index criteria |
| [Roadmap](ROADMAP.md) / [公开路线图](../ROADMAP.md) | Current priorities, mid-term explorations, and explicit non-goals (no unconfirmed release dates) |
| [Contributing](../../CONTRIBUTING.md#contributing) | Development setup, first-time contributor guide, code review checklist, verification gates, branching & commits, bilingual docs, and licensing |

## Releases & Licensing

| Document | Contents |
|---|---|
| [Changelog](CHANGELOG.md) / [变更记录](../../CHANGELOG.md) | Release history, new features, fixes, and behavioral changes |
| [License (LICENSE)](../../LICENSE) | Full GNU Affero General Public License v3.0 terms |
| [Attribution & Notices (NOTICE)](../../NOTICE) | AMLL upstream provenance, modifications, and third-party notices |
| [Security Policy](../../SECURITY.md#security-policy) | Supported versions, private vulnerability reporting, and scope |
| [Code of Conduct](../../CODE_OF_CONDUCT.md#code-of-conduct) | Community expectations and private reporting channel |
