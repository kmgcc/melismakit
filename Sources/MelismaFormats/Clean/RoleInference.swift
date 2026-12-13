import Foundation
import MelismaModel

/// Heuristic vocal role inference (multi-speaker duet prefixes and round-bracket background/duet annotations).
internal enum RoleInference {
    private static let chorusLabels: Set<String> = [
        "合", "合唱", "齐唱", "众", "all", "both", "chorus", "together",
    ]
    private static let invalidLabelChars = CharacterSet(
        charactersIn: ",，。?？!！、/@()（）[]【】「」『』《》\"'"
    )
    private static let nonVocalNotes: Set<String> = [
        "间奏", "前奏", "尾奏", "过门", "音乐", "纯音乐",
        "music", "instrumental", "interlude", "intro", "outro", "solo",
    ]

    private struct SpeakerPrefixMatch {
        var key: String
        var isChorus: Bool
        var isStandalone: Bool
    }

    // MARK: - Multi-Speaker Duet Prefix Inference

    /// Detects multi-speaker prefixes (e.g. `男：/女：/合：`, `Jay：/aMEI：`) and maps speakers to `v1`/`v2`.
    /// Requires at least 2 distinct valid non-credit speaker labels across the document.
    internal static func applySpeakerDuet(
        to groups: [LyricGroup]
    ) -> (groups: [LyricGroup], removed: [LyricsRemovedLineRecord], inferredDuetCount: Int) {
        // Don't overwrite authored agents or duet flags with labels inferred from punctuation.
        guard !groups.contains(where: { !$0.main.agent.isEmpty || $0.main.isDuet }) else {
            return (groups, [], 0)
        }
        let matches = groups.map { parseSpeakerPrefix(from: $0.main) }
        let distinctKeys = Set(matches.compactMap { $0?.key })
        guard distinctKeys.count >= 2 else {
            return (groups, [], 0)
        }

        var soloSpeakerOrder: [String] = []
        var currentIsDuet = false
        var output: [LyricGroup] = []
        output.reserveCapacity(groups.count)
        var removed: [LyricsRemovedLineRecord] = []
        var inferredDuetCount = 0

        for (index, group) in groups.enumerated() {
            if let match = matches[index] {
                if match.isChorus {
                    currentIsDuet = false
                } else if let existingIndex = soloSpeakerOrder.firstIndex(of: match.key) {
                    currentIsDuet = (existingIndex % 2 == 1)
                } else {
                    let newIndex = soloSpeakerOrder.count
                    soloSpeakerOrder.append(match.key)
                    currentIsDuet = (newIndex % 2 == 1)
                }

                if match.isStandalone {
                    removed.append(LyricsRemovedLineRecord(
                        originalIndex: index,
                        startTime: group.main.range.start,
                        text: group.main.text.trimmingCharacters(in: .whitespacesAndNewlines),
                        reason: .standaloneSpeakerLabel
                    ))
                    continue
                }

                let strippedWords = strippingSpeakerPrefix(from: group.main.words)
                guard !strippedWords.isEmpty else { continue }
                var updated = group
                updated.main.words = strippedWords
                if currentIsDuet && !updated.main.isDuet {
                    inferredDuetCount += 1
                }
                updated.main.isDuet = currentIsDuet
                updated.main.agent = currentIsDuet ? "v2" : "v1"
                if updated.background != nil {
                    updated.background?.isDuet = currentIsDuet
                    updated.background?.agent = updated.main.agent
                }
                output.append(updated)
            } else {
                var updated = group
                if currentIsDuet && !updated.main.isDuet {
                    inferredDuetCount += 1
                }
                updated.main.isDuet = currentIsDuet
                updated.main.agent = currentIsDuet ? "v2" : "v1"
                if updated.background != nil {
                    updated.background?.isDuet = currentIsDuet
                    updated.background?.agent = updated.main.agent
                }
                output.append(updated)
            }
        }

        guard !output.isEmpty else {
            return (groups, [], 0)
        }
        return (output, removed, inferredDuetCount)
    }

    static func hasSpeakerPrefix(_ line: LyricLine) -> Bool {
        parseSpeakerPrefix(from: line) != nil
    }

