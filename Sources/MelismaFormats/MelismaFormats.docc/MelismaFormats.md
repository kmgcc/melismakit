# ``MelismaFormats``

Pure-Swift lyric detection, parsing, repair, cleaning, side-track merging, and export across multiple timed-text formats.

## Overview

`MelismaFormats` processes `TTML`, `LRC`, `LRC-A2`, `YRC`, `QRC`, `LYS`, `LYL`, `LQE`, plain-text KRC, SPL, SRT and WebVTT lyrics using Foundation only—suitable for apps, extensions, background importers, and CLI tools. Use ``LyricsImporter`` to accept all input profiles, then pass the result to ``LyricsPipeline`` or ``LyricsConverter``. The original ``LyricsParser`` retains its eight-format 1.x contract.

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

- ``LyricsImporter``
- ``LyricsInputFormat``
- ``LyricsImportResult``
- ``LyricsImportError``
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
