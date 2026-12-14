import Foundation
import MelismaModel

struct PreparedGroup {
    var source: LyricGroup
    var main: LyricLine
    var background: LyricLine?
    var mainID: LyricRuntimeID
    var backgroundID: LyricRuntimeID?
    var mainWordIDs: [LyricRuntimeID]
    var backgroundWordIDs: [LyricRuntimeID]

    var displayGroup: LyricGroup { LyricGroup(main: main, background: background) }
    var range: LyricRange { main.range }
    var backgroundFirst: Bool {
        (background?.words.first?.range.start ?? .infinity) < (main.words.first?.range.start ?? main.range.start)
    }

    init(
        source: LyricGroup,
        main: LyricLine,
        background: LyricLine?,
        mainID: LyricRuntimeID? = nil,
        backgroundID: LyricRuntimeID? = nil,
        mainWordIDs: [LyricRuntimeID]? = nil,
        backgroundWordIDs: [LyricRuntimeID]? = nil
    ) {
        self.source = source
        self.main = main
        self.background = background
        let resolvedMainID = mainID ?? .line(sourceID: source.main.sourceID, groupIndex: 0, isBackground: false, duplicateOrdinal: 0)
        self.mainID = resolvedMainID
        let resolvedBgID = backgroundID ?? background.map { .line(sourceID: $0.sourceID, groupIndex: 0, isBackground: true, duplicateOrdinal: 0) }
        self.backgroundID = resolvedBgID
        var alloc = LyricRuntimeIDAllocator()
        self.mainWordIDs = mainWordIDs ?? alloc.assignWordIDs(for: main, lineID: resolvedMainID)
        self.backgroundWordIDs = backgroundWordIDs ?? (background.flatMap { bg in resolvedBgID.map { alloc.assignWordIDs(for: bg, lineID: $0) } } ?? [])
    }
}

enum TimingPolicy {
    private enum FlatSlot {
        case main
        case background
    }

    private struct FlatLine {
        let groupIndex: Int
        let slot: FlatSlot
        var line: LyricLine
    }

    static func seekTime(for source: LyricGroup, offset: Double) -> Double? {
        let time = source.main.range.start + offset
        return time.isFinite ? max(0, time) : nil
    }

