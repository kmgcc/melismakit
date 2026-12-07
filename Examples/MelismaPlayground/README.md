# MelismaPlayground

Cross-platform SwiftUI visual tuning and verification app (macOS 15+, iOS 18+, iPadOS 18+) for the MelismaKit 1.0 suite (`MelismaModel`, `MelismaKit`, `MelismaFormats`, `MelismaBackground`, `MelismaControls`).

## Pages

1. **Lyrics** — Real-time `LyricsConfiguration` 8-group inspector (covering every public property), candidate preset comparison, save/import/export JSON, diff-only Swift code generation, viewport size simulator, local lyric/audio/artwork import, and long-outro quick-jump & dynamic `mediaDuration` debugger.
2. **Formats** — Multi-format auto-detection (`TTML`, `LRC`, `LRC-A2`, `YRC`, `QRC`, `LYS`, `LYL`, `LQE`), interactive Repair/Clean pipeline toggles, `isOpen` / `isEndEstimated` audit inspector, lossless/lossy export diagnostics, and one-click live handoff into the Lyrics page.
3. **Controls** — `TransportControls`, `PlayPauseButton`, and `SkipButton` interactive stage with `ControlMetrics`, `ControlBlendMode`, tint colors, Reduce Motion override, 100 ms rapid-reversal test, and 80 ms main-thread hitch simulator.
4. **Background** — Live `MelismaBackdropView` parameter grading, 4 curated contrast/readability cover presets (including pure white), local cover import, and 4-band `BackdropAudioEnergy` testing.
5. **Now Playing** — Full integrated player mockup combining fluid backdrop, zero-redraw `LyricsPlayer(controller:)`, transport controls, long-press lyric preview, and `onOutroStateChange` outro presentation.
6. **Performance** — Public `LyricsView.onFrame` rolling frame timing (`Mean / P95 / P99 / Max ms`), glyph cache telemetry, and isolated `LyricsController` zero-parent-redraw counter.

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
