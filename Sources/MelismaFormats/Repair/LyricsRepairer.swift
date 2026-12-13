import Foundation
import MelismaModel

/// Configuration for deterministic timing and structural repair (`LyricsRepairer`).
public struct LyricsRepairOptions: Equatable, Hashable, Sendable {
    /// Whether to apply `document.metadata[LyricsMetadataKey.offset]` (milliseconds; positive shifts lyrics earlier).
    /// Set to `false` when the upstream source has already pre-shifted timestamps.
    public var applyOffsetMetadata: Bool
    /// Clamp non-finite/negative times to `0`, fix inverted ranges (`end < start`), and widen closed line bounds to cover non-whitespace words.
    public var sanitizeTimingBounds: Bool
    /// Clip overlapping consecutive word ranges and word-timed last words extending past the same voice’s next main line.
    public var fixOverlaps: Bool
    /// Close open ranges (`range.isOpen == true`, i.e. `end == nil`) and open last words in word-timed lines.
    ///
    /// Lines closed by repair are marked `isEndEstimated = true` so `LyricsDocument.reliableLyricEndTime`
    /// never mistakes synthesized end times for authored lyric endings.
    public var closeOpenLines: Bool
    /// Optional fallback duration (seconds) for an open final line when `document.mediaDuration == nil`.
    /// Default `nil` keeps the final line open (`end == nil`) to preserve fidelity.
    public var fallbackLastLineDuration: Double?
    /// Fallback duration (seconds) for an open final word in a word-timed line (clamped to `>= 0.1`).
    public var fallbackLastWordDuration: Double
    /// Strip leading/trailing whitespace-only words, transfer leading word spaces to the previous word's tail, and drop empty lines.
    public var normalizeWhitespace: Bool
    /// Attach standalone `isBackground == true` groups onto the preceding non-background group's `background`.
    public var attachBackgroundLines: Bool
    /// Stable ascending sort by `main.range.start`.
    public var sortChronologically: Bool
    /// Normalize `declaredTimingMode` and validate `mediaDuration` while preserving `sourceID` values.
    public var recomputeDocumentMetrics: Bool

    public init(
        applyOffsetMetadata: Bool = true,
        sanitizeTimingBounds: Bool = true,
        fixOverlaps: Bool = true,
        closeOpenLines: Bool = true,
        fallbackLastLineDuration: Double? = nil,
        fallbackLastWordDuration: Double = 0.5,
        normalizeWhitespace: Bool = true,
        attachBackgroundLines: Bool = true,
        sortChronologically: Bool = true,
        recomputeDocumentMetrics: Bool = true
    ) {
        self.applyOffsetMetadata = applyOffsetMetadata
        self.sanitizeTimingBounds = sanitizeTimingBounds
        self.fixOverlaps = fixOverlaps
        self.closeOpenLines = closeOpenLines
        self.fallbackLastLineDuration = fallbackLastLineDuration
        self.fallbackLastWordDuration = fallbackLastWordDuration
        self.normalizeWhitespace = normalizeWhitespace
        self.attachBackgroundLines = attachBackgroundLines
        self.sortChronologically = sortChronologically
        self.recomputeDocumentMetrics = recomputeDocumentMetrics
    }

    /// Disables all repair steps.
    public static let none = LyricsRepairOptions(
        applyOffsetMetadata: false,
        sanitizeTimingBounds: false,
        fixOverlaps: false,
        closeOpenLines: false,
        fallbackLastLineDuration: nil,
        fallbackLastWordDuration: 0.5,
        normalizeWhitespace: false,
        attachBackgroundLines: false,
        sortChronologically: false,
        recomputeDocumentMetrics: false
    )

    /// Standard deterministic structural and timing repair.
    public static let standard = LyricsRepairOptions()
}

/// Summary of deterministic repairs applied to a `LyricsDocument`.
public struct LyricsRepairReport: Equatable, Hashable, Codable, Sendable {
    /// Offset actually applied in seconds (positive shifts lyrics earlier; `0` if none applied).
    public var appliedOffsetSeconds: Double
    public var closedOpenLineCount: Int
    public var fixedOverlapCount: Int
    public var clampedTimingCount: Int
    public var attachedBackgroundCount: Int
    public var droppedEmptyLineCount: Int