    static func prepare(
        _ document: LyricsDocument,
        _ config: LyricsConfiguration,
        mediaDurationOverride: Double? = nil
    ) -> [PreparedGroup] {
        let timing = config.behavior.timing
        let offset = config.resolvedTrackOffset
        let leadIn = config.resolvedLeadIn
        let nearSwitchGap = config.resolvedNearSwitchGap
        let bridgeShortGap = config.resolvedBridgeShortGap
        let effectiveDuration = OutroController.effectiveMediaDuration(
            document: document,
            hostOverride: mediaDurationOverride
        )

        var idAllocator = LyricRuntimeIDAllocator()
        var groups = document.groups.enumerated().map { index, source -> PreparedGroup in
            var main = source.main
            var bg = source.background

            func shift(_ range: inout LyricRange) {
                let start = max(0, (range.start.isFinite ? range.start : 0) + offset)
                let end = range.end.map { max(start, ($0.isFinite ? $0 : start) + offset) }
                range.start = start
                range.end = end
            }

            func shifted(_ line: inout LyricLine) {
                shift(&line.range)
                for i in line.words.indices {
                    shift(&line.words[i].range)
                    for j in line.words[i].ruby.indices { shift(&line.words[i].ruby[j].range) }
                }
                for i in line.translations.indices {
                    if case .timed(var words) = line.translations[i].content {
                        for j in words.indices { shift(&words[j].range) }
                        line.translations[i].content = .timed(words)
                    }
                }
                for i in line.romanizations.indices {
                    if case .timed(var words) = line.romanizations[i].content {
                        for j in words.indices { shift(&words[j].range) }
                        line.romanizations[i].content = .timed(words)
                    }
                }
            }

            shifted(&main)
            if bg != nil { shifted(&bg!) }
            normalizeLineWordsAndBounds(&main)
            if bg != nil { normalizeLineWordsAndBounds(&bg!) }

            let mainID = idAllocator.assignLineID(sourceID: source.main.sourceID, groupIndex: index, isBackground: false)
            let mainWordIDs = idAllocator.assignWordIDs(for: main, lineID: mainID)
            let bgID = bg.map { idAllocator.assignLineID(sourceID: $0.sourceID, groupIndex: index, isBackground: true) }
            let bgWordIDs = bg.flatMap { line in bgID.map { idAllocator.assignWordIDs(for: line, lineID: $0) } } ?? []

            return PreparedGroup(
                source: source,
                main: main,
                background: bg,
                mainID: mainID,
                backgroundID: bgID,
                mainWordIDs: mainWordIDs,
                backgroundWordIDs: bgWordIDs
            )
        }

        // Stable order is important for equal-start duet groups and seek reconstruction.
        groups = groups.enumerated().sorted { a, b in
            a.element.range.start == b.element.range.start
                ? a.offset < b.offset
                : a.element.range.start < b.element.range.start
        }.map(\.element)

        // Close any open (`end == nil`) raw lines on the internal prepared copy only
        // so rendering paths always operate on finite closed bounds without mutating source.
        for idx in groups.indices {
            let nextStart = idx + 1 < groups.count ? groups[idx + 1].main.range.start : nil
            let fallbackEnd = nextStart ?? effectiveDuration ?? (groups[idx].main.range.start + 5.0)
            closeOpenLine(&groups[idx].main, fallbackEnd: fallbackEnd)
            if groups[idx].background != nil {
                closeOpenLine(&groups[idx].background!, fallbackEnd: groups[idx].main.range.resolvedEnd)
            }
        }

        var flat: [FlatLine] = []
        for groupIndex in groups.indices {
            flat.append(FlatLine(groupIndex: groupIndex, slot: .main, line: groups[groupIndex].main))
            if let background = groups[groupIndex].background {
                flat.append(FlatLine(groupIndex: groupIndex, slot: .background, line: background))
            }
        }
        convertExcessiveBackgroundLines(&flat)
        alignBackgroundToMain(&flat, yields: timing.backgroundYieldsToNextLine)
        cleanUnintentionalLineOverlaps(&flat)
        if bridgeShortGap > 0 {
            bridgeShortInterLineGaps(&flat, maxGap: bridgeShortGap)
        }

        guard timing.isLeadInEnabled, !flat.isEmpty else {
            restore(flat, into: &groups, yields: timing.backgroundYieldsToNextLine)
            return groups
        }
        if timing.advanceStrategy == .conservative {
            var previous: LyricRange?
            var union = LyricRange(0, 0)
            for i in flat.indices where !flat[i].line.isBackground {
                let raw = flat[i].line.range
                let overlaps = previous.map { raw.start < $0.resolvedEnd } ?? false
                let amount = overlaps ? 0.4 : 0.6
                let boundary = overlaps ? previous!.start + previous!.resolvedDuration * 0.3 : union.resolvedEnd
                let start = min(raw.start, max(0, boundary, raw.start - amount))
                flat[i].line.range.start = start
                if i + 1 < flat.count, flat[i + 1].line.isBackground {
                    flat[i + 1].line.range.start = start
                }
                union = raw.start < union.resolvedEnd
                    ? LyricRange(min(union.start, raw.start), max(union.resolvedEnd, raw.resolvedEnd))
                    : raw
                previous = raw
            }
            restore(flat, into: &groups, yields: timing.backgroundYieldsToNextLine)
            return groups
        }

        let raw = flat.map(\.line)
        var caps: [Int: Double] = [:]
        for i in flat.indices.reversed() {
            guard !flat[i].line.isBackground else { continue }
            var previousIndex = -1
            var previousEnd = 0.0
            var previousRawEnd: Double?
            if i > 0 {
                previousIndex = i - 1
                if flat[previousIndex].line.isBackground { previousIndex -= 1 }
                if previousIndex >= 0 {
                    previousEnd = flat[previousIndex].line.range.resolvedEnd
                    previousRawEnd = raw[previousIndex].range.resolvedEnd
                }
            }
            let rawStart = raw[i].range.start
            let rawGap = previousRawEnd.map { rawStart - $0 }
            let hasOriginalOverlap = rawGap.map { $0 < 0 } ?? false
            let near = rawGap.map { !hasOriginalOverlap && $0 <= nearSwitchGap } ?? false
            let lineLeadIn = near ? leadIn : 1.0
            let leadInStart = max(0, rawStart - lineLeadIn)
            let start = hasOriginalOverlap || near ? leadInStart : max(previousEnd, leadInStart)
            let applied = max(0, rawStart - start)

            if near, !hasOriginalOverlap, previousIndex >= 0 {
                let clipped = min(flat[previousIndex].line.range.resolvedEnd, start)
                caps[previousIndex] = min(caps[previousIndex] ?? .infinity, clipped)
                let previousBackground = previousIndex + 1
                if previousBackground < flat.count, flat[previousBackground].line.isBackground {
                    caps[previousBackground] = min(
                        caps[previousBackground] ?? .infinity,
                        min(flat[previousBackground].line.range.resolvedEnd, start)
                    )
                }
            }

            flat[i].line.range.start = start
            let wordLead = near ? min(applied, leadIn, 0.26) : min(applied, 0.18, leadIn * 0.6)
            advanceFirstWords(&flat[i].line, by: wordLead)
            let nextBackground = i + 1
            if nextBackground < flat.count, flat[nextBackground].line.isBackground {
                flat[nextBackground].line.range.start = start
                advanceFirstWords(&flat[nextBackground].line, by: wordLead)
            }
        }
        for (i, cap) in caps {
            guard flat.indices.contains(i) else { continue }
            flat[i].line.range.end = max(flat[i].line.range.start, min(flat[i].line.range.resolvedEnd, cap))
            let end = flat[i].line.range.resolvedEnd
            let background = i + 1
            if background < flat.count, flat[background].line.isBackground {
                flat[background].line.range.end = max(
                    flat[background].line.range.start,
                    min(flat[background].line.range.resolvedEnd, end)
                )
            }
        }
        restore(flat, into: &groups, yields: timing.backgroundYieldsToNextLine)
        return groups
    }

