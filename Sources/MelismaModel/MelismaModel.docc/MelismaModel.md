# ``MelismaModel``

Format-agnostic lyric value types and timing semantics for Apple platforms.

## Overview

`MelismaModel` defines immutable, `Sendable`, `Codable`, `Equatable`, and `Hashable` data structures representing synchronized lyrics, word ranges, Ruby annotations, translations, romanizations, metadata, and diagnostics. It depends only on Foundation and requires no UI, audio, or Metal frameworks.

## Topics

### Document and Lines

- ``LyricsDocument``
- ``LyricGroup``
- ``LyricLine``
- ``LyricWord``
- ``RubySyllable``
- ``LyricTextLayer``

### Timing and Diagnostics

- ``LyricRange``
- ``LyricsTimingMode``
- ``LyricsDiagnostic``
- ``LyricsMetadataKey``