    public init(
        appliedOffsetSeconds: Double = 0,
        closedOpenLineCount: Int = 0,
        fixedOverlapCount: Int = 0,
        clampedTimingCount: Int = 0,
        attachedBackgroundCount: Int = 0,
        droppedEmptyLineCount: Int = 0
    ) {
        self.appliedOffsetSeconds = appliedOffsetSeconds
        self.closedOpenLineCount = closedOpenLineCount
        self.fixedOverlapCount = fixedOverlapCount
        self.clampedTimingCount = clampedTimingCount
        self.attachedBackgroundCount = attachedBackgroundCount
        self.droppedEmptyLineCount = droppedEmptyLineCount
    }
}

/// Deterministic, non-destructive lyric timing and structural repairer.
public struct LyricsRepairer: Sendable {
    public init() {}

    public func repair(
        _ document: LyricsDocument,
        options: LyricsRepairOptions = .standard
    ) -> (document: LyricsDocument, report: LyricsRepairReport) {
        var doc = document
        var report = LyricsRepairReport()
        repairPhaseA(&doc, options: options, report: &report)
        repairPhaseB(&doc, options: options, report: &report)
        finalizeMetrics(&doc, options: options)
        return (doc, report)
    }

    // MARK: - Pipeline-Composable Phases

    /// Phase A: offset application, timing bound sanitization, whitespace normalization, chronological sorting.
    /// Deliberately preserves `isOpen` markers so downstream cleaners (e.g. interlude truncation) can inspect them.
    internal func repairPhaseA(
        _ document: inout LyricsDocument,
        options: LyricsRepairOptions,
        report: inout LyricsRepairReport
    ) {
        if options.applyOffsetMetadata {
            applyOffsetMetadata(&document, report: &report)
        }
        if options.sanitizeTimingBounds {
            sanitizeTimingBounds(&document, report: &report)
        }
        if options.normalizeWhitespace {
            normalizeWhitespace(&document, report: &report)
        }
        if options.sortChronologically {
            sortChronologically(&document)
        }
    }

    /// Phase B: close open ranges, clip overlaps, attach standalone background lines.
    internal func repairPhaseB(
        _ document: inout LyricsDocument,
        options: LyricsRepairOptions,
        report: inout LyricsRepairReport
    ) {
        if options.closeOpenLines {
            closeOpenLines(&document, options: options, report: &report)
        }
        if options.fixOverlaps {
            fixOverlaps(&document, report: &report)
        }
        if options.sanitizeTimingBounds {
            widenClosedLineBounds(&document)
        }
        if options.attachBackgroundLines {
            attachBackgroundLines(&document, report: &report)
        }
    }

    /// Finalize: normalize document-level metrics without fabricating `mediaDuration` or altering `sourceID`.
    internal func finalizeMetrics(
        _ document: inout LyricsDocument,
        options: LyricsRepairOptions
    ) {
        guard options.recomputeDocumentMetrics else { return }
        if let dur = document.mediaDuration, !dur.isFinite || dur < 0 {
            document.mediaDuration = nil
        }
        if !document.groups.isEmpty {
            document.declaredTimingMode = document.effectiveTimingMode
        }
    }

    // MARK: - Individual Repair Steps

    internal func applyOffsetMetadata(
        _ document: inout LyricsDocument,
        report: inout LyricsRepairReport
    ) {
        guard let rawOffset = document.metadata[LyricsMetadataKey.offset]?.first?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              let milliseconds = Double(rawOffset),
              milliseconds.isFinite else {
            return
        }

        // Consume offset metadata regardless of zero/non-zero value so repair is strictly idempotent.
        document.metadata.removeValue(forKey: LyricsMetadataKey.offset)

        let offsetSeconds = milliseconds / 1000.0
        guard offsetSeconds != 0 else { return }

        report.appliedOffsetSeconds = offsetSeconds
        for idx in document.groups.indices {
            shiftLine(&document.groups[idx].main, by: -offsetSeconds, report: &report)
            if var bg = document.groups[idx].background {
                shiftLine(&bg, by: -offsetSeconds, report: &report)
                document.groups[idx].background = bg
            }
        }
    }

