[English](MODEL.md) | [简体中文](../MODEL.md)

# MelismaModel

`MelismaModel` provides the format-agnostic core data model for MelismaKit. Designed for Swift targets that store, cache, index, or pass lyric data across module boundaries, every core type is a strict value type conforming to `Sendable`, `Codable`, `Equatable`, and `Hashable`, depending only on Foundation—with no XML parser, UI framework, Metal, or AVFoundation dependency.

## When to Link MelismaModel Directly

Both `MelismaKit` and `MelismaFormats` publicly re-export every type in `MelismaModel` via `typealias`. Link `MelismaModel` on its own only when:

- A library persistence layer, sync service, XPC helper, or Widget extension needs to read, write, cache, or pass `LyricsDocument` values without pulling in parsing or rendering code.
- A custom lyric fetcher or proprietary parser needs to emit documents directly compatible with `MelismaKit` and `MelismaFormats`.
- A multi-module codebase wants to decouple its domain model from parser and renderer compilation overhead.

## Installation and Import

Declare a dependency on the `MelismaModel` product alone in `Package.swift`:

```swift
// swift-tools-version: 6.1
import PackageDescription

let package = Package(
    name: "LibraryModel",
    platforms: [.macOS(.v15), .iOS(.v18)],
    dependencies: [
        .package(url: "https://github.com/kmgcc/melismakit.git", from: "1.0.0"),
    ],
    targets: [
        .target(
            name: "LibraryModel",
            dependencies: [
                .product(name: "MelismaModel", package: "melismakit"),
            ]
        ),
    ]
)
```

Import the module:

```swift
import Foundation
import MelismaModel
```

## Model Hierarchy

A lyric document forms a four-level value tree:

```text
LyricsDocument
 ├─ title / mediaDuration / declaredTimingMode / metadata / diagnostics
 └─ groups: [LyricGroup]
     ├─ main: LyricLine
     │   ├─ range: LyricRange
     │   ├─ words: [LyricWord]
     │   │   ├─ range: LyricRange
     │   │   └─ ruby: [RubySyllable]
     │   ├─ translations: [LyricTextLayer]   // .plain(String) or .timed([LyricWord])
     │   └─ romanizations: [LyricTextLayer]
     └─ background: LyricLine?               // At most one background vocal line
```

### Constructing a LyricsDocument Manually

The example below constructs a word-timed main line with background vocals, Japanese Ruby annotations, a translation, and romanization:

```swift
import MelismaModel

let mainWords: [LyricWord] = [
    LyricWord(
        text: "星",
        range: LyricRange(12.0, 12.6),
        ruby: [RubySyllable(text: "ほし", range: LyricRange(12.0, 12.6))]
    ),
    LyricWord(text: "が", range: LyricRange(12.6, 12.9)),
    LyricWord(text: "降る", range: LyricRange(12.9, 13.8)),
]

let mainLine = LyricLine(
    range: LyricRange(12.0, 13.8),
    words: mainWords,
    translations: [LyricTextLayer(language: "en", text: "Stars are falling")],
    romanizations: [LyricTextLayer(language: "ja-Latn", text: "hoshi ga furu")],
    isWordTimed: true,
    agent: "v1",
    language: "ja",
    songPart: "Verse",
    blockIndex: 1
)

let backgroundLine = LyricLine(
    range: LyricRange(13.2, 14.1),
    text: "la la",
    isBackground: true,
    agent: "v1",
    language: "en"
)

let document = LyricsDocument(
    groups: [LyricGroup(main: mainLine, background: backgroundLine)],
    title: "Starfall",
    mediaDuration: 215.0,
    declaredTimingMode: .word,
    metadata: [
        LyricsMetadataKey.title: ["Starfall"],
        LyricsMetadataKey.artist: ["Sample Artist"],
    ]
)
```

For line-timed lyrics, use the convenience initializer `LyricLine(range:text:...)`, which wraps non-empty text into a single `LyricWord` and sets `isWordTimed = false`.

## Core Types and Properties

### `LyricsDocument`

Format-agnostic lyric document for a single track.

