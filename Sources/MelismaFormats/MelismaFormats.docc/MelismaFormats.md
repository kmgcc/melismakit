# ``MelismaFormats``

Pure-Swift lyric detection, parsing, repair, cleaning, side-track merging, and export across multiple timed-text formats.

## Overview

`MelismaFormats` processes `TTML`, `LRC`, `LRC-A2`, `YRC`, `QRC`, `LYS`, `LYL`, `LQE`, plain-text KRC, SPL, SRT and WebVTT lyrics using Foundation only—suitable for apps, extensions, background importers, and CLI tools. Use ``LyricsPipeline`` for playback preparation and ``LyricsConverter`` for one-step format conversion with structured loss diagnostics.

## Topics

### One-Step Conversion and Pipeline

- ``LyricsConverter``
- ``LyricsConversionResult``
- ``LyricsPipeline``
- ``LyricsPipelineConfiguration``
- ``LyricsPipelineResult``
- ``LyricsContent``
- ``LyricsSideTrackInput``
- ``LyricsSkippedSideTrack``

### Detection and Parsing

- ``LyricsFormat``
- ``LyricsFormatDetector``
- ``LyricsTextDecoder``
- ``LyricsParser``
- ``LyricsParseOptions``
- ``LyricsParseResult``
- ``LyricsFormatError``

### Repair, Cleaning, and Merging

- ``LyricsRepairer``
- ``LyricsRepairOptions``
- ``LyricsRepairReport``
- ``LyricsCleaner``
- ``LyricsCleanOptions``
- ``LyricsCleanReport``
- ``LyricsCreditRules``
- ``LyricsRemovedLineRecord``
- ``LyricsLineRemovalReason``
- ``LyricsTrackMerger``
- ``LyricsTrackMergeOptions``
- ``LyricsTrackMergeReport``
- ``LyricsTrackRole``

### Export and Diagnostics

- ``LyricsExporter``
- ``LyricsExportFormat``
- ``LyricsExportOptions``
- ``LyricsExportResult``
- ``LyricsExportDiagnostic``
- ``LyricsExportLossKind``
- ``LRCBilingualExportMode``
- ``LRCTimestampPrecision``