    private func shiftRange(_ range: inout LyricRange, by delta: Double, report: inout LyricsRepairReport) {
        if range.start.isFinite {
            let shifted = range.start + delta
            if shifted < 0 {
                range.start = 0
                report.clampedTimingCount += 1
            } else {
                range.start = shifted
            }
        }
        if let end = range.end, end.isFinite {
            let shiftedEnd = end + delta
            if shiftedEnd < range.start {
                range.end = range.start
                report.clampedTimingCount += 1
            } else {
                range.end = shiftedEnd
            }
        }
    }

    private func shiftLine(_ line: inout LyricLine, by delta: Double, report: inout LyricsRepairReport) {
        shiftRange(&line.range, by: delta, report: &report)
        for i in line.words.indices {
            shiftRange(&line.words[i].range, by: delta, report: &report)
            for j in line.words[i].ruby.indices {
                shiftRange(&line.words[i].ruby[j].range, by: delta, report: &report)
            }
        }
        shiftLayers(&line.translations, by: delta, report: &report)
        shiftLayers(&line.romanizations, by: delta, report: &report)
    }

    private func shiftLayers(_ layers: inout [LyricTextLayer], by delta: Double, report: inout LyricsRepairReport) {
        for i in layers.indices {
            if case .timed(var words) = layers[i].content {
                for j in words.indices {
                    shiftRange(&words[j].range, by: delta, report: &report)
                }
                layers[i].content = .timed(words)
            }
        }
    }

    private func sanitizeTimingBounds(_ document: inout LyricsDocument, report: inout LyricsRepairReport) {
        for idx in document.groups.indices {
            sanitizeLineBounds(&document.groups[idx].main, report: &report)
            if var bg = document.groups[idx].background {
                sanitizeLineBounds(&bg, report: &report)
                document.groups[idx].background = bg
            }
        }
    }

    private func sanitizeRange(_ range: inout LyricRange, report: inout LyricsRepairReport) {
        if !range.start.isFinite || range.start < 0 {
            range.start = 0
            report.clampedTimingCount += 1
        }
        if let end = range.end {
            if !end.isFinite || end < range.start {
                range.end = range.start
                report.clampedTimingCount += 1
            }
        }
    }

    private func sanitizeLineBounds(_ line: inout LyricLine, report: inout LyricsRepairReport) {
        sanitizeRange(&line.range, report: &report)
        for i in line.words.indices {
            sanitizeRange(&line.words[i].range, report: &report)
            for j in line.words[i].ruby.indices {
                sanitizeRange(&line.words[i].ruby[j].range, report: &report)
            }
        }
        for i in line.translations.indices {
            if case .timed(var words) = line.translations[i].content {
                for j in words.indices {
                    sanitizeRange(&words[j].range, report: &report)
                }
                line.translations[i].content = .timed(words)
            }
        }
        for i in line.romanizations.indices {
            if case .timed(var words) = line.romanizations[i].content {
                for j in words.indices {
                    sanitizeRange(&words[j].range, report: &report)
                }
                line.romanizations[i].content = .timed(words)
            }
        }
    }

    /// Widens closed line bounds to cover all non-whitespace words without closing open lines.
    private func widenClosedLineBounds(_ document: inout LyricsDocument) {
        func widen(_ line: inout LyricLine) {
            let visibleWords = line.words.filter { !$0.isWhitespaceOnly }
            if let minStart = visibleWords.map(\.range.start).min(), minStart < line.range.start {
                line.range.start = minStart
            }
            if let currentEnd = line.range.end {
                if let maxWordEnd = visibleWords.compactMap(\.range.end).max(), maxWordEnd > currentEnd {
                    line.range.end = maxWordEnd
                }
            }
        }
        for idx in document.groups.indices {
            widen(&document.groups[idx].main)
            if var bg = document.groups[idx].background {
                widen(&bg)
                document.groups[idx].background = bg
            }
        }
    }

