[English](README.en.md) | [简体中文](README.md)

# MelismaKit

> **Native Music UI Toolkit for Apple Platforms**
>
> Bring Apple Music–grade word-timed lyrics, artwork-driven fluid backdrops, tactile spring transport controls, and 8-format lyric processing to macOS 15+, iOS 18+, and iPadOS 18+.
>
> Built natively with Swift, Core Text, Metal, and Core Animation for up to 120 Hz ProMotion displays. Six modular products compose on demand—easy to adopt out of the box and flexible to customize.

<p align="center">
  <img src="Documentation/images/playback.gif" width="688" alt="Side-by-side animated playback preview of MelismaKit showing word-level sweep, duet alignment, translations, fluid backdrop, and depth-of-field blur">
</p>

## Highlights

### Native Word-Timed Lyrics Rendering

Laid out with Core Text and rendered through a single Metal pipeline capable of up to 120 Hz ProMotion refresh rates. Glyphs are cached in a lightweight texture atlas, word sweep and edge fades are evaluated analytically in the shader, and emphasis glow and out-of-focus depth-of-field blur are computed per row for crisp visuals and low power draw.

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

A Metal fluid-mesh and downsampled Gaussian blur pipeline that extracts rich palettes from album artwork to render silk-like animated gradients.

- Smoothly crossfades between covers with perceptual tone and contrast controls so foreground lyrics remain legible over bright artwork.
- Responds to 4-band real-time audio energy and automatically pauses its render loop once idle transitions settle to save battery.

<p align="center">
  <img src="Documentation/images/backdrop-preview.png" width="688" alt="Three live Metal MelismaBackground fluid silk renders generated from distinct artwork palettes">
</p>

### Spring-Animated Transport Controls

Includes a morphing play/pause button, three-arrow vector relay skip buttons, and a three-button transport bar tailored for both desktop and touch devices.

- Spring choreography and vector morphing execute directly on the Core Animation render server, staying responsive under rapid taps.
- Ships with platform-adaptive hit targets for macOS and iOS/iPadOS, multiple blend modes, configurable haptics, and Reduce Motion support.

<p align="center">
  <img src="Documentation/images/controls.gif" width="680" alt="Animated demonstration of MelismaControls play/pause morphing and three-arrow skip relay">
</p>

### Multi-Format Lyric Pipeline & Single-Canvas Stage

- **Format Parsing & Conversion**: Pure Foundation implementation suitable for apps, extensions, and CLI tools. Supports auto-detection, timing/structure repair, credit cleaning, side-track merging, and diagnostic export across 8 formats (`TTML`, `LRC`, `LRC-A2`, `YRC`, `QRC`, `LYS`, `LYL`, and `LQE`).
- **Single-Canvas Stage**: Composites the fluid backdrop and word-timed lyrics into a single Metal layer and command stream, avoiding extra surface overhead while supporting half-rate backdrop rendering.

## Documentation & Examples

For installation instructions, module selection, and integration code examples, see the documentation directory:

| Document | Coverage |
|---|---|
| [Getting Started (EN)](Documentation/GETTING_STARTED.en.md) / [快速开始 (ZH)](Documentation/GETTING_STARTED.md) | Requirements, SPM / Xcode installation, module selection, and minimal examples |
| [Documentation Index (ZH)](Documentation/README.md) | Full catalog of public guides and references |
| [LYRICS.md](Documentation/LYRICS.md) | Lyric views, interaction, outro state, and cue sheets for custom UIs (unreleased) |
| [CONFIGURATION.md](Documentation/CONFIGURATION.md) | Typography, palette, motion, effects, and platform defaults |
| [BACKGROUND.md](Documentation/BACKGROUND.md) | Artwork backdrop views, color grading, and audio energy reactivity |
| [CONTROLS.md](Documentation/CONTROLS.md) | Transport buttons, metrics, blend modes, and motion tuning |
| [FORMATS.md](Documentation/FORMATS.md) | 8-format parser, repair/clean pipeline, side-track merge, and export |
| [MODEL.md](Documentation/MODEL.md) | Format-agnostic lyric data structures and timing semantics |
| [STAGE.md](Documentation/STAGE.md) | Single-canvas backdrop + lyrics stage and frame stride |
| [PLAYBACK_INTEGRATION.md](Documentation/PLAYBACK_INTEGRATION.md) | Clock synchronization, playback rate, seek transitions, and audio metering |
| [ARCHITECTURE.md](Documentation/ARCHITECTURE.md) | Decoding, layout, Metal pipeline, glyph atlas, and caching design |
| [PERFORMANCE.md](Documentation/PERFORMANCE.md) | Frame budgets, benchmark methodology, and local regression checks |
| [TESTING.md](Documentation/TESTING.md) | Unit tests, deterministic render probes, and parity verification |
| [CHANGELOG.md](CHANGELOG.md) | Release history and notable changes |

- **Interactive Playground**: Open `MelismaPlayground.xcodeproj` under [Examples/MelismaPlayground](Examples/MelismaPlayground/README.md) to preview all modules live on macOS, iOS, and iPadOS and tune settings interactively.

## Projects Using MelismaKit

- **[Muci](https://player.kmgccc.cn)** ([GitHub](https://github.com/kmgcc/Muci)): Native local music player for macOS powered by MelismaKit for word-timed lyrics, fluid cover backdrops, and transport controls.
- **[MeloX](https://melox.luoxe.cn)** ([GitHub](https://github.com/youshen2/MeloX)): Native third-party NetEase Cloud Music client for iOS and macOS using MelismaKit for word-timed lyrics rendering.

If your app ships with MelismaKit, feel free to open a pull request or issue with your project name, link, and usage notes.

## Related Projects

- **[apple-like-waves](https://github.com/kmgcc/apple-like-waves)**: Audio spectrum visualizer inspired by Apple's system animations, available for Swift and the web, designed to complement music player interfaces alongside MelismaKit.

## Acknowledgments and License

MelismaKit's lyric layout, motion curves, and format rules draw inspiration from [AMLL (Apple Music-like Lyrics)](https://github.com/amll-dev/applemusic-like-lyrics) and are reimplemented and extended natively for Apple platforms using Swift, Metal, Core Text, and Core Animation. Thanks to [@Steve-xmh](https://github.com/Steve-xmh) and the AMLL contributors.

Distributed under the **GNU Affero General Public License v3.0 (AGPL-3.0-only)**. See [LICENSE](LICENSE) for full terms and [NOTICE](NOTICE) for copyright attribution and third-party notices.
