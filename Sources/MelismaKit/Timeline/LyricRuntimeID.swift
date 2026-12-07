// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import Foundation
import MelismaModel

extension LyricRange {
    /// Internal closed-end view for rendering paths (never mutates source `LyricRange`).
    var resolvedEnd: Double {
        let safeStart = start.isFinite ? max(0, start) : 0
        if let end, end.isFinite {
            return max(safeStart, end)
        }
        return safeStart
    }

    /// Internal non-negative duration in seconds for rendering paths.
    var resolvedDuration: Double {
        let safeStart = start.isFinite ? max(0, start) : 0
        return max(0, resolvedEnd - safeStart)
    }
}

/// Deterministic, unique internal runtime identity assigned to each line and word upon installation.
///
/// - Preserves stability across repeated parses/installs of identical content.
/// - Disambiguates duplicate or missing `sourceID` values deterministically.
struct LyricRuntimeID: Equatable, Hashable, Sendable {
    let rawValue: String

    static func line(sourceID: String?, groupIndex: Int, isBackground: Bool, duplicateOrdinal: Int) -> Self {
        let role = isBackground ? "bg" : "main"
        if let sourceID, !sourceID.isEmpty {
            return duplicateOrdinal == 0
                ? Self(rawValue: "src:\(role):\(sourceID)")
                : Self(rawValue: "src:\(role):\(sourceID)#\(duplicateOrdinal)")
        }
        return Self(rawValue: "pos:\(groupIndex):\(role)")
    }

    static func word(lineID: LyricRuntimeID, sourceID: String?, wordIndex: Int, duplicateOrdinal: Int) -> Self {
        if let sourceID, !sourceID.isEmpty {
            return duplicateOrdinal == 0
                ? Self(rawValue: "\(lineID.rawValue)/w:\(sourceID)")
                : Self(rawValue: "\(lineID.rawValue)/w:\(sourceID)#\(duplicateOrdinal)")
        }
        return Self(rawValue: "\(lineID.rawValue)/i:\(wordIndex)")
    }
}

/// Deterministic ID allocator scoped to one installed document.
struct LyricRuntimeIDAllocator {
    private var lineCounts: [String: Int] = [:]

    mutating func assignLineID(sourceID: String?, groupIndex: Int, isBackground: Bool) -> LyricRuntimeID {
        let role = isBackground ? "bg" : "main"
        let key = "\(role):\(sourceID ?? "")"
        let ordinal = lineCounts[key, default: 0]
        if let sourceID, !sourceID.isEmpty {
            lineCounts[key] = ordinal + 1
        }
        return .line(sourceID: sourceID, groupIndex: groupIndex, isBackground: isBackground, duplicateOrdinal: ordinal)
    }

    mutating func assignWordIDs(for line: LyricLine, lineID: LyricRuntimeID) -> [LyricRuntimeID] {
        var wordCounts: [String: Int] = [:]
        return line.words.enumerated().map { idx, word in
            let sid = word.sourceID
            let ordinal: Int
            if let sid, !sid.isEmpty {
                ordinal = wordCounts[sid, default: 0]
                wordCounts[sid] = ordinal + 1
            } else {
                ordinal = 0
            }
            return .word(lineID: lineID, sourceID: sid, wordIndex: idx, duplicateOrdinal: ordinal)
        }
    }
}