    private func normalizeWhitespace(_ document: inout LyricsDocument, report: inout LyricsRepairReport) {
        var keptGroups: [LyricGroup] = []
        keptGroups.reserveCapacity(document.groups.count)

        for var group in document.groups {
            if !normalizeLineWhitespace(&group.main) {
                report.droppedEmptyLineCount += 1
                continue
            }
            if var bg = group.background {
                if normalizeLineWhitespace(&bg) {
                    group.background = bg
                } else {
                    group.background = nil
                    report.droppedEmptyLineCount += 1
                }
            }
            keptGroups.append(group)
        }
        document.groups = keptGroups
    }

    /// Returns `false` if the line contains no visible text after normalization.
    private func normalizeLineWhitespace(_ line: inout LyricLine) -> Bool {
        line.words = line.words.filter { !$0.text.isEmpty }
        while line.words.first?.isHorizontalSpacing == true {
            line.words.removeFirst()
        }
        while line.words.last?.isHorizontalSpacing == true {
            line.words.removeLast()
        }

        if let firstIdx = line.words.firstIndex(where: { !$0.isHorizontalSpacing }) {
            line.words[firstIdx].text = trimLeadingHorizontalSpaces(line.words[firstIdx].text)
        }
        if let lastIdx = line.words.lastIndex(where: { !$0.isHorizontalSpacing }) {
            line.words[lastIdx].text = trimTrailingHorizontalSpaces(line.words[lastIdx].text)
        }

        // Move leading horizontal spaces of word[i] onto the end of word[i - 1] so joined text stays identical.
        if line.words.count > 1 {
            for i in 1..<line.words.count {
                guard !line.words[i].isHorizontalSpacing,
                      line.words[i].text.first == " " || line.words[i].text.first == "\t" else {
                    continue
                }
                line.words[i].text = trimLeadingHorizontalSpaces(line.words[i].text)
                if !line.words[i - 1].isHorizontalSpacing,
                   line.words[i - 1].text != "\n",
                   !line.words[i - 1].text.hasSuffix(" ") {
                    line.words[i - 1].text.append(" ")
                }
            }
        }

        line.words = line.words.filter { !$0.text.isEmpty }
        line.translations = cleanTextLayers(line.translations)
        line.romanizations = cleanTextLayers(line.romanizations)

        return !line.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func cleanTextLayers(_ layers: [LyricTextLayer]) -> [LyricTextLayer] {
        layers.compactMap { layer in
            switch layer.content {
            case .plain(let value):
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                return LyricTextLayer(language: layer.language, text: trimmed)
            case .timed(let words):
                let hasVisible = words.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                return hasVisible ? layer : nil
            }
        }
    }

    private func trimLeadingHorizontalSpaces(_ text: String) -> String {
        var idx = text.startIndex
        while idx < text.endIndex && (text[idx] == " " || text[idx] == "\t") {
            idx = text.index(after: idx)
        }
        return idx == text.startIndex ? text : String(text[idx...])
    }

    private func trimTrailingHorizontalSpaces(_ text: String) -> String {
        var idx = text.endIndex
        while idx > text.startIndex {
            let prev = text.index(before: idx)
            if text[prev] == " " || text[prev] == "\t" {
                idx = prev
            } else {
                break
            }
        }
        return idx == text.endIndex ? text : String(text[..<idx])
    }

    private func sortChronologically(_ document: inout LyricsDocument) {
        guard document.groups.count > 1 else { return }
        document.groups = document.groups
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.main.range.start == rhs.element.main.range.start {
                    return lhs.offset < rhs.offset
                }
                return lhs.element.main.range.start < rhs.element.main.range.start
            }
            .map(\.element)
    }

    private func nextMainStart(after index: Int, in groups: [LyricGroup], strictlyGreaterThan start: Double) -> Double? {
        guard index + 1 < groups.count else { return nil }
        for j in (index + 1)..<groups.count {
            let candidate = groups[j].main
            if candidate.isBackground { continue }
            if candidate.range.start > start {
                return candidate.range.start
            }
        }
        return nil
    }

