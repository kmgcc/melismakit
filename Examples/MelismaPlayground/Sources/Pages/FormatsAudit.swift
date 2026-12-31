import Foundation
import MelismaFormats

enum FormatMark: String, CaseIterable, Sendable {
    case removed = "移除"
    case overlap = "修复重叠"
    case translation = "转为译文"
    case background = "伴唱"
    case duet = "对唱"
    case estimated = "估算结束"
    case interlude = "留出间奏"
    case open = "结束未知"
    case offset = "时间偏移"

    var localizedTitle: String {
        switch self {
        case .removed: return String(localized: "移除")
        case .overlap: return String(localized: "修复重叠")
        case .translation: return String(localized: "转为译文")
        case .background: return String(localized: "伴唱")
        case .duet: return String(localized: "对唱")
        case .estimated: return String(localized: "估算结束")
        case .interlude: return String(localized: "留出间奏")
        case .open: return String(localized: "结束未知")
        case .offset: return String(localized: "时间偏移")
        }
    }
}

struct FormatsAudit: Sendable {
    var result: LyricsPipelineResult
    var marks: [Int: Set<FormatMark>] = [:]
    var ranges: [NSRange] = []
    var offsetTag: NSRange?
    var sourceMapped: Bool = false

    init(_ text: String, configuration: LyricsPipelineConfiguration, formatHint: LyricsInputFormat? = nil) throws {
        var indexed = try LyricsImporter(
            format: formatHint ?? configuration.parse.format.map(LyricsInputFormat.init),
            ttmlProfile: configuration.parse.ttmlProfile, maxInputBytes: configuration.parse.maxInputBytes
        ).parse(text)
        let original = indexed.document.groups
        // Use temporary identities on this copy only. Timestamps and text are
        // neither unique nor stable through sorting, offsets and vocal inference.
        for i in original.indices {
            indexed.document.groups[i].main.sourceID = String(i)
            indexed.document.groups[i].background?.sourceID = "\(i)-bg"
        }
        result = try LyricsPipeline(configuration).process(imported: indexed)
        let repair = result.repairReport
        let clean = result.cleanReport
        let offset = repair.appliedOffsetSeconds
        var surviving = Set<Int>()
        var translations: [Double: Set<String>] = [:]
        // Only a truncated line is estimated before the close-open-lines pass.
        var truncated = Set<String>()
        var backgrounds: [String] = []
        if clean.truncatedInterludeLineCount > 0 {
            var probe = configuration
            probe.repair.closeOpenLines = false
            let groups = try LyricsPipeline(probe).process(imported: indexed).document.groups
            truncated = Set(groups.compactMap { $0.main.isEndEstimated ? $0.main.sourceID : nil })
        }
        for i in result.document.groups.indices {
            var group = result.document.groups[i]
            guard let tag = group.main.sourceID, let index = Int(tag) else { continue }
            surviving.insert(index)
            let old = original[index].main
            let line = group.main
            if line.range.isOpen { marks[index, default: []].insert(.open) }
            if line.isBackground {
                backgrounds.append(line.text)
                if !old.isBackground { marks[index, default: []].insert(.background) }
            }
            if line.isEndEstimated { marks[index, default: []].insert(.estimated) }
            if truncated.contains(tag) { marks[index, default: []].insert(.interlude) }
            if line.isDuet != old.isDuet || line.agent != old.agent {
                marks[index, default: []].insert(.duet)
            }
            if repair.fixedOverlapCount > 0 && Self.shortenedWord(old, line, offset) {
                marks[index, default: []].insert(.overlap)
            }
            if line.translations.count > old.translations.count {
                let key = (line.range.start * 1000).rounded()
                translations[key, default: []].formUnion(line.translations.dropFirst(old.translations.count).map(\.text))
            }
            if line.romanizations.count > old.romanizations.count {
                let key = (line.range.start * 1000).rounded()
                translations[key, default: []].formUnion(line.romanizations.dropFirst(old.romanizations.count).map(\.text))
            }
            group.main.sourceID = old.sourceID
            if var bg = group.background {
                backgrounds.append(bg.text)
                if let id = bg.sourceID.flatMap(Int.init) {
                    surviving.insert(id)
                    marks[id, default: []].insert(.background)
                    bg.sourceID = original[id].main.sourceID
                } else if let previous = original[index].background {
                    if repair.fixedOverlapCount > 0 && Self.shortenedWord(previous, bg, offset) {
                        marks[index, default: []].insert(.overlap)
                    }
                    bg.sourceID = previous.sourceID
                } else {
                    marks[index, default: []].insert(.background)
                    bg.sourceID = old.sourceID.map { "\($0)-bg" }
                }
                group.background = bg
            }
            result.document.groups[i] = group
        }
        for i in original.indices {
            let line = original[i].main
            if offset != 0 { marks[i, default: []].insert(.offset) }
            guard !surviving.contains(i) else { continue }
            let key = (max(0, line.range.start - offset) * 1000).rounded()
            let folded = translations[key]?.contains(line.text.trimmingCharacters(in: .whitespacesAndNewlines)) == true
            // The closing half of a split bracket lives on at the end of a joined background line.
            let half = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let joined = half.count > 1 && (half.hasSuffix(")") || half.hasSuffix("）"))
                && backgrounds.contains { $0.hasSuffix(" " + half.dropLast().trimmingCharacters(in: .whitespaces)) }
            marks[i, default: []].insert(folded ? .translation : joined ? .background : .removed)
        }

        let source = text as NSString
        if offset != 0 {
            let tag = source.range(of: #"(?i)\[offset\s*:[^\]]+\]"#, options: .regularExpression)
            if tag.location != NSNotFound { offsetTag = tag }
        }
        ranges = Self.sourceRanges(source, format: indexed.format)
        sourceMapped = ranges.count == original.count
    }

    private static func shortenedWord(_ before: LyricLine, _ after: LyricLine, _ offset: Double) -> Bool {
        guard before.isWordTimed else { return false }
        return zip(before.words, after.words).contains { a, b in
            guard let end = a.range.end, let newEnd = b.range.end else { return false }
            return abs(max(0, a.range.start - offset) - b.range.start) < 0.0001 && newEnd < end - offset - 0.0001
        }
    }

    // Associate raw groups with UTF-16 editor ranges before any transformations.
    // A single timestamp-only terminator yields no group; repeated tags can yield several.
    private static func sourceRanges(_ source: NSString, format: LyricsInputFormat) -> [NSRange] {
        // Block subtitles and non-adjacent SPL translations cannot be mapped by reparsing each
        // physical line. Disable source highlighting rather than pointing to the wrong input.
        if [.srt, .webVTT, .spl].contains(format) { return [] }
        if format.legacyFormat == .ttml {
            let pattern = #"(?s)<(?:[\w.-]+:)?p(?=[\s>])[^>]*?(?:/>|>.*?</(?:[\w.-]+:)?p\s*>)"#
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
            return regex.matches(in: source as String, range: NSRange(location: 0, length: source.length)).map(\.range)
        }
        var ranges = [NSRange]()
        var current: LyricsInputFormat? = format.legacyFormat == .lqe ? nil : format
        var start = 0
        while start < source.length {
            var end = 0, next = 0
            source.getLineStart(nil, end: &next, contentsEnd: &end, for: NSRange(location: start, length: 0))
            let range = NSRange(location: start, length: end - start)
            start = next
            guard range.length > 0 else { continue }
            let line = source.substring(with: range)
            if format.legacyFormat == .lqe {
                let header = line.trimmingCharacters(in: .whitespaces).lowercased()
                if header.hasPrefix("[lyrics:") {
                    current = header.contains("format@lrc") ? .init(.lrc) : .init(.lys)
                    continue
                }
                if header.hasPrefix("[translation:") || header.hasPrefix("[pronunciation:") { current = nil }
            }
            guard let current, let parsed = try? LyricsImporter(format: current).parse(line) else { continue }
            ranges.append(contentsOf: repeatElement(range, count: parsed.document.groups.count))
        }
        return ranges
    }

    func highlights(filter: FormatMark?) -> [SourceHighlight] {
        guard sourceMapped else { return [] }
        var byRange: [NSRange: Set<FormatMark>] = [:]
        for (index, kinds) in marks { byRange[ranges[index], default: []].formUnion(kinds) }
        if let offsetTag { byRange[offsetTag] = [.offset] }
        return byRange.compactMap { range, kinds in
            guard let kind = filter ?? FormatMark.allCases.first(where: kinds.contains), kinds.contains(kind) else { return nil }
            return SourceHighlight(range: range, kind: kind)
        }.sorted { $0.range.location < $1.range.location }
    }
}

struct SourceHighlight: Equatable, Sendable {
    let range: NSRange
    let kind: FormatMark
}
