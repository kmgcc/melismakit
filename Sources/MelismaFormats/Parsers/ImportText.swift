import Foundation

/// Bounded line iteration for text interchange formats. Input bytes are checked at the public boundary;
/// limits here also bound expanding one line into many groups or word tokens.
internal enum ImportText {
    static func eachLine(_ text: String, _ visit: (Substring) throws -> Void) throws {
        var rest = text[...]
        while !rest.isEmpty {
            try Task.checkCancellation()
            let end = rest.firstIndex(of: "\n") ?? rest.endIndex
            try visit(rest[..<end])
            if end == rest.endIndex { break }
            rest = rest[rest.index(after: end)...]
        }
    }

    struct Budget {
        private var remaining = 200_000
        private var expandedBytes = 16 * 1024 * 1024
        mutating func chargeBytes(_ count: Int, _ format: LyricsInputFormat) throws {
            guard count <= expandedBytes else { throw LyricsImportError.structureLimitExceeded(format) }
            expandedBytes -= count
        }
        mutating func use(_ count: Int, _ format: LyricsInputFormat) throws {
            guard count <= remaining else { throw LyricsImportError.structureLimitExceeded(format) }
            remaining -= count
        }
    }

    static func checkLine(_ line: Substring, _ format: LyricsInputFormat) throws {
        guard line.utf8.count <= 256 * 1024 else { throw LyricsImportError.structureLimitExceeded(format) }
    }
}
