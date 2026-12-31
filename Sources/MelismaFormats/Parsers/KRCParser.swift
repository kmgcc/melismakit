import Foundation
import MelismaModel

/// Parses the published text representation only. The protected binary envelope never enters a text decoder.
internal enum KRCParser {
    static let binarySignature = Data("krc1".utf8)
    private static let row = LyricsPattern(#"^\[([0-9]{1,10}),([0-9]{1,10})\](.*)$"#)
    private static let syllable = LyricsPattern(#"<([0-9]{1,10}),([0-9]{1,10}),[0-9]{1,10}>"#)

    private struct Languages: Decodable {
        struct Track: Decodable {
            var type: Int
            var lyricContent: [[String]]
        }
        var content: [Track]
    }

    static func parse(_ text: String) throws -> LyricsDocument {
        var document = LyricsDocument(groups: [])
        // A blank authored row still occupies a translation index. Some romanization tracks omit it.
        var rows: [Int?] = []
        var encoded: String?
        var warnings = Set<String>()
        var budget = ImportText.Budget()
        func warn(_ code: String, _ message: String) {
            guard warnings.insert(code).inserted else { return }
            document.diagnostics.append(.init(severity: .warning, code: code, message: message))
        }
        try ImportText.eachLine(text) { source in
            let raw = source.drop(while: { $0.isWhitespace })
            guard raw.first == "[" else { return }
            if raw.hasPrefix("[language:") {
                let header = raw.trimmingCharacters(in: .whitespaces)
                guard header.last == "]", header.utf8.count <= 1024 * 1024 else {
                    warn("krc.languageHeader", "Ignored an invalid or oversized language header.")
                    return
                }
                encoded = String(header.dropFirst(10).dropLast())
                return
            }
            try ImportText.checkLine(raw, .krc)
            let line = String(raw)
            guard let header = row.firstMatch(in: line),
                  let origin = UInt32(header[1]), let duration = UInt32(header[2]) else {
                if raw.dropFirst().first?.isNumber == true {
                    throw LyricsFormatError.malformedInput(.krc)
                }
                _ = LyricsTimestamp.extractMetadata(from: line, into: &document.metadata)
                return
            }
            try budget.use(1, .krc)
            let start = Double(origin) / 1000
            let range = LyricRange(start: start, end: (Double(origin) + Double(duration)) / 1000)
            var words: [LyricWord] = []
            var timing = range
            var timed = false
            for token in syllable.tokens(in: header[3]) {
                switch token {
                case .match(let parts):
                    guard let offset = UInt32(parts[1]), let length = UInt32(parts[2]) else {
                        throw LyricsFormatError.malformedInput(.krc)
                    }
                    let wordMs = Double(origin) + Double(offset)
                    timing = LyricRange(start: wordMs / 1000, end: (wordMs + Double(length)) / 1000)
                    timed = true
                case .text(let value):
                    // Angle brackets can also be literal text. Only a malformed timing-like tag is rejected.
                    if value.range(of: #"<[0-9]+,"#, options: .regularExpression) != nil {
                        throw LyricsFormatError.malformedInput(.krc)
                    }
                    try budget.use(1, .krc)
                    words.append(.init(text: value, range: timing))
                }
            }
            guard words.contains(where: { !$0.isWhitespaceOnly }) else {
                rows.append(nil)
                return
            }
            rows.append(document.groups.count)
            document.groups.append(.init(main: .init(range: range, words: words, isWordTimed: timed)))
        }
        if let encoded {
            guard let bytes = Data(base64Encoded: encoded),
                  let languages = try? JSONDecoder().decode(Languages.self, from: bytes),
                  languages.content.count <= 16 else {
                warn("krc.languageHeader", "Ignored malformed or oversized auxiliary language data.")
                return document
            }
            let nonempty = rows.compactMap { $0 }
            for track in languages.content where track.type == 0 || track.type == 1 {
                try Task.checkCancellation()
                let indices: [Int?]
                if track.lyricContent.count == rows.count { indices = rows }
                else if track.type == 0 && track.lyricContent.count == nonempty.count { indices = nonempty.map(Optional.some) }
                else {
                    warn("krc.layerRowCount", "Skipped a language track whose rows cannot be aligned without guessing.")
                    continue
                }
                for (index, pieces) in zip(indices, track.lyricContent) {
                    try Task.checkCancellation()
                    guard let index, !pieces.isEmpty else { continue }
                    if track.type == 1 {
                        let value = pieces.joined()
                        if !value.isEmpty { document.groups[index].main.translations.append(.init(text: value)) }
                    } else {
                        let primary = document.groups[index].main.words
                        guard pieces.count == primary.count else {
                            warn("krc.romanizationWordCount", "Skipped a romanization row with a different word count.")
                            continue
                        }
                        let words = zip(pieces, primary).map { LyricWord(text: $0.0, range: $0.1.range) }
                        if words.contains(where: { !$0.isWhitespaceOnly }) {
                            document.groups[index].main.romanizations.append(.init(words: words))
                        }
                    }
                }
            }
        }
        return document
    }
}