    private static func advanceFirstWords(_ line: inout LyricLine, by lead: Double) {
        let indexes = line.words.indices.filter {
            !line.words[$0].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.prefix(2)
        guard let firstMeaningful = indexes.first, let last = indexes.last else { return }
        let frontWords = line.words[0...last].filter { $0.range.isClosed }
        let first = frontWords.first ?? line.words[firstMeaningful]
        let end = max(first.range.start + 0.001, frontWords.map(\.range.resolvedEnd).max() ?? first.range.resolvedEnd)
        let segmentDuration = max(0.001, end - first.range.start)
        let lead = min(lead, max(0, first.range.start - line.range.start))
        guard lead > 0 else { return }
        for i in 0...last {
            let range = line.words[i].range
            guard range.isClosed else { continue }
            let rangeEnd = range.resolvedEnd
            let a = Curves.clamp((range.start - first.range.start) / segmentDuration)
            let b = Curves.clamp((rangeEnd - first.range.start) / segmentDuration)
            let start = max(line.range.start, range.start - lead * (1 - a))
            line.words[i].range = LyricRange(start, max(start, rangeEnd - lead * (1 - b)))
        }
    }

    private static func closeOpenLine(_ line: inout LyricLine, fallbackEnd: Double) {
        let safeFallback = fallbackEnd.isFinite ? max(line.range.start, fallbackEnd) : line.range.start
        if line.range.end == nil {
            line.range.end = safeFallback
        }
        for idx in line.words.indices where line.words[idx].range.end == nil {
            let nextWordStart = idx + 1 < line.words.count ? line.words[idx + 1].range.start : line.range.resolvedEnd
            line.words[idx].range.end = max(line.words[idx].range.start, nextWordStart)
        }
    }

    private static func normalizeLineWordsAndBounds(_ line: inout LyricLine) {
        for index in line.words.indices {
            line.words[index].text = line.words[index].text
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        }
        guard !line.words.isEmpty else { return }
        if line.words.count == 1,
           abs(line.words[0].range.start) < 0.0001,
           abs(line.words[0].range.resolvedEnd) < 0.0001,
           (abs(line.range.start) > 0.0001 || abs(line.range.resolvedEnd) > 0.0001) {
            line.words[0].range = line.range
            return
        }
        guard let first = line.words.first,
              let last = line.words.last,
              first.range.start.isFinite
        else { return }
        if let lastEnd = last.range.end, lastEnd.isFinite {
            line.range = LyricRange(first.range.start, max(first.range.start, lastEnd))
        } else {
            line.range.start = first.range.start
        }
    }

    private static func alignBackgroundToMain(_ lines: inout [FlatLine], yields: Bool) {
        guard lines.count > 1 else { return }
        for index in lines.indices.reversed() {
            guard !lines[index].line.isBackground,
                  index + 1 < lines.count,
                  lines[index + 1].line.isBackground else { continue }
            let main = lines[index].line
            let background = lines[index + 1].line
            // In yield mode, compute lead-in and overlap from the main voice
            // alone. Only then do we know how much room the tail can use.
            let end = yields ? main.range.resolvedEnd : max(main.range.resolvedEnd, background.range.resolvedEnd)
            let shared = LyricRange(min(main.range.start, background.range.start), end)
            lines[index].line.range = shared
            lines[index + 1].line.range = LyricRange(shared.start, max(end, background.range.resolvedEnd))
        }
    }

    private static func convertExcessiveBackgroundLines(_ lines: inout [FlatLine]) {
        var consecutive = 0
        for index in lines.indices {
            if lines[index].line.isBackground {
                consecutive += 1
                if consecutive > 1 { lines[index].line.isBackground = false }
            } else {
                consecutive = 0
            }
        }
    }

    private static func cleanUnintentionalLineOverlaps(_ lines: inout [FlatLine]) {
        guard lines.count > 1 else { return }
        for index in lines.indices.dropLast() {
            guard !lines[index].line.isBackground else { continue }
            var nextMain = index + 1
            while nextMain < lines.count, lines[nextMain].line.isBackground { nextMain += 1 }
            guard nextMain < lines.count else { continue }
            let overlap = lines[index].line.range.resolvedEnd - lines[nextMain].line.range.start
            let nextDuration = lines[nextMain].line.range.resolvedDuration
            let intentional = overlap > 0.1 && overlap > nextDuration * 0.1
            guard overlap > 0, !intentional else { continue }
            let boundary = lines[nextMain].line.range.start
            lines[index].line.range.end = max(lines[index].line.range.start, boundary)
            let attachedBackground = index + 1
            if attachedBackground < lines.count, lines[attachedBackground].line.isBackground {
                lines[attachedBackground].line.range.end = max(lines[attachedBackground].line.range.start, boundary)
            }
        }
    }

    private static func bridgeShortInterLineGaps(_ lines: inout [FlatLine], maxGap: Double) {
        guard lines.count > 1, maxGap > 0 else { return }
        let limit = min(maxGap, 3.5)
        for index in lines.indices.dropLast() {
            guard !lines[index].line.isBackground else { continue }
            var nextMain = index + 1
            while nextMain < lines.count, lines[nextMain].line.isBackground { nextMain += 1 }
            guard nextMain < lines.count else { continue }
            let end = lines[index].line.range.resolvedEnd
            let nextStart = lines[nextMain].line.range.start
            guard end.isFinite, nextStart.isFinite else { continue }
            let gap = nextStart - end
            if gap > 0, gap <= limit {
                lines[index].line.range.end = nextStart
            }
        }
    }

    private static func restore(_ lines: [FlatLine], into groups: inout [PreparedGroup], yields: Bool) {
        for item in lines {
            switch item.slot {
            case .main: groups[item.groupIndex].main = item.line
            case .background: groups[item.groupIndex].background = item.line
            }
        }
        guard yields else { return }
        // Use the next prepared cue, including lead-in. Never feed an extended
        // tail back into the next cue calculation or truncate a real duet.
        for i in groups.indices {
            guard let backing = groups[i].background else { continue }
            let next = i + 1 < groups.count ? groups[i + 1].range.start : .infinity
            let end = max(backing.range.start, min(next, backing.range.resolvedEnd))
            groups[i].background?.range.end = end
            groups[i].main.range.end = max(groups[i].range.resolvedEnd, end)
        }
    }
}