| Member | Type | Default / Description |
|---|---|---|
| `groups` | `[LyricGroup]` | Required; lyric groups in display order |
| `title` | `String?` | `nil`; explicit title from the source document or caller |
| `mediaDuration` | `Double?` | `nil`; known authoritative media duration in seconds (`nil` when unknown) |
| `declaredTimingMode` | `LyricsTimingMode?` | `nil`; timing mode explicitly declared by the source (such as TTML `itunes:timing`) |
| `metadata` | `[String: [String]]` | `[:]`; preserved standard and extended metadata entries |
| `diagnostics` | `[LyricsDiagnostic]` | `[]`; non-fatal structured diagnostics emitted during decoding or processing |
| `isEmpty` (computed) | `Bool` | `groups.isEmpty` |
| `isWordTimed` (computed) | `Bool` | `true` if any main or background line has `hasEffectiveWordTiming == true` |
| `effectiveTimingMode` (computed) | `LyricsTimingMode` | Derived from actual word timing: `isWordTimed ? .word : .line` |
| `hasDuet` (computed) | `Bool` | `true` if any `group.main.isDuet == true` |
| `resolvedTitle` (computed) | `String?` | First non-blank value among `title`, `metadata["title"].first`, and `metadata["musicName"].first` |
| `lastKnownLyricTime` (computed) | `Double?` | Maximum `end ?? start` across all valid main lines, background lines, and words |
| `reliableLyricEndTime` (computed) | `Double?` | Author-supplied end time of the last visible vocal line (including duet and background); see details below |

### `LyricGroup`

One foreground main line paired with at most one optional background vocal line.

| Member | Type | Default / Description |
|---|---|---|
| `main` | `LyricLine` | Required; foreground lyric line |
| `background` | `LyricLine?` | `nil`; optional background / harmony vocal line |
| `sourceID` (computed) | `String?` | Forwards `main.sourceID` |

### `LyricLine`

A single vocal line (foreground, duet, or background).

| Member | Type | Default / Description |
|---|---|---|
| `sourceID` | `String?` | `nil`; preserved source identifier (such as `xml:id` or `itunes:key`); **not guaranteed unique or non-nil** |
| `range` | `LyricRange` | Required; line time span in seconds |
| `words` | `[LyricWord]` | Required; ordered word/syllable segments |
| `translations` | `[LyricTextLayer]` | `[]`; multi-language translation layers |
| `romanizations` | `[LyricTextLayer]` | `[]`; romanization / transliteration layers |
| `isWordTimed` | `Bool` | `false`; whether the source declared word-level timing for this line |
| `isBackground` | `Bool` | `false`; whether this line is a background vocal |
| `isDuet` | `Bool` | `false`; whether this line belongs to the secondary duet vocal (typically right-aligned in UI) |
| `agent` | `String` | `""`; vocalist agent identifier (such as `"v1"`, `"v2"`) |
| `language` | `String` | `""`; BCP 47 language tag (such as `"ja"`, `"en"`) |
| `songPart` | `String?` | `nil`; structural section label (such as `"Verse"`, `"Chorus"`) |
| `blockIndex` | `Int?` | `nil`; source block index distinguishing repeated sections |
| `isEndEstimated` | `Bool` | `false`; whether `range.end` was estimated by repair/cleaning rather than authored |
| `text` (computed) | `String` | `words.map(\.text).joined()` |
| `hasReliableEnd` (computed) | `Bool` | `range.isClosed && !isEndEstimated` |
| `hasEffectiveWordTiming` (computed) | `Bool` | At least 2 non-whitespace valid-range words whose `start` or `end` differ by more than `0.001 s` (1 ms) |

### `LyricWord` and `RubySyllable`

`LyricWord` represents a timed word or syllable span inside a line; `RubySyllable` represents an attached phonetic annotation (such as Japanese furigana).

| Type | Member | Type | Default / Description |
|---|---|---|---|
| `LyricWord` | `sourceID` | `String?` | `nil`; preserved word-level identifier |
| `LyricWord` | `text` | `String` | Required; word text (may include trailing spaces or `"\n"`) |
| `LyricWord` | `range` | `LyricRange` | Required; word time span in seconds |
| `LyricWord` | `ruby` | `[RubySyllable]` | `[]`; attached ruby syllables |
| `LyricWord` | `romanization` | `String` | `""`; single-language inline word romanization |
| `LyricWord` | `isObscene` | `Bool` | `false`; explicit/obscene marker from source (such as `amll:obscene="true"`) |
| `LyricWord` | `emptyBeat` | `Int?` | `nil`; empty-beat hint (such as `amll:empty-beat`) |
| `RubySyllable` | `text` | `String` | Required; ruby annotation text |
| `RubySyllable` | `range` | `LyricRange` | Required; ruby syllable time span in seconds |

