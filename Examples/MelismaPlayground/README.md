# MelismaPlayground

Cross-platform SwiftUI visual tuning and verification app (macOS 15+, iOS 18+, iPadOS 18+) for the MelismaKit 1.0 suite (`MelismaModel`, `MelismaKit`, `MelismaFormats`, `MelismaBackground`, `MelismaControls`, `MelismaStage`).

## Pages

1. **Lyrics** — Real-time `LyricsConfiguration` 8-group inspector (covering every public property), candidate preset comparison, save/import/export JSON, diff-only Swift code generation, viewport size simulator, whole-surface compositing mode picker (`Normal` / `Plus Lighter` / `Plus Darker` / transparent), row context menu with built-in translation / romanization toggles, local lyric/audio/artwork import, and an outro verification group (quick jumps, dynamic `mediaDuration`, live outro state).
2. **Formats** — Multi-format auto-detection (`TTML`, `LRC`, `LRC-A2`, `YRC`, `QRC`, `LYS`, `LYL`, `LQE`), interactive Repair/Clean pipeline toggles, `isOpen` / `isEndEstimated` audit inspector, lossless/lossy export diagnostics, and one-click live handoff into the Lyrics page.
3. **Controls** — `TransportControls`, `PlayPauseButton`, and `SkipButton` interactive stage with `ControlMetrics`, `ControlBlendMode`, tint colors, Reduce Motion override, 100 ms rapid-reversal test, and 80 ms main-thread hitch simulator.
4. **Background** — Live `MelismaBackdropView` parameter grading, 4 curated contrast/readability cover presets (including pure white), local cover import, and 4-band `BackdropAudioEnergy` testing. Live band energy reaches the backdrop through `audioEnergyProvider`, which the view samples on every rendered frame.
5. **Now Playing** — Full integrated player combining `MelismaStage` single-canvas backdrop + lyrics (or standalone `LyricsPlayer(controller:)`), `TransportControls`, live lyrics inspector, long-press lyric preview, and `onOutroStateChange` outro presentation.

## Interlude layout

In the Lyrics inspector, open **动效与弹簧 → 间奏布局** and select a segment in the capsule. To compare the three layouts, replay a long instrumental break after a wrapped line with a translation.

- **下推后句** keeps the previous lyric in place and pushes the following lyrics down.
- **上移前句** (default) moves the previous lyric up and keeps the following lyrics still.
- **紧凑跟随** reserves at most one plain lyric row for the dots. The following lyrics move up to close excess space.

The capsule updates both motion flags together. See the [configuration table](../../Documentation/CONFIGURATION.md#间奏布局) for the Swift and JSON settings.

## Performance HUD

The **Performance HUD** toggle in the left sidebar (below the page list) shows a glass panel in the bottom-right corner of the Lyrics stage. It reads the public `LyricsFrame` stream of the live lyrics surface: frame rate, frame cost (last / mean / P95 / max), glyph cache size and misses, layout count, visible and active rows, timeline phase, follow state, and content opacity. Rows that only make sense for an enabled parameter appear while that parameter is on (blur, settled-blur baking, emphasis glow, focus scaling, compositing, render scale, frame-rate cap, overscan, outro auto-hide).

## Test Song Folder Format

You can import any local folder containing one subfolder per song (via **导入 → 导入测试歌曲文件夹…** or `--songs-dir <path>` on macOS):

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
