[English](ROADMAP.md) | [简体中文](../ROADMAP.md)

# Roadmap

MelismaKit is still in its early 1.x evolution. This page outlines current maintenance priorities, mid-term explorations, and explicit non-goals so adopters can judge whether the toolkit fits their needs.

None of the items below carry committed release dates; priorities adjust based on real-world integration feedback, Apple platform updates, and maintainer availability. For shipped changes, see the [Changelog](CHANGELOG.md).

## Current Focus (Source-Compatible 1.x)

- **Cross-platform polish & accessibility**: Refine Low Power Mode and Reduce Motion behavior, and continue tightening iOS / iPadOS and macOS typography weights, narrow-width wrapping, and scroll-interaction edge cases.
- **Lyric format robustness**: Expand test coverage and handling for real-world edge cases across `TTML`, `LRC`, `LRC-A2`, `YRC`, `QRC`, `LYS`, `LYL`, and `LQE`—including malformed timestamps, background-vocal inference, bilingual folding, and lossy export diagnostics.
- **Documentation & distribution**: Keep DocC catalogs for all six public modules current, advance Swift Package Index listing, and maintain parallel Simplified Chinese and English guides alongside `MelismaPlayground`.
- **Verification depth**: Broaden deterministic parser fuzzing, multilingual layout regression suites, and reproducible before/after visual and benchmark workflows.

## Mid-Term Explorations (Unscheduled)

- **Complex scripts & readability**: Further refine RTL alignment, mixed-script baselines, long-word wrapping, and legibility over high-key artwork.
- **Broader physical-device data**: Collect additional power, memory, and frame-pacing reference measurements across a wider range of macOS, iPhone, and iPad hardware (60 Hz and 120 Hz ProMotion).
- **Hosted online documentation**: Evaluate hosting searchable documentation via Swift Package Index DocC and/or GitHub Pages as adoption grows.
- **Next-major notes**: Collect ergonomic pain points and potential cleanups without breaking 1.x source compatibility, deferring breaking changes until a dedicated major release is genuinely warranted.

## Explicit Non-Goals

These responsibilities belong to the host application and are outside MelismaKit's scope:

- Audio decoding, playback engines, DSP/EQ, and audio session management;
- Music library indexing, audio metadata tagging, and artwork extraction;
- Online lyric search, scraping, or third-party streaming protocols;
- User accounts, cloud sync, networking, and host preference persistence.

## Sharing Feedback

If you run into a limitation while integrating MelismaKit or want to weigh in on priorities, please open an [Issue](https://github.com/kmgcc/melismakit/issues) with your platform, integration setup, and trade-offs. See [Contributing](../../CONTRIBUTING.md#contributing) for how to get involved.