### `LyricRange`

Media-domain time span in seconds (`Double`). Using `end: Double?` explicitly separates four states instead of overloading `0` or sentinel values:

| State | Condition | Property Values |
|---|---|---|
| Open | `start.isFinite && start >= 0 && end == nil` | `isOpen == true`, `isValid == true`, `isClosed == false`, `duration == nil` |
| Zero-duration | `isClosed && end == start` | `isClosed == true`, `isZeroDuration == true`, `duration == 0.0` |
| Closed | `start.isFinite && start >= 0 && end != nil && end!.isFinite && end! >= start` | `isClosed == true`, `isValid == true`, `duration == end! - start` |
| Malformed | `start` or `end` is `NaN`/`±Infinity`, or `start < 0`, or `end < start` | `isMalformed == true`, `isValid == false`, `duration == nil` |

Initializers: `LyricRange(start:end:)` and unlabeled `LyricRange(_:_:)` (`end` defaults to `nil`). `contains(_ time: Double) -> Bool` uses half-open `[start, end)` semantics and returns `false` for open ranges, malformed ranges, or non-finite `time`.

### `LyricTextLayer`

Translation or romanization layer attached to a `LyricLine`, backed by a single-source-of-truth `Content` enum so plain text and timed word arrays cannot drift out of sync.

| Member | Type | Description |
|---|---|---|
| `language` | `String` | BCP 47 language tag, default `""` |
| `content` | `LyricTextLayer.Content` | `.plain(String)` or `.timed([LyricWord])` |
| `text` (computed) | `String` | Plain string for `.plain`; `words.map(\.text).joined()` for `.timed` |
| `words` (computed) | `[LyricWord]` | `[]` for `.plain`; word array for `.timed` |
| `isWordTimed` (computed) | `Bool` | `true` only for `.timed(words)` when `!words.isEmpty` |

Initializers: `init(language:content:)`, `init(language:text:)` (creates `.plain`), and `init(language:words:)` (creates `.timed`).

### `LyricsTimingMode`, `LyricsDiagnostic`, and `LyricsMetadataKey`

- **`LyricsTimingMode`** (`String`, `CaseIterable`, `Hashable`, `Codable`, `Sendable`): `.word` (`"Word"`) and `.line` (`"Line"`).
- **`LyricsDiagnostic`** (`Equatable`, `Hashable`, `Codable`, `Sendable`): `severity: LyricsDiagnostic.Severity` (`.info` or `.warning`), stable machine-readable `code: String` (for example, `"ttml.extraBackgroundPromoted"`), `message: String`, and optional `groupIndex: Int?`.
- **`LyricsMetadataKey`** (static string constants): `title = "title"`, `artist = "artist"`, `album = "album"`, `by = "by"`, `offset = "offset"` (raw offset string from source, typically signed milliseconds where positive values advance lyrics), and `sourceFormat = "sourceFormat"`.

## Key Semantic Distinctions

### Do Not Use `sourceID` as a SwiftUI Identifier

`LyricLine.sourceID`, `LyricWord.sourceID`, and `LyricGroup.sourceID` preserve original identifiers (such as TTML `xml:id` or `itunes:key`) for round-tripping and diagnostics. They are frequently non-unique or `nil`:

- Plain-text formats (LRC, YRC, QRC, LYS, LYL) have no line IDs, leaving every `sourceID` as `nil`.
- Merged or hand-edited TTML files can contain duplicate `itunes:key` values.

Use `groups.indices` (or a composite `(documentVersion, groupIndex)` key) for SwiftUI `ForEach` or diffable data sources instead of `group.sourceID ?? ""`.

### Duration, Open Ranges, and Reliable Outro Detection

Five properties describe document time bounds with distinct responsibilities:

- **`mediaDuration`**: Authoritative audio duration or TTML `<body>` duration. Formats like LRC do not carry it, so parsers leave it `nil`—never copy the last lyric timestamp into `mediaDuration`.
- **`isOpen`**: The line or word has no end time (`end == nil`), which is normal for freshly parsed standard LRC.
- **`isEndEstimated`**: Set to `true` when repair closes an open line or cleaning truncates a line before a long interlude. Here `range.isClosed` is `true`, but `hasReliableEnd` is `false`.
- **`lastKnownLyricTime`**: Maximum `end ?? start` across all valid spans—useful as a rough upper bound without distinguishing authored vs. estimated ends.
- **`reliableLyricEndTime`**: Returns the author-supplied end time of the final visible vocal line only when confirmed reliable. If there are no visible vocal lines, or if any visible vocal line (including duet or background) reaches or exceeds the highest reliable end (within `0.001 s` tolerance) while being open, malformed, or `isEndEstimated == true`, this property returns `nil`. Players rely on this to avoid triggering long-outro auto-hide after an open-ended LRC final line.

