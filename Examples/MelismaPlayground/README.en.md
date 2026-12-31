[English](README.en.md) | [简体中文](README.md)

# MelismaPlayground

Cross-platform SwiftUI visual tuning and verification app (macOS 15+, iOS 18+, iPadOS 18+) for all six public MelismaKit 1.x products (`MelismaModel`, `MelismaKit`, `MelismaFormats`, `MelismaBackground`, `MelismaControls`, and `MelismaStage`).

## Localization

MelismaPlayground uses an Apple native String Catalog (`Resources/Localizable.xcstrings`) with English and Simplified Chinese strings, following the system language and choosing a matching built-in sample track.

To preview a specific language during debugging, add one of the following under **Run -> Arguments -> Arguments Passed On Launch** in Xcode:

- English preview: `-AppleLanguages (en)`
- Simplified Chinese preview: `-AppleLanguages (zh-Hans)`

## Horizontal alignment

In **Lyrics → Layout → Horizontal alignment**, switch between Left, Center, and Right. With a single-singer song, narrow the preview and show translations to compare every wrapped row with its shorter translation. Duet documents keep their original singer lanes.

## Pages

1. **Lyrics** — Real-time `LyricsConfiguration` 8-group inspector (covering every public property), candidate preset comparison, save/import/export JSON, diff-only Swift code generation, viewport size simulator, whole-surface compositing mode picker (`Normal` / `Plus Lighter` / `Plus Darker` / transparent), row context menu with built-in translation / romanization toggles, local lyric/audio/artwork import, and an outro verification group (quick jumps, dynamic `mediaDuration`, live outro state).
2. **Formats** — Automatic detection or a choice of 12 inputs (TTML, LRC, LRC-A2, YRC, QRC, LYS, LYL, LQE, plain-text KRC, SPL, SRT and WebVTT), each with a runnable example. Select SPL or line-only KRC explicitly when the text is ambiguous. Exports remain TTML, LRC and LRC-A2. Includes interactive Repair/Clean pipeline toggles, `isOpen` / `isEndEstimated` audit inspector, lossless/lossy export diagnostics, and direct handoff into the Lyrics page.
3. **Controls** — `TransportControls`, `PlayPauseButton`, and `SkipButton` interactive stage with `ControlMetrics`, `ControlBlendMode`, tint colors, external feedback triggers, Reduce Motion override, 100 ms rapid-reversal test, and 80 ms main-thread hitch simulator.
4. **Background** — Live `MelismaBackdropView` parameter grading, 4 curated contrast/readability cover presets (including pure white), local cover import, and 4-band `BackdropAudioEnergy` testing. Live band energy reaches the backdrop through `audioEnergyProvider`, which the view samples on every rendered frame.
5. **Now Playing** — Full integrated player combining `MelismaStage` single-canvas backdrop + lyrics (or standalone `LyricsPlayer(controller:)`), `TransportControls`, live lyrics inspector, long-press lyric preview, and `onOutroStateChange` outro presentation.

## Interlude Layout

In the Lyrics inspector, open **Motion & Springs -> Interlude Layout** and select a segment in the capsule. To compare all three layouts, replay a long instrumental break after a wrapped line with a translation:

- **Push Down** keeps the previous lyric in place and pushes the following lyrics down.
- **Move Up** lifts the previous lyric up and keeps the following lyrics still.
- **Compact** (default) reserves at most one plain lyric row for the dots while the following lyrics move up to close excess space.

The capsule updates `focusesInterludeSlot` and `compactsInterludeSlot` together. See the [Configuration Reference](../../Documentation/en/CONFIGURATION.md#interlude-layout) for Swift and JSON settings.

## Performance HUD

The **Performance HUD** toggle in the left sidebar (below the page list) shows a glass panel in the bottom-right corner of the Lyrics stage. It reads the public `LyricsFrame` telemetry stream directly: frame rate, CPU frame cost (last / mean / P95 / max), GPU time, draw calls, glyph atlas and cache usage/misses, layout count, visible and active rows, timeline phase, follow state, and content opacity. Conditional metrics (blur, settled-blur reuse, emphasis glow, inactive scaling, compositing, render scale, FPS cap, overscan, outro auto-hide) appear only while their corresponding setting is active.

## Test Song Folder Format

Import any local folder containing one subfolder per track via **Import -> Import Test Songs Folder…** (or `--songs-dir <path>` on macOS):

```text
<TestSongsRoot>/
  01_Artist - Song A/
    audio.mp3          # .mp3 / .m4a / .flac / .wav / .aac / .aiff
    cover.jpg          # .jpg / .png / .webp / .heic
    lyrics.ttml        # .ttml / .lrc / .yrc / .qrc / .lys / .lyl / .lqe
  02_Artist - Song B/
    ...
```

## Opening & Building

Open `MelismaPlayground.xcodeproj` in Xcode and run the `MelismaPlayground` scheme on **My Mac** or any **iOS / iPadOS 18+ Simulator**.

Command-line verification:

```bash
xcodebuild build \
  -project Examples/MelismaPlayground/MelismaPlayground.xcodeproj \
  -scheme MelismaPlayground \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO

xcodebuild build \
  -project Examples/MelismaPlayground/MelismaPlayground.xcodeproj \
  -scheme MelismaPlayground \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO
```
