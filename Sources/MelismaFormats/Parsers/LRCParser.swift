import Foundation
import MelismaModel

/// Parses standard line-timed LRC, multi-timestamp LRC, and bracket inline word-timed LRC
/// directly into `MelismaModel.LyricsDocument`.
internal enum LRCParser {
    private static let timeTag = LyricsPattern(#"\[("# + LyricsTimestamp.lrcTimePattern + #")\]"#)

    internal static func parse(_ text: String) throws -> LyricsDocument {
        var metadata: [String: [String]] = [:]
        var groups: [LyricGroup] = []

        for rawLine in text.components(separatedBy: .newlines) {
            try Task.checkCancellation()
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            if LyricsTimestamp.extractMetadata(from: trimmed, into: &metadata) {
                continue
            }

            parseLine(trimmed, appendingTo: &groups)
        }
        markSingleTimedWords(in: &groups)

        metadata[LyricsMetadataKey.sourceFormat] = [LyricsFormat.lrc.rawValue]
        return LyricsDocument(
            groups: groups,
            title: metadata[LyricsMetadataKey.title]?.first,
            mediaDuration: nil,
            declaredTimingMode: nil,
            metadata: metadata
        )
    }

    /// `[t1]Yeah[t2]` is a whole line in line-timed lyrics but a timed word in word-timed ones, and
    /// only the rest of the file tells which. The file counts as word-timed when its word-timed lines
    /// are at least as many as its single-span phrases.
    ///
    /// Lines without an authored end are never marked, nor are lines sharing an earlier line's
    /// timestamp: those are usually its translation or romanization.
    private static func markSingleTimedWords(in groups: inout [LyricGroup]) {
        var starts = Set<Double>()
        var candidates: [Int] = []
        var wordTimedCount = 0
        var phraseCount = 0
        for (index, group) in groups.enumerated() {
            let line = group.main
            let isFirstAtStart = starts.insert(line.range.start).inserted
            if line.isWordTimed {
                wordTimedCount += 1
            } else if isFirstAtStart, line.words.count == 1, let end = line.range.end,
                      end > line.range.start, end <= LyricsTimestamp.latestPlausibleTime {
                candidates.append(index)
                if !isSingleWord(line.text) { phraseCount += 1 }
            }
        }
        guard wordTimedCount > 0, wordTimedCount >= phraseCount else { return }
        for index in candidates {
            groups[index].main.isWordTimed = true
        }
    }

    private static func isSingleWord(_ text: String) -> Bool {
        !text.contains(where: \.isWhitespace) && text.unicodeScalars.count(where: LyricsScript.isCJK) <= 2
    }

    private struct TagSegment {
        var time: Double
        var rawText: String
    }

    private static func parseLine(_ trimmedLine: String, appendingTo groups: inout [LyricGroup]) {
        let tokens = timeTag.tokens(in: trimmedLine)
        var segments: [TagSegment] = []
        var pendingTime: Double?
        var pendingText = ""

        for token in tokens {
            switch token {
            case .match(let groupsMatch):
                if let time = pendingTime {
                    segments.append(TagSegment(time: time, rawText: pendingText))
                    pendingText = ""
                }
                pendingTime = LyricsTimestamp.seconds(from: groupsMatch[1])
            case .text(let chunk):
                if pendingTime != nil {
                    pendingText += chunk
                }
            }
        }
        if let time = pendingTime {
            segments.append(TagSegment(time: time, rawText: pendingText))
        }

        guard !segments.isEmpty else { return }

        let nonEmptyIndices = segments.indices.filter {
            !segments[$0].rawText.trimmingCharacters(in: .whitespaces).isEmpty
        }

        // Case 0: Empty timestamp line (e.g. `[00:15.00]`) explicitly closes the immediately preceding open line.
        if nonEmptyIndices.isEmpty {
            let closeTime = segments[0].time
            if var lastGroup = groups.last,
               lastGroup.main.range.isOpen,
               closeTime >= lastGroup.main.range.start {
                lastGroup.main.range.end = closeTime
                if lastGroup.main.isWordTimed {
                    if let lastIdx = lastGroup.main.words.indices.last,
                       lastGroup.main.words[lastIdx].range.isOpen,
                       closeTime >= lastGroup.main.words[lastIdx].range.start {
                        lastGroup.main.words[lastIdx].range.end = closeTime
                    }
                } else if lastGroup.main.words.count == 1,
                          lastGroup.main.words[0].range.isOpen {
                    lastGroup.main.words[0].range.end = closeTime
                }
                groups[groups.count - 1] = lastGroup
            }
            return
        }

        // Case 1: Multi-timestamp reuse (`[00:10.00][00:30.00]Chorus`) expands into independent open lines.
        if segments.count > 1,
           nonEmptyIndices.count == 1,
           nonEmptyIndices[0] == segments.count - 1 {
            let text = segments[segments.count - 1].rawText.trimmingCharacters(in: .whitespaces)
            for seg in segments {
                let range = LyricRange(start: seg.time, end: nil)
                let line = LyricLine(
                    range: range,
                    words: [LyricWord(text: text, range: range)],
                    isWordTimed: false
                )
                groups.append(LyricGroup(main: line))
            }
            return
        }

        // Case 2: Single non-empty segment, optionally closed by a trailing empty tag (`[00:12.00]Word[00:15.00]`).
        if nonEmptyIndices.count == 1 {
            let idx = nonEmptyIndices[0]
            let text = segments[idx].rawText.trimmingCharacters(in: .whitespaces)
            let start = segments[idx].time
            let explicitEnd: Double? = (idx + 1 < segments.count) ? segments[idx + 1].time : nil
            let range = LyricRange(start: start, end: explicitEnd)
            let line = LyricLine(
                range: range,
                words: [LyricWord(text: text, range: range)],
                isWordTimed: false
            )
            groups.append(LyricGroup(main: line))
            return
        }

        // Case 3: Bracket inline word-timed LRC (`[00:10.00]Hel[00:10.30]lo [00:10.50]world[00:11.00]`).
        var words: [LyricWord] = []
        let firstNonEmpty = nonEmptyIndices.first!
        let lastNonEmpty = nonEmptyIndices.last!

        for i in firstNonEmpty...lastNonEmpty {
            let seg = segments[i]
            let nextTime: Double? = (i + 1 < segments.count) ? segments[i + 1].time : nil
            let isVisible = !seg.rawText.trimmingCharacters(in: .whitespaces).isEmpty
            if isVisible {
                var text = seg.rawText
                if i == firstNonEmpty {
                    while text.first?.isWhitespace == true { text.removeFirst() }
                }
                if i == lastNonEmpty {
                    while text.last?.isWhitespace == true { text.removeLast() }
                }
                words.append(LyricWord(
                    text: text,
                    range: LyricRange(start: seg.time, end: nextTime)
                ))
            } else if !seg.rawText.isEmpty, !words.isEmpty {
                // Preserve whitespace-only segment between words so English words never fuse.
                words.append(LyricWord(
                    text: " ",
                    range: LyricRange(start: seg.time, end: nextTime ?? seg.time)
                ))
            }
        }

        guard let firstWord = words.first, let lastWord = words.last else { return }
        let lineEnd: Double? = lastWord.range.end
        let line = LyricLine(
            range: LyricRange(start: firstWord.range.start, end: lineEnd),
            words: words,
            isWordTimed: true
        )
        groups.append(LyricGroup(main: line))
    }
}