    private func closeOpenLines(
        _ document: inout LyricsDocument,
        options: LyricsRepairOptions,
        report: inout LyricsRepairReport
    ) {
        let safeWordDur: Double = {
            let raw = options.fallbackLastWordDuration
            return raw.isFinite ? max(0.1, raw) : 0.5
        }()

        let validMediaDuration: Double? = {
            guard let dur = document.mediaDuration, dur.isFinite, dur >= 0 else { return nil }
            return dur
        }()

        let validLastLineFallback: Double? = {
            guard let dur = options.fallbackLastLineDuration, dur.isFinite, dur >= 0 else { return nil }
            return dur
        }()

        for i in document.groups.indices {
            let lineStart = document.groups[i].main.range.start
            let nextStart = nextMainStart(after: i, in: document.groups, strictlyGreaterThan: lineStart)

            closeLineIfOpen(
                &document.groups[i].main,
                nextStart: nextStart,
                mediaDuration: validMediaDuration,
                fallbackLastLineDuration: validLastLineFallback,
                fallbackLastWordDuration: safeWordDur,
                report: &report
            )

            if var bg = document.groups[i].background {
                let bgFallbackEnd = document.groups[i].main.range.end.flatMap {
                    $0 >= bg.range.start ? $0 : nil
                } ?? nextStart
                closeLineIfOpen(
                    &bg,
                    nextStart: bgFallbackEnd,
                    mediaDuration: validMediaDuration,
                    fallbackLastLineDuration: validLastLineFallback,
                    fallbackLastWordDuration: safeWordDur,
                    report: &report
                )
                document.groups[i].background = bg
            }
        }
    }

    private func closeLineIfOpen(
        _ line: inout LyricLine,
        nextStart: Double?,
        mediaDuration: Double?,
        fallbackLastLineDuration: Double?,
        fallbackLastWordDuration: Double,
        report: inout LyricsRepairReport
    ) {
        // 1. Word-timed lines: close only open words (`end == nil`); never alter explicit zero-duration words (`end == start`).
        if line.isWordTimed {
            var closedAnyWord = false
            for idx in line.words.indices where line.words[idx].range.isOpen {
                let wordStart = line.words[idx].range.start
                if let nextWord = line.words[(idx + 1)...].first(where: { !$0.isWhitespaceOnly }) {
                    line.words[idx].range.end = max(wordStart, nextWord.range.start)
                } else if let lineEnd = line.range.end, lineEnd.isFinite {
                    line.words[idx].range.end = max(wordStart, lineEnd)
                } else {
                    var inferred = wordStart + fallbackLastWordDuration
                    if let nextStart, inferred > nextStart {
                        inferred = max(wordStart, nextStart)
                    }
                    line.words[idx].range.end = inferred
                }
                closedAnyWord = true
            }

            if line.range.isOpen {
                if let maxWordEnd = line.words.compactMap(\.range.end).max() {
                    line.range.end = max(line.range.start, maxWordEnd)
                    line.isEndEstimated = true
                    report.closedOpenLineCount += 1
                } else if let nextStart {
                    line.range.end = max(line.range.start, nextStart)
                    line.isEndEstimated = true
                    report.closedOpenLineCount += 1
                } else if let mediaDuration, mediaDuration >= line.range.start {
                    line.range.end = mediaDuration
                    line.isEndEstimated = true
                    report.closedOpenLineCount += 1
                } else if let fallbackLastLineDuration {
                    line.range.end = line.range.start + fallbackLastLineDuration
                    line.isEndEstimated = true
                    report.closedOpenLineCount += 1
                }
            } else if closedAnyWord, let lineEnd = line.range.end,
                      let maxWordEnd = line.words.compactMap(\.range.end).max(),
                      maxWordEnd > lineEnd {
                line.range.end = maxWordEnd
            }
            return
        }

        // 2. Line-timed lines: close open lines (`end == nil`) to next line start, or mediaDuration / fallback for the final line.
        guard line.range.isOpen else { return }

        let targetEnd: Double?
        if let nextStart {
            targetEnd = max(line.range.start, nextStart)
        } else if let mediaDuration, mediaDuration >= line.range.start {
            targetEnd = mediaDuration
        } else if let fallbackLastLineDuration {
            targetEnd = line.range.start + fallbackLastLineDuration
        } else {
            // Preserve open final line when neither mediaDuration nor fallbackLastLineDuration is provided.
            targetEnd = nil
        }

        if let targetEnd {
            line.range.end = targetEnd
            line.isEndEstimated = true
            if line.words.count == 1, line.words[0].range.isOpen {
                line.words[0].range.end = targetEnd
            }
            report.closedOpenLineCount += 1
        }
    }