### `declaredTimingMode` vs. `effectiveTimingMode`

- `declaredTimingMode` captures what the source file claimed (such as `itunes:timing="Word"`), or `nil` when undeclared. Some files declare `"Word"` even when every word shares identical timestamps.
- `effectiveTimingMode` inspects `hasEffectiveWordTiming` on every main and background line (at least 2 non-whitespace visible words differing in `start` or `end` by more than 1 ms).
- UI rendering decisions (such as enabling word sweep) should check `document.effectiveTimingMode` and `line.hasEffectiveWordTiming` rather than trusting `declaredTimingMode` alone.

## Codable Persistence and Cache Versioning

`LyricsDocument` and all nested types have compiler-synthesized `Codable` conformance for `JSONEncoder` / `JSONDecoder`. Recommended persistence practices:

1. **Keep raw source lyrics as the long-term source of truth**: Persist original `.ttml` / `.lrc` / `.yrc` files (plus side tracks) rather than treating `LyricsDocument` JSON as an irreversible archive, so future repair or cleaning improvements can reprocess them.
2. **Version cached JSON with a pipeline fingerprint**: Wrap cached `LyricsDocument` payloads in an envelope carrying `schemaVersion` and a pipeline options signature; treat mismatches as cache misses and re-parse.
3. **Cache static documents only—never runtime frame snapshots**: `LyricsDocument` is a static timeline safe to persist, whereas runtime snapshots like `MelismaKit.LyricsFrame` belong to transient memory.

```swift
import Foundation
import MelismaModel

struct CachedLyricsEnvelope: Codable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var pipelineSignature: String
    var document: LyricsDocument
}

func saveLyricsCache(_ document: LyricsDocument, signature: String, to url: URL) throws {
    let envelope = CachedLyricsEnvelope(
        schemaVersion: CachedLyricsEnvelope.currentSchemaVersion,
        pipelineSignature: signature,
        document: document
    )
    let data = try JSONEncoder().encode(envelope)
    try data.write(to: url, options: .atomic)
}

func loadLyricsCache(from url: URL, expectedSignature: String) -> LyricsDocument? {
    guard let data = try? Data(contentsOf: url),
          let envelope = try? JSONDecoder().decode(CachedLyricsEnvelope.self, from: data),
          envelope.schemaVersion == CachedLyricsEnvelope.currentSchemaVersion,
          envelope.pipelineSignature == expectedSignature else {
        return nil
    }
    return envelope.document
}
```

## Common Pitfalls

### `JSONEncoder().encode(document)` throws on invalid floating-point values

`LyricRange` allows non-finite timestamps (`NaN` or `±Infinity`, `isMalformed == true`) in memory, while Foundation's `JSONEncoder` rejects non-finite floats by default. Run the repair stage (`sanitizeTimingBounds`) or verify `range.isValid` before persisting.

### `LyricRange.contains(_:)` always returns `false` for open lines

`LyricRange.contains(_:)` evaluates half-open `[start, end)` only for valid closed ranges; open (`end == nil`) and zero-duration (`end == start`) ranges always return `false`. Close open LRC lines or compute effective windows against the next line's start before membership checks.

### `document.isWordTimed` is `false` even though `line.isWordTimed` is `true`

`LyricsDocument.isWordTimed` checks `hasEffectiveWordTiming`, not the `LyricLine.isWordTimed` flag. A manually built `LyricLine` with only one `LyricWord`, or words whose timestamps differ by 1 ms or less, evaluates `hasEffectiveWordTiming == false` and falls back to `.line`.

### `reliableLyricEndTime` is `nil` so outro auto-hide does not trigger

Inspect the last visible vocal line's `range.end` and `isEndEstimated`. If it is open (`end == nil`) or estimated (`isEndEstimated == true`), `reliableLyricEndTime` intentionally returns `nil` to prevent false outros on open LRC files. Read `lastKnownLyricTime` if you need an approximate final timestamp regardless of authorship.
