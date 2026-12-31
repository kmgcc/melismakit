[English](FORMATS.md) | [简体中文](../FORMATS.md)

# MelismaFormats

`MelismaFormats` is a pure-Swift lyric parsing, repair, cleaning, side-track merging, and export module built for CLI converters, background library importers, and music players. It decodes twelve lyric formats (`TTML`, `LRC`, `LRC-A2`, `YRC`, `QRC`, `LYS`, `LYL`, `LQE`, plain-text KRC, SPL, SRT, and WebVTT) into `LyricsDocument` and exports to `TTML`, `LRC`, and `LRC-A2`.

It depends only on Foundation, `MelismaModel`, and the internal TTML decoder—no SwiftUI, AppKit, UIKit, Metal, or AVFoundation—behaving identically across macOS 15+, iOS 18+, and iPadOS 18+, including headless environments.

## Installation and Import

```swift
// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "LyricsTool",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0"),
    ],
    targets: [
        .executableTarget(
            name: "LyricsTool",
            dependencies: [
                .product(name: "MelismaFormats", package: "melismakit"),
            ]
        ),
    ]
)
```

```swift
import Foundation
import MelismaFormats
```

`MelismaFormats` publicly re-exports all 10 `MelismaModel` core types (`LyricsDocument`, `LyricGroup`, `LyricLine`, `LyricWord`, `RubySyllable`, `LyricTextLayer`, `LyricRange`, `LyricsTimingMode`, `LyricsDiagnostic`, `LyricsMetadataKey`) as well as `TTMLDecoder`, `TTMLDecoderOptions`, `TTMLTimingProfile`, and `TTMLDecodingError`.

## Supported Formats and Encoding Detection

### Input Formats

Use `LyricsImporter` for all twelve inputs. It detects formats by content; SPL and line-only KRC need a hint. The original `LyricsParser.parse`, `LyricsFormat` and `LyricsFormatDetector.detect(in:)` retain the eight 1.x formats and their detection order. Existing exhaustive switches still compile.

```swift
let imported = try LyricsImporter().parse(data) // Data or String
let prepared = try LyricsPipeline(.standard).process(imported: imported)
let converted = try LyricsConverter().convert(imported: imported, to: .lrc)
```

`imported.format` and the results’ `inputFormat` preserve the exact profile. For a new format the older `detectedFormat` property is `nil`, never a substitute such as LRC. To merge an additional-format side track, import it first and pass `.document(side.document)`. Input hints use the extensible `LyricsInputFormat`: pass `.init(.ttml)` for an original format and e.g. `.krc` for an additional profile.

| Format | Input identifier | Syntax Pattern | Typical Extensions | `supportsWordTiming` |
|---|---|---|---|---|
| TTML | `.ttml` | `<tt ...><body><div ...><p ...>` (AMLL absolute & W3C relative) | `.ttml`, `.xml` | `true` |
| LQE | `.lqe` | `[Lyricify Quick Export]` / `[lyrics: format@...]` multi-section container | `.lqe` | `true` |
| KRC | `.krc` | `[start,dur]<relativeStart,dur,flag>text`; all times are in milliseconds | `.krc` | `true` |
| SPL | `.spl` (explicit) | mixed timing delimiters, delayed first word, translations and end markers | `.spl`, `.lrc` | `true` |
| SubRip | `.srt` | cue intervals with multiline text | `.srt` | `false` |
| WebVTT | `.webVTT` | `WEBVTT` header, cue intervals and timestamp tags | `.vtt` | `true` |
| YRC | `.yrc` | `[start,dur](wStart,wDur,0)text` (NetEase word-timed) | `.yrc` | `true` |
| QRC | `.qrc` | `[start,dur]text(wStart,wDur)` (including `<QrcInfos>` XML wrapper) | `.qrc` | `true` |
| LYS | `.lys` | `[prop]text(wStart,wDur)` (Lyricify Syllable with duet/background flags) | `.lys` | `true` |
| LYL | `.lyl` | `[startMs,endMs]text` (Lyricify Lines) | `.lyl` | `false` |
| LRC-A2 | `.lrcA2` | `[mm:ss.xxx]<mm:ss.xxx>word<mm:ss.xxx>` (angle-bracket enhanced LRC) | `.lrc`, `.alrc` | `true` |
| LRC | `.lrc` | `[mm:ss.xx]line`, multi-timestamp `[t1][t2]line`, inline bracket `[t1]w1[t2]w2[t3]` | `.lrc` | `false` |