    private static func parseSpeakerPrefix(from line: LyricLine) -> SpeakerPrefixMatch? {
        let fullText = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colonIndex = fullText.firstIndex(where: { $0 == ":" || $0 == "：" }) else {
            return nil
        }

        let rawLabel = String(fullText[..<colonIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...12).contains(rawLabel.count) else { return nil }
        guard rawLabel.rangeOfCharacter(from: invalidLabelChars) == nil else { return nil }
        guard !rawLabel.allSatisfy(\.isNumber) else { return nil }
        guard !CreditLineRules.isCreditSpeakerLabel(rawLabel) else { return nil }

        let afterColon = fullText[fullText.index(after: colonIndex)...]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let key = rawLabel.lowercased()
        return SpeakerPrefixMatch(
            key: key,
            isChorus: chorusLabels.contains(key),
            isStandalone: afterColon.isEmpty
        )
    }

    private static func strippingSpeakerPrefix(from words: [LyricWord]) -> [LyricWord] {
        var result: [LyricWord] = []
        var foundColon = false

        for word in words {
            if !foundColon {
                if let colonIndex = word.text.firstIndex(where: { $0 == ":" || $0 == "：" }) {
                    foundColon = true
                    let remainder = String(word.text[word.text.index(after: colonIndex)...])
                        .trimmingCharacters(in: .whitespaces)
                    if !remainder.isEmpty {
                        var updated = word
                        updated.text = remainder
                        result.append(updated)
                    }
                }
            } else {
                var updated = word
                if result.isEmpty {
                    updated.text = updated.text.trimmingCharacters(in: .whitespaces)
                }
                if !updated.text.isEmpty {
                    result.append(updated)
                }
            }
        }
        return result
    }

    // MARK: - Bracket Background & Duet Inference

    internal static func applyBracketInference(
        to groups: [LyricGroup],
        inferBackground: Bool,
        inferDuet: Bool
    ) -> (groups: [LyricGroup], inferredDuetCount: Int, inferredBackgroundCount: Int) {
        guard inferBackground || inferDuet else {
            return (groups, 0, 0)
        }

        var output: [LyricGroup] = []
        output.reserveCapacity(groups.count)
        var duetCount = 0
        var bgCount = 0

        for var group in groups {
            let fullText = group.main.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !fullText.isEmpty else {
                output.append(group)
                continue
            }

            // 1. Whole-line round brackets -> duet (`isDuet = true`, `agent = "v2"`).
            if isWholeLineRoundBracketed(fullText) {
                if inferDuet, group.main.agent.isEmpty, !group.main.isBackground {
                    let inner = String(fullText.dropFirst().dropLast())
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !inner.isEmpty,
                       !isNonVocalBracketNote(inner),
                       !isSingleCJKCharacter(inner) {
                        let stripped = strippingOuterRoundBrackets(from: group.main.words)
                        if !stripped.isEmpty {
                            group.main.words = stripped
                            if !group.main.isDuet {
                                duetCount += 1
                            }
                            group.main.isDuet = true
                            group.main.agent = "v2"
                        }
                    }
                }
                output.append(group)
                continue
            }

            // 2. Inline round brackets -> split into `group.background`.
            if inferBackground,
               group.background == nil,
               fullText.contains(where: isOpeningRoundBracket),
               fullText.contains(where: isClosingRoundBracket),
               let split = splitInlineBracketBackground(from: group.main) {
                group.main = split.main
                var background = split.background
                // Also split trailing parentheticals from any translations already present on main.
                if !group.main.translations.isEmpty {
                    var updatedMainTranslations: [LyricTextLayer] = []
                    for layer in group.main.translations {
                        guard !layer.isWordTimed else {
                            updatedMainTranslations.append(layer)
                            continue
                        }
                        let parts = splitTrailingParenthetical(layer.text)
                        if !parts.main.isEmpty {
                            updatedMainTranslations.append(LyricTextLayer(language: layer.language, text: parts.main))
                        }
                        if let bgTrans = parts.background, !bgTrans.isEmpty {
                            background.translations.append(LyricTextLayer(language: layer.language, text: bgTrans))
                        }
                    }
                    group.main.translations = updatedMainTranslations
                }
                group.background = background
                bgCount += 1
            }

            output.append(group)
        }

        return (output, duetCount, bgCount)
    }

    /// Splits a trailing parenthetical clause such as `"Main translation (background)"` into main + background parts.
    internal static func splitTrailingParenthetical(_ text: String) -> (main: String, background: String?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last, isClosingRoundBracket(last) else {
            return (trimmed, nil)
        }

        var depth = 0
        var openIndex: String.Index?
        for idx in trimmed.indices.reversed() {
            let ch = trimmed[idx]
            if isClosingRoundBracket(ch) {
                depth += 1
            } else if isOpeningRoundBracket(ch) {
                depth -= 1
                if depth == 0 {
                    openIndex = idx
                    break
                }
            }
        }

        guard let openIndex, openIndex > trimmed.startIndex else {
            return (trimmed, nil)
        }

        let mainPart = String(trimmed[..<openIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        let bgStart = trimmed.index(after: openIndex)
        let bgEnd = trimmed.index(before: trimmed.endIndex)
        let bgPart = String(trimmed[bgStart..<bgEnd]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !mainPart.isEmpty, !bgPart.isEmpty else {
            return (trimmed, nil)
        }
        return (mainPart, bgPart)
    }

    // MARK: - Bracket Tokenization & Guardrails

    private static func isOpeningRoundBracket(_ ch: Character) -> Bool {
        ch == "(" || ch == "（"
    }

    private static func isClosingRoundBracket(_ ch: Character) -> Bool {
        ch == ")" || ch == "）"
    }

    private static func isWholeLineRoundBracketed(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3,
              let first = trimmed.first, isOpeningRoundBracket(first),
              let last = trimmed.last, isClosingRoundBracket(last) else {
            return false
        }

        var depth = 0
        for (offset, ch) in trimmed.enumerated() {
            if isOpeningRoundBracket(ch) {
                depth += 1
            } else if isClosingRoundBracket(ch) {
                depth -= 1
                if depth == 0 && offset < trimmed.count - 1 {
                    return false
                }
                if depth < 0 {
                    return false
                }
            }
        }
        return depth == 0
    }

    private static func isNonVocalBracketNote(_ innerText: String) -> Bool {
        let normalized = innerText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return nonVocalNotes.contains(normalized)
    }

    private static func isSingleCJKCharacter(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 1, let scalar = trimmed.unicodeScalars.first else { return false }
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v)
            || (0x3400...0x4DBF).contains(v)
            || (0x3040...0x30FF).contains(v)
    }

    private static func strippingOuterRoundBrackets(from words: [LyricWord]) -> [LyricWord] {
        var result = words
        for idx in result.indices where !result[idx].isWhitespaceOnly {
            var text = result[idx].text
            if let openPos = text.firstIndex(where: { !$0.isWhitespace }),
               isOpeningRoundBracket(text[openPos]) {
                text.remove(at: openPos)
                let trimmed = text.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty {
                    result.remove(at: idx)
                } else {
                    result[idx].text = text
                }
            }
            break
        }
        for idx in result.indices.reversed() where !result[idx].isWhitespaceOnly {
            var text = result[idx].text
            if let closePos = text.lastIndex(where: { !$0.isWhitespace }),
               isClosingRoundBracket(text[closePos]) {
                text.remove(at: closePos)
                let trimmed = text.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty {
                    result.remove(at: idx)
                } else {
                    result[idx].text = text
                }
            }
            break
        }
        while result.first?.isHorizontalSpacing == true { result.removeFirst() }
        while result.last?.isHorizontalSpacing == true { result.removeLast() }
        if !result.isEmpty {
            while result[0].text.first == " " || result[0].text.first == "\t" {
                result[0].text.removeFirst()
            }
            let last = result.count - 1
            while result[last].text.last == " " || result[last].text.last == "\t" {
                result[last].text.removeLast()
            }
        }
        return result.filter { !$0.text.isEmpty }
    }

    private enum BracketToken {
        case open(LyricWord, Character)
        case close(LyricWord, Character)
        case text(LyricWord)
    }

    private static func tokenizeBrackets(in words: [LyricWord]) -> [BracketToken] {
        var tokens: [BracketToken] = []
        for word in words {
            var buffer = ""
            func flush() {
                guard !buffer.isEmpty else { return }
                var piece = word
                piece.text = buffer
                tokens.append(.text(piece))
                buffer = ""
            }
            for ch in word.text {
                if isOpeningRoundBracket(ch) {
                    flush()
                    tokens.append(.open(word, ch))
                } else if isClosingRoundBracket(ch) {
                    flush()
                    tokens.append(.close(word, ch))
                } else {
                    buffer.append(ch)
                }
            }
            flush()
        }
        return tokens
    }

    private static func splitInlineBracketBackground(
        from line: LyricLine
    ) -> (main: LyricLine, background: LyricLine)? {
        let tokens = tokenizeBrackets(in: line.words)
        var mainWords: [LyricWord] = []
        var bgGroups: [[LyricWord]] = []
        var pendingOpen: (word: LyricWord, char: Character)?
        var pendingInner: [LyricWord] = []

        func restorePendingToMain() {
            if let open = pendingOpen {
                var openWord = open.word
                openWord.text = String(open.char)
                mainWords.append(openWord)
            }
            mainWords.append(contentsOf: pendingInner)
            pendingOpen = nil
            pendingInner = []
        }

        for token in tokens {
            switch token {
            case .open(let word, let ch):
                if pendingOpen != nil {
                    restorePendingToMain()
                }
                pendingOpen = (word, ch)
                pendingInner = []
            case .close(let word, let ch):
                guard let open = pendingOpen else {
                    var closeWord = word
                    closeWord.text = String(ch)
                    mainWords.append(closeWord)
                    continue
                }
                let innerText = pendingInner.map(\.text).joined()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if innerText.isEmpty || isSingleCJKCharacter(innerText) || isNonVocalBracketNote(innerText) {
                    var openWord = open.word
                    openWord.text = String(open.char)
                    var closeWord = word
                    closeWord.text = String(ch)
                    mainWords.append(openWord)
                    mainWords.append(contentsOf: pendingInner)
                    mainWords.append(closeWord)
                } else {
                    bgGroups.append(cleanEdgeSpaces(pendingInner))
                    if let lastIdx = mainWords.indices.last,
                       !mainWords[lastIdx].text.hasSuffix(" ") {
                        mainWords[lastIdx].text.append(" ")
                    }
                }
                pendingOpen = nil
                pendingInner = []
            case .text(let word):
                if pendingOpen != nil {
                    pendingInner.append(word)
                } else {
                    mainWords.append(word)
                }
            }
        }

        if pendingOpen != nil {
            restorePendingToMain()
        }

        let cleanedMain = cleanEdgeSpaces(mainWords)
        guard !cleanedMain.isEmpty, !bgGroups.isEmpty else {
            return nil
        }

        var flattenedBG: [LyricWord] = []
        for (idx, group) in bgGroups.enumerated() {
            if idx > 0, let lastIdx = flattenedBG.indices.last, !flattenedBG[lastIdx].text.hasSuffix(" ") {
                flattenedBG[lastIdx].text.append(" ")
            }
            flattenedBG.append(contentsOf: group)
        }
        flattenedBG = cleanEdgeSpaces(flattenedBG)
        guard !flattenedBG.isEmpty else { return nil }

        let bgStart = flattenedBG.map(\.range.start).min() ?? line.range.start
        let bgEnds = flattenedBG.compactMap(\.range.end)
        let bgEnd: Double? = bgEnds.isEmpty ? line.range.end : bgEnds.max()

        var updatedMain = line
        updatedMain.words = cleanedMain

        let background = LyricLine(
            sourceID: line.sourceID.map { "\($0)-bg" },
            range: LyricRange(start: bgStart, end: bgEnd),
            words: flattenedBG,
            isWordTimed: line.isWordTimed && flattenedBG.count > 1,
            isBackground: true,
            isDuet: line.isDuet,
            agent: line.agent,
            language: line.language,
            songPart: line.songPart,
            blockIndex: line.blockIndex,
            isEndEstimated: line.isEndEstimated
        )
        return (updatedMain, background)
    }

    private static func cleanEdgeSpaces(_ words: [LyricWord]) -> [LyricWord] {
        var result = words.filter { !$0.text.isEmpty }
        while result.first?.isHorizontalSpacing == true { result.removeFirst() }
        while result.last?.isHorizontalSpacing == true { result.removeLast() }
        if !result.isEmpty {
            while result[0].text.first == " " || result[0].text.first == "\t" {
                result[0].text.removeFirst()
            }
            let last = result.count - 1
            while result[last].text.last == " " || result[last].text.last == "\t" {
                result[last].text.removeLast()
            }
        }
        // Collapse double horizontal spaces across adjacent words.
        if result.count > 1 {
            for i in 0..<(result.count - 1) {
                if result[i].text.hasSuffix(" ") && result[i + 1].text.hasPrefix(" ") {
                    while result[i + 1].text.first == " " {
                        result[i + 1].text.removeFirst()
                    }
                }
            }
        }
        return result.filter { !$0.text.isEmpty }
    }
}
