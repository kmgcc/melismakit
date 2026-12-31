import Foundation
import MelismaModel

/// Explicit Salt Player profile. Its same-time and untagged translation rules are deliberately
/// not applied to ordinary LRC: those files can use the same timestamp for two different singers.
internal enum SPLParser {
    private static let time = #"[0-9]{1,3}:[0-9]{1,2}(?:\.[0-9]{1,6})?"#
    private static let tags = LyricsPattern(#"\[("# + time + #")\]|<("# + time + #")>"#)
    private static let field = LyricsPattern(#"^[A-Za-z][A-Za-z0-9_-]*:[A-Za-z0-9+/]+={0,2}$"#)
    private static let awlrcFields: Set<String> = ["lrc", "awlrc", "tlrc", "rlrc"]

    private static func isCompatibilityField(_ line: String) -> Bool {
        guard line.prefix(7).lowercased() == "[awlrc:", line.last == "]" else { return false }
        var recognized = false
        for part in line.dropFirst(7).dropLast().split(separator: ",", omittingEmptySubsequences: false) {
            guard field.matches(String(part)), let colon = part.firstIndex(of: ":") else { return false }
            if awlrcFields.contains(part[..<colon].lowercased()) { recognized = true }
        }
        return recognized
    }

    static func parse(_ text: String) throws -> LyricsDocument {
        var groups: [LyricGroup] = []
        var metadata: [String: [String]] = [:]
        var byStart: [Double: Int] = [:], adjacent: [Int] = []
        var budget = ImportText.Budget()
        var closeTargets = Set<Int>()

        func close(_ i: Int, at time: Double, implicit: Bool) {
            guard groups[i].main.range.end == nil, time >= groups[i].main.range.start else { return }
            groups[i].main.range.end = time
            groups[i].main.isEndEstimated = implicit
            let range = groups[i].main.range
            let clipped = fit(groups[i].main.words, to: range)
            groups[i].main.words = clipped.words
            if clipped.droppedMarker {
                groups[i].main.isWordTimed = clipped.words.count > 1 || (clipped.words.first?.range.start ?? range.start) > range.start
            }
        }
        try ImportText.eachLine(text) { source in
            try ImportText.checkLine(source, .spl)
            let line = source.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { adjacent.removeAll(); closeTargets.removeAll(); return }
            if isCompatibilityField(line) { return }
            if LyricsTimestamp.extractMetadata(from: line, into: &metadata) { adjacent.removeAll(); closeTargets.removeAll(); return }
            let tokens = tags.tokens(in: line)
            var starts: [Double] = []
            var bodyStart = 0
            while bodyStart < tokens.count, case let .match(m) = tokens[bodyStart],
                  !m[1].isEmpty, let time = LyricsTimestamp.seconds(from: m[1]) {
                starts.append(time)
                bodyStart += 1
            }
            guard !starts.isEmpty else {
                // Leading clock-like but invalid stamps are malformed input, not translations.
                if line.first == "[", line.dropFirst().first?.isNumber == true { adjacent.removeAll(); closeTargets.removeAll(); return }
                try budget.use(adjacent.count, .spl)
                for index in adjacent {
                    try budget.chargeBytes(line.utf8.count, .spl)
                    groups[index].main.translations.append(.init(text: line))
                }
                return
            }
            if bodyStart == tokens.count {
                for i in closeTargets { close(i, at: starts[0], implicit: false) }
                closeTargets.removeAll()
                adjacent.removeAll()
                return
            }
            let previousCloseTargets = closeTargets
            closeTargets.removeAll(keepingCapacity: true)
            adjacent.removeAll(keepingCapacity: true)
            let body = tokens[bodyStart...]
            let payloadBytes = body.reduce(0) { sum, token in
                if case .text(let value) = token { return sum + value.utf8.count }
                return sum
            }
            var seen = Set<Double>()
            for start in starts where seen.insert(start).inserted {
                try Task.checkCancellation()
                // Bound repeated leading stamps times inline tokens, not just the raw file size.
                try budget.use(body.count + 1, .spl)
                try budget.chargeBytes(payloadBytes, .spl)
                guard let main = makeLine(start: start, body: body) else { continue }
                if let i = byStart[start] {
                    let layer = main.isWordTimed ? LyricTextLayer(words: main.words) : LyricTextLayer(text: main.text)
                    groups[i].main.translations.append(layer)
                    adjacent.append(i)
                    // A detached translation cannot extend its original main line.
                    if previousCloseTargets.contains(i) { closeTargets.insert(i) }
                } else {
                    byStart[start] = groups.count
                    adjacent.append(groups.count)
                    closeTargets.insert(groups.count)
                    groups.append(.init(main: main))
                }
            }
        }
        let starts = byStart.keys.sorted()
        for (start, next) in zip(starts, starts.dropFirst()) {
            if let index = byStart[start] { close(index, at: next, implicit: true) }
        }
        // A translation can follow its main row, even after that row has already closed.
        // Wait until all explicit and implicit ends are known; fit each layer exactly once.
        for i in groups.indices {
            try Task.checkCancellation()
            let range = groups[i].main.range
            guard range.end != nil else { continue }
            for j in groups[i].main.translations.indices {
                if case .timed(let words) = groups[i].main.translations[j].content {
                    groups[i].main.translations[j].content = .timed(fit(words, to: range).words)
                }
            }
        }
        return LyricsDocument(groups: groups, metadata: metadata)
    }

    /// Ignore out-of-line word *markers*, never the text that followed them. Preserve an
    /// authored shorter layer end, and close an open last word at the main line's boundary.
    private static func fit(_ source: [LyricWord], to range: LyricRange) -> (words: [LyricWord], droppedMarker: Bool) {
        guard let end = range.end, !source.isEmpty else { return (source, false) }
        var words = source
        let cutoff = words.firstIndex { $0.range.start >= end }
        if let cutoff {
            let tail = words[cutoff...].map(\.text).joined()
            words.removeSubrange(cutoff...)
            if words.isEmpty {
                words.append(.init(text: tail, range: range))
            } else {
                words[words.count - 1].text += tail
            }
        }
        let last = words.count - 1
        words[last].range.end = min(words[last].range.end ?? end, end)
        return (words, cutoff != nil)
    }

    private static func makeLine(start: Double, body: ArraySlice<LyricsPattern.Token>) -> LyricLine? {
        func time(_ fields: [String]) -> Double? {
            LyricsTimestamp.seconds(from: fields[1].isEmpty ? fields[2] : fields[1])
        }
        let end: Double?
        if case let .match(fields)? = body.last, let value = time(fields), value >= start { end = value }
        else { end = nil }
        var words: [LyricWord] = [], current = start, pending = ""
        for token in body {
            switch token {
            case .text(let run): pending.append(run)
            case .match(let fields):
                guard let t = time(fields), t > current, end.map({ t <= $0 }) ?? true else { continue }
                if !pending.isEmpty {
                    words.append(.init(text: pending, range: .init(start: current, end: t)))
                    pending = ""
                }
                current = t
            }
        }
        if !pending.isEmpty { words.append(.init(text: pending, range: .init(start: current, end: end))) }
        guard let first = words.first else { return nil }
        return .init(range: .init(start: start, end: end), words: words,
                     isWordTimed: words.count > 1 || first.range.start > start)
    }
}