While `.lrc` reports `supportsWordTiming == false` (standard LRC does not guarantee word timing), `LRCParser` still parses inline bracket word timestamps into word-timed `LyricWord` entries. Single-span closed lines (such as `[00:03.00]Yeah[00:04.00]`) inherit `isWordTimed = true` when the file as a whole is predominantly word-timed, excluding open lines and co-timestamped secondary lines.

#### Import boundaries

- **KRC** accepts plain text or an authorized text export. Word tags identify the format; for line-only files, use `LyricsImporter(format: .krc)` to distinguish durations from LYL end times. The Base64 JSON `language` header can carry translations and timed romanization. Unalignable rows or words produce diagnostics instead of shifting later text. The protected `krc1` binary container returns a specific error. There is no network lookup. Offset metadata is left for the repair stage.
- **[SPL](https://moriafly.com/standards/spl.html)** is an explicit profile (selected by Playground for `.spl` files). Ordinary LRC retains its existing semantics, including separate voices at the same timestamp. SPL attaches same-time or adjacent untagged translations, honors end markers and delayed first words, and ignores recognized standalone `awlrc` fields. Without an explicit end it uses the next line’s start; the final line remains open.
- **SRT / [WebVTT](https://www.w3.org/TR/webvtt1/)** preserve cue times and line breaks. WebVTT also preserves whitespace-only payload lines, supports increasing timestamps inside a cue and decodes HTML character references once. Styles, comments, positioning and regions are not rendered; ruby annotations are not sung words. The new formats are import-only; check `exportResult.diagnostics` when exporting to TTML, LRC or LRC-A2.
- Inputs, individual lines/cues and expanded repeats are bounded. Editors can use `try LyricsTextDecoder.decode(data, maximumBytes: limit)` for the same decoding and errors. Common failures such as unreadable input or the input byte limit still use `LyricsFormatError`; protected containers, malformed structures and structural limits use `LyricsImportError`.
- **Extensions are not dialects:** following the [AMLL format list](https://amll.dev/en/guides/lyric/quickstart), the Playground treats `.alrc` as a filename alias for LRC-A2, not an additional format. Full ESLyric and unrelated historical ALRC dialects are not claimed. Host applications should extract ID3 SYLT/USLT tags; frame-based timestamps are not milliseconds. ASS/SSA, TRC/KSC and the emerging SXF are outside this import profile.

The Playground input picker and examples cover every entry in `LyricsInputFormat.allCases`. This list includes explicit-only profiles and differs from detection priority.

### Output Formats (`LyricsExportFormat`)

| Format | Capabilities |
|---|---|
| `.ttml` | AMLL absolute-time TTML supporting word timing, `x-bg`, `ttm:agent`, `x-translation`, `x-roman`, `tts:ruby`, `itunes:song-part`, `amll:obscene`, `amll:empty-beat`, and metadata |
| `.lrc` | Standard line-timed LRC with optional same-timestamp bilingual output, centisecond/millisecond precision, and standard header tags |
| `.lrcA2` | Angle-bracket enhanced word-timed LRC (`<mm:ss.xxx>word<mm:ss.xxx>`), falling back to standard LRC for line-timed rows |

### Automatic Byte-Stream Decoding

`LyricsTextDecoder.decode(_ data: Data) -> String?` checks BOMs first (UTF-8, UTF-16 LE, UTF-16 BE), then tries UTF-8, GB18030, Big5, Shift_JIS, and EUC-KR in order, strips all `U+FEFF` characters, and normalizes line endings to `\n`. Unreadable bytes cause `LyricsParser` to throw `LyricsFormatError.unreadableEncoding`.

## One-Step Format Conversion (`LyricsConverter`)

`LyricsConverter` runs `LyricsPipeline` followed by `LyricsExporter` in a single call:

```swift
import Foundation
import MelismaFormats

let yrcText = """
[1000,2500](1000,1000,0)Hello (2000,1500,0)world
"""

let result = try LyricsConverter.convert(yrcText, to: .ttml)
print("Detected: \(result.detectedFormat?.rawValue ?? "unknown")")
print("Lossless: \(result.isLossless)")
print(result.text)
```

`LyricsConverter` defaults to `LyricsPipelineConfiguration.standard` (rather than `.playback`) so conversion repairs timestamps and structure without deleting credit lines, intro title headers, or instrumental placeholders. Pass `configuration: .raw` for zero-mutation parsing or `.playback` for full player cleaning.

Async conversion with cancellation and side tracks:

```swift
func convertToFormattedTTML(
    primaryData: Data,
    translationText: String
) async throws -> LyricsConversionResult {
    var exportOptions = LyricsExportOptions()
    exportOptions.prettyPrintXML = true
    exportOptions.defaultTranslationLanguage = "en"

    let translationTrack = LyricsSideTrackInput(
        source: .text(translationText),
        mergeOptions: LyricsTrackMergeOptions(role: .translation, language: "en")
    )

    return try await LyricsConverter.convertAsync(
        primaryData,
        to: .ttml,
        sideTracks: [translationTrack],
        configuration: .standard,
        exportOptions: exportOptions
    )
}
```

`LyricsConversionResult` exposes `text`, `format`, `detectedFormat`, `document`, `diagnostics`, `isLossless`, `content` (`LyricsContent`), `pipelineResult`, and `exportResult`.

## Full Player Pipeline (`LyricsPipeline`)

`LyricsPipeline` executes a fixed 8-stage causal pipeline:

1. **Parse primary and side tracks**: Unparseable side tracks are skipped and recorded in `skippedSideTracks` without failing the primary track; only primary parse failure throws.
2. **Repair Phase A**: Applies `[offset:]`, clamps invalid/negative times and drops implausible timestamps (> 100 hours), trims whitespace and shifts leading word spaces, and sorts chronologically while keeping `range.isOpen` intact for interlude detection.
3. **Clean Phase A**: Folds co-timestamped bilingual/trilingual lines, strips credit/copyright/platform-notice/intro-title lines, detects/drops instrumental placeholders, and infers multi-speaker duets (opt-in).
4. **Interlude truncation & Repair Phase B**: Truncates open line-timed rows before long interludes, closes remaining open lines and words (`isEndEstimated = true`), clips overlaps, expands closed line bounds to enclose visible words, and attaches standalone background lines to the preceding `LyricGroup.background`.
5. **Clean Phase B**: Splits inline parenthesized background vocals and infers full-line bracket duets (opt-in).
6. **Side-track merge**: Matches translation and romanization tracks 1-to-1 via `LyricsTrackMerger`'s 5-tier deterministic scoring.
7. **Clean Phase C**: Merges split multi-line parentheses into background vocals (opt-in, running after side-track merge so both lines' translations match by original timestamps first).
8. **Document metric convergence**: Validates `mediaDuration` and aligns `declaredTimingMode` with `effectiveTimingMode` when `recomputeDocumentMetrics == true`.

### Pipeline Presets

| Preset | `parse` | `repair` | `clean` | Intended Use |
|---|---|---|---|---|
| `.raw` | Default `LyricsParseOptions()` | `.none` | `.none` | Unmodified parsing, unit tests, lyric editors |
| `.standard` | Default `LyricsParseOptions()` | `.standard` | `.none` | Format conversion and cataloging while preserving credits |
| `.playback` (default) | Default `LyricsParseOptions()` | `.standard` | `.playback` | Live playback display and synchronization |

### Reading Pipeline Outcomes (`content` & `skippedSideTracks`)

Switch on `result.content` (`LyricsContent`) to handle lyrics, instrumental placeholders, and empty results exhaustively:

```swift
switch result.content {
case .lyrics(let document):
    show(document)
case .instrumentalPlaceholder:
    showInstrumental()
case .empty:
    showNoLyrics()
}

for skipped in result.skippedSideTracks {
    print("Skipped side track #\(skipped.index) (\(skipped.role.rawValue)): \(skipped.error.localizedDescription)")
}
```

### Key Repair, Cleaning, and Merging Rules

- **Implausible timestamps**: Timestamps beyond 100 hours are treated as corrupted—lines with corrupted starts are dropped (`droppedImplausibleLineCount`), while corrupted ends become open.
- **Authored tails preserved by default**: `fixOverlaps` trims intra-line word overlaps and estimated ends (`isEndEstimated`) crossing the next same-vocalist line, while preserving authored sustained tails (`YRC`/`QRC`/`LYS`/`LRC-A2`). Set `clipAuthoredTails = true` to trim authored tails as well.
- **Co-starting words**: When the next word starts at or before the current word, `fixOverlaps` keeps the current word's duration rather than collapsing it to zero.
- **Text-length end estimation**: Open final lines estimate `2.5–8.0 s` by text length; open final words in word-timed lines estimate `0.35 s` per syllable/CJK character (clamped between `fallbackLastWordDuration` and `3.0 s`, never exceeding the next main line's start).
- **Co-timestamped folding**: Two lines at identical timestamps fold into primary + `translations` when at least 2 groups cover >= 50% of distinct timestamps. Three lines fold into primary + `romanizations` + `translations` (in either secondary order) for CJK primary lyrics when romanization and translation columns are clearly distinguishable.
- **Credits & platform notices**: Strips intro `Title - Artist` headers, leading/trailing credit blocks, watermarks, AI/reference/promotional notices, and contact-email lines while keeping mid-song vocal role tags intact. Customize via `LyricsCreditRules` (`additionalKeywords`, `excludedKeywords`, `removePlatformNotices`, `additionalNoticePhrases`, `additionalNoticePatterns`).
- **5-tier side-track merge**: Matches each side line against at most one main group by exact (`0.02 s`), early (`0.8 s`), inside-line (`2.5 s`), bidirectional fallback (`1.2 s`), and extended post-interlude early (`8.0 s`) tiers, optionally splitting trailing parenthesized background translations.

## Export and Lossy Diagnostics

```swift
import MelismaFormats

let exporter = LyricsExporter()
var options = LyricsExportOptions()
options.lrcTimestampPrecision = .centiseconds
options.lrcBilingualMode = .sameTimestamp

let exported = try exporter.export(document, as: .lrc, options: options)
if !exported.isLossless {
    for diag in exported.diagnostics {
        print("[\(diag.kind.rawValue)] affected \(diag.affectedCount): \(diag.message)")
    }
}
```

### All 11 `LyricsExportLossKind` Cases

| Case | Formats | Meaning |
|---|---|---|
| `.wordTiming` | LRC, LRC-A2 | LRC drops word timestamps; LRC-A2 cannot losslessly represent inter-word gaps/overlaps or precision loss |
| `.lineEndTime` | LRC, LRC-A2 | Explicit line end times or interlude gaps > 0.05 s cannot be encoded |
| `.backgroundVocals` | LRC, LRC-A2 | Document contains background vocals |
| `.duetAlignment` | LRC, LRC-A2 | Document contains duet markers |
| `.rubyAnnotations` | LRC, LRC-A2 | Words carry Ruby annotations |
| `.translations` | TTML, LRC, LRC-A2 | Translations disabled or metadata/background/timed details cannot be represented |
| `.romanizations` | TTML, LRC, LRC-A2 | Romanizations disabled or not representable in target format |
| `.songStructure` | LRC, LRC-A2 | `songPart` section tags present |
| `.wordAttributes` | TTML, LRC, LRC-A2 | `isObscene`, `emptyBeat`, or inline `word.romanization` cannot be encoded |
| `.metadata` | TTML, LRC, LRC-A2 | Metadata disabled or extended keys exceed standard LRC tags |
| `.openLineAutoClosed` | TTML | Exporter auto-closed open lines (`range.end == nil`) on an internal copy to satisfy TTML syntax |

> Converting standard LRC to TTML reports `.openLineAutoClosed` by design when `mediaDuration` is unknown because `.standard` keeps the final open LRC line unclosed. Supplying `document.mediaDuration` before repair eliminates this diagnostic.

## Options and Error Reference

- **`LyricsParseOptions`**: `format: LyricsFormat? = nil`, `ttmlProfile: TTMLTimingProfile = .absolute`, `maxInputBytes: Int = 10 * 1024 * 1024`.
- **`TTMLDecoderOptions`**: `profile: TTMLTimingProfile = .absolute`, `maximumInputBytes: Int = 10 * 1024 * 1024`, `maximumElementDepth: Int = 64`.
- **`LyricsRepairOptions`** (`.standard` vs. `.none`): `applyOffsetMetadata`, `sanitizeTimingBounds`, `fixOverlaps`, `clipAuthoredTails` (default `false`), `closeOpenLines`, `fallbackLastLineDuration` (`nil`), `fallbackLastWordDuration` (`0.5 s`), `normalizeWhitespace`, `attachBackgroundLines`, `sortChronologically`, `recomputeDocumentMetrics`.
- **`LyricsCleanOptions`** (`.playback` vs. `.none`): `foldPairedBilingualLines`, `pairedBilingualTranslationLanguage`, `stripCreditLines`, `creditRules: LyricsCreditRules`, `trackTitleHint`, `trackArtistHint`, `detectInstrumentalPlaceholder`, `dropInstrumentalPlaceholder`, `truncateLongInterludes`, `interludeThreshold` (`4.0 s`), plus opt-in `inferSpeakerDuet`, `inferBracketBackground`, `inferBracketDuet` (all `false` by default).
- **`LyricsExportOptions`**: `defaultTranslationLanguage` (`""`), `includeMetadata` (`true`), `includeTranslations` (`true`), `includeRomanizations` (`true`), `prettyPrintXML` (`false`), `lrcBilingualMode` (`.sameTimestamp`), `lrcTimestampPrecision` (`.milliseconds`).
- **`LyricsFormatError`**: `.emptyInput`, `.inputTooLarge(byteCount:limit:)`, `.unreadableEncoding`, `.missingTimeline`, `.unrecognizedFormat`, `.emptyLyrics`, `.ttmlDecoding(TTMLDecodingError)`, `.unsupportedExportFormat(LyricsFormat)`.
- **`TTMLDecodingError`**: `.inputTooLarge`, `.nestingTooDeep`, `.externalEntitiesDisallowed` (XXE protection blocking `<!DOCTYPE>`), `.invalidXML`, `.unexpectedRoot`, `.missingBody`, `.invalidTiming`.

## Common Pitfalls

- **Instrumental track returns empty `groups` without throwing**: Expected under `.playback`—switch on `result.content` (`.instrumentalPlaceholder` vs. `.empty`).
- **Missing translation/romanization after merge**: Inspect `result.skippedSideTracks` for the underlying parse error.
- **Converted lyrics shifted by several hundred ms**: Upstream already applied `[offset:]` yet left the tag in place; set `repair.applyOffsetMetadata = false`.
- **W3C TTML timestamps look wrong**: Set `parse.ttmlProfile = .w3cRelative` for parent-relative W3C subtitles.
- **XML with `<!DOCTYPE>` throws `.externalEntitiesDisallowed`**: Strip `DOCTYPE` before decoding; `TTMLDecoder` blocks DTD/external entities for security.