    private func fixOverlaps(_ document: inout LyricsDocument, report: inout LyricsRepairReport) {
        // A new singer entering is not a timing error. Keep one monotonic stack per
        // voice so simultaneous starts and unsorted input also take linear time.
        struct Voice: Hashable {
            let agent: String
            let isDuet: Bool
        }
        var upcoming: [Voice: [Double]] = [:]
        for i in document.groups.indices.reversed() {
            fixWordOverlaps(&document.groups[i].main, report: &report)

            let line = document.groups[i].main
            let voice = Voice(agent: line.agent, isDuet: line.isDuet)
            let start = line.range.start
            if !line.isBackground, start.isFinite {
                while let next = upcoming[voice]?.last, next <= start {
                    upcoming[voice]?.removeLast()
                }
            }
            if !line.isBackground, line.isWordTimed, start.isFinite,
               let nextStart = upcoming[voice]?.last,
               let lastWordIdx = document.groups[i].main.words.lastIndex(where: { !$0.isWhitespaceOnly }),
               let lastEnd = document.groups[i].main.words[lastWordIdx].range.end,
               lastEnd > nextStart,
               nextStart >= document.groups[i].main.words[lastWordIdx].range.start {
                document.groups[i].main.words[lastWordIdx].range.end = nextStart
                if let lineEnd = document.groups[i].main.range.end, lineEnd > nextStart {
                    document.groups[i].main.range.end = nextStart
                }
                report.fixedOverlapCount += 1
            }

            if !line.isBackground, start.isFinite {
                upcoming[voice, default: []].append(start)
            }
            if var bg = document.groups[i].background {
                fixWordOverlaps(&bg, report: &report)
                document.groups[i].background = bg
            }
        }
    }

    private func fixWordOverlaps(_ line: inout LyricLine, report: inout LyricsRepairReport) {
        let visibleIndices = line.words.indices.filter { !line.words[$0].isWhitespaceOnly }
        guard visibleIndices.count > 1 else { return }

        for k in 0..<(visibleIndices.count - 1) {
            let currentIdx = visibleIndices[k]
            let nextIdx = visibleIndices[k + 1]
            let nextStart = line.words[nextIdx].range.start
            if let currentEnd = line.words[currentIdx].range.end, currentEnd > nextStart {
                line.words[currentIdx].range.end = max(line.words[currentIdx].range.start, nextStart)
                report.fixedOverlapCount += 1
            }
        }
    }

    private func attachBackgroundLines(_ document: inout LyricsDocument, report: inout LyricsRepairReport) {
        var result: [LyricGroup] = []
        result.reserveCapacity(document.groups.count)

        for group in document.groups {
            if group.main.isBackground,
               group.background == nil,
               let lastIdx = result.indices.last,
               !result[lastIdx].main.isBackground,
               result[lastIdx].background == nil {
                result[lastIdx].background = group.main
                // Expand outer group main bounds when background extends outside them.
                if group.main.range.start < result[lastIdx].main.range.start {
                    result[lastIdx].main.range.start = group.main.range.start
                }
                if let bgEnd = group.main.range.end,
                   let mainEnd = result[lastIdx].main.range.end,
                   bgEnd > mainEnd {
                    result[lastIdx].main.range.end = bgEnd
                    if group.main.isEndEstimated {
                        result[lastIdx].main.isEndEstimated = true
                    }
                }
                report.attachedBackgroundCount += 1
            } else {
                result.append(group)
            }
        }
        document.groups = result
    }
}
