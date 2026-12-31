# ``MelismaKit``

Native word-timed lyrics engine and views for macOS 15+, iOS 18+, and iPadOS 18+.

## Overview

`MelismaKit` lays out synchronized lyrics with Core Text and renders them through a single Metal pipeline, with SwiftUI, AppKit, and UIKit entry points. It also re-exports the core lyric model types from `MelismaModel` and the TTML decoder types from `MelismaTTML`.

Audio playback, lyric fetching, and persistence remain the host application's responsibility. `MelismaKit` makes no network requests and collects no telemetry.

## Topics

### Views and Controllers

- ``LyricsPlayer``
- ``LyricsController``
- ``LyricsView``
- ``MelismaPlatformView``
- ``MelismaPlatformMenuItem``

### Cue Sheet and Clock

- ``LyricsCueSheet``
- ``LyricsClock``

### Configuration and Appearance

- ``LyricsConfiguration``
- ``LyricsLowPowerBehavior``
- ``LyricsPalette``
- ``LyricsColor``
- ``LyricsFontWeight``
- ``LyricsFocusAnchor``
- ``LyricsHorizontalAlignment``
- ``LyricsLineWrapping``
- ``LyricsRenderPass``
- ``LyricsBlendMode``
- ``LyricsChannelBlend``
- ``LyricsCompositing``
- ``LyricsHighlightMode``
- ``LyricsObscenityFilter``
- ``LyricsAdvanceStrategy``
- ``LyricsSeekMotion``
- ``SpringParameters``

### Events and Telemetry

- ``LyricsLineTapEvent``
- ``LyricsLongPressEvent``
- ``LyricsScrollEvent``
- ``LyricsScrollPhase``
- ``LyricsMenuContext``
- ``LyricsRowVisibility``
- ``LyricsOutroState``
- ``LyricsOutroVisibility``
- ``LyricsPlaybackPhase``
- ``LyricsFrame``
- ``LyricsTimelineSnapshot``
- ``LyricsGroupFrame``
- ``LyricsInterludeFrame``
- ``LyricInterlude``
- ``EmphasisSample``
- ``InterludeSample``
