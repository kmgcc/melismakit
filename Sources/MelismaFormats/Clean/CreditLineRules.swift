import Foundation
import MelismaModel

/// Unified AST-level credit, copyright, watermark, and intro title-header detection rules.
///
/// Operates directly on `MelismaModel.LyricGroup` / `LyricLine` across all lyric formats
/// (TTML, LRC, LRC-A2, YRC, QRC, LYS, LYL, LQE) with precompiled static regular expressions.
internal enum CreditLineRules {
    // MARK: - Static Keyword & Field Tables

    private static let strictSubstrings: [String] = [
        "作词：", "作曲：", "编曲：", "制作：", "录音：", "混音：",
        "发行：", "出品：", "母带：", "监制：", "制作人：", "和声：",
        "统筹：", "企划：", "封面：", "SP：", "OP：", "填词：", "谱曲：",
        "作词:", "作曲:", "编曲:", "制作:", "录音:", "混音:",
        "发行:", "出品:", "母带:", "监制:", "制作人:", "和声:",
        "统筹:", "企划:", "封面:", "SP:", "OP:", "填词:", "谱曲:",
        "Lyrics:", "Music:", "Composer:", "Arrangement:", "Arranger:", "Producer:",
        "Recording:", "Mixing:", "Mastering:", "Engineer:", "Publisher:",
        "Promotion:", "Coordinator:", "Supervisor:", "Commissioner:",
        "版权", "版权所有", "未经许可", "不得翻唱", "不得使用",
        "文曲大模型", "歌词翻译由", "翻译由", "翻译水平有限",
        "授权网易云", "授权QQ音乐", "授权酷狗",
        "QQ音乐", "网易云音乐", "酷狗", "酷我", "tool:",
        "TME享有本翻译作品的著作权",
        "（原唱", "(原唱",
        "@", "©",
    ]

    private static let strictASCIIWords: [String] = [
        "TME", "Studio", "Records", "Label", "Copyright",
    ]

    private static let conservativeSubstrings: [String] = [
        "版权", "版权所有", "未经许可", "不得翻唱", "不得使用",
        "翻译水平有限", "授权网易云", "授权QQ音乐", "授权酷狗",
        "QQ音乐", "网易云音乐", "酷狗", "酷我", "tool:",
        "（原唱", "(原唱",
    ]

    private static let conservativeASCIIWords: [String] = [
        "TME",
    ]

    private static let bareConservativeInfoFields: Set<String> = [
        "Dario", "吉他", "出品", "制作", "发行", "OP", "SP", "词", "曲",
        "作词", "作曲", "填词", "谱曲", "编曲", "录音", "混音", "母带", "监制", "制作人",
        "和声", "统筹", "企划", "封面", "厂牌", "插画", "经纪人",
    ]

    private static let infoFieldNames: [String] = [
        "Dario", "吉他", "木吉他", "电吉他", "钢弦吉他", "民谣吉他", "贝斯", "贝司", "低音提琴",
        "鼓", "鼓组", "架子鼓", "打击乐", "卡宏", "卡宏鼓",
        "键盘", "钢琴", "电钢琴", "合成器", "笛子", "箫", "古筝", "二胡", "琵琶", "唢呐",
        "萨克斯", "小号", "长笛", "手风琴", "口琴",
        "出品", "出品人", "出品方", "制作", "制作人", "制作公司", "执行制作人", "配唱制作", "配唱制作人",
        "联合制作人", "音乐制作", "制作团队", "厂牌",
        "发行", "发行人", "发行方", "发行公司", "唱片公司",
        "OP", "SP", "词", "曲", "词曲", "作词", "作曲", "填词", "谱曲", "编曲",
        "主唱", "歌手", "原唱", "翻唱", "演唱", "演唱者", "演奏", "程序", "编程",
        "录音", "录音师", "录音室", "录音棚", "录音工程", "录音工程师", "监棚", "配唱",
        "人声", "人声录制", "人声编辑", "修音",
        "混音", "混音师", "混音室", "母带", "母带师", "母带工程", "母带处理", "母带后期", "工作室", "音频编辑",
        "监制", "总监", "总监制", "音乐总监", "总策划", "策划", "统筹", "项目统筹", "企划",
        "经纪", "经纪人", "宣传", "宣发", "推广",
        "封面", "封面设计", "封面视觉", "视觉", "设计", "插画", "文案", "版权", "版权所有",
        "特别鸣谢", "鸣谢", "歌词翻译", "翻译",
        "和声", "和声编写", "合声", "和音", "伴唱", "合音", "合唱团",
        "弦乐", "弦乐编写", "弦乐团", "管乐", "管弦乐", "第一小提琴", "第二小提琴", "小提琴", "中提琴", "大提琴",
        "童声", "童声编写", "无缝播放",
        "Lyrics", "Lyrics by", "Lyricist", "Music", "Music by", "Composer", "Composed by", "Composition", "Written by", "Songwriter",
        "Artist", "Production",
        "Arrangement", "Arranger", "Arranged by",
        "Producer", "Produced by", "Executive Producer", "Co-Producer", "Associate Producer", "Vocal Producer", "Vocal Production",
        "Vocal", "Vocals", "Lead Vocal", "Lead Vocals", "Backing Vocal", "Backing Vocals", "Background Vocals", "Background Vocal Arrangement",
        "Operatic Vocals", "Additional Vocals", "Vocal Arrangement", "Choir", "Chorus",
        "Recording", "Recorded by", "Recording Studio", "Recording Studios", "Recording Engineer", "Recording Engineers",
        "Mixing", "Mixed by", "Mixing Engineer", "Mixing Studio",
        "Mastering", "Mastered by", "Mastering Engineer", "Mastering Studio",
        "Engineer", "Engineered by", "Sound Engineer", "Additional Engineering", "Assistant Engineer",
        "Programmer", "Programming", "Synthesizer", "Synth", "Keyboards", "Keyboard", "Piano", "Rhodes Piano", "Organ",
        "Guitar", "Acoustic Guitar", "Electric Guitar", "Steel Guitar", "Bass", "Bass Guitar",
        "Drum", "Drums", "Drum Set", "Percussion", "Cajon",
        "Strings", "String Arrangement", "String Arrangements", "First Violin", "Second Violin", "Violin", "Viola", "Cello",
        "Harp", "Flute", "Saxophone", "Trumpet", "Lyricon", "Emulator",
        "Publisher", "Studio", "Label", "Records", "Cover Visual", "Artwork",
        "Commissioner", "Promotion", "Coordinator", "Supervisor", "Gapless Playback",
    ]

    private static let compactedFieldPrefixes: [String] = [
        "lyricsby:", "composedby:", "musicby:", "arrangementby:",
        "producedby:", "recordingby:", "mixedby:", "masteredby:",
    ]

    private static let compactFieldsMultiChar: [String] = {
        var seen = Set<String>()
        var result: [String] = []
        for field in infoFieldNames {
            let compact = compactInfoText(field)
            if compact.count > 1 && seen.insert(compact).inserted {
                result.append(compact)
            }
        }
        return result
    }()

    private static let compactSingleCharFields: Set<String> = ["op", "sp", "词", "曲"]

    private static let sentenceVerbs: Set<String> = [
        "am", "is", "are", "was", "were", "be", "been", "have", "has", "had",
        "do", "does", "did", "can", "could", "will", "would", "should",
        "don't", "can't", "won't", "didn't", "never", "because",
    ]

    /// Fields that also label who sings a line (`主唱：…`, `歌手甲：…`). Between lyric lines they are credits
    /// only next to other credits.
    private static let vocalPartFields: Set<String> = Set([
        "主唱", "歌手", "演唱", "演唱者", "人声", "和声", "合声", "和音", "伴唱", "合音", "童声", "合唱团",
        "Vocal", "Vocals", "Lead Vocal", "Lead Vocals", "Backing Vocal", "Backing Vocals", "Background Vocals",
        "Choir", "Chorus",
    ].map(compactInfoText))

    private static let forbiddenSentencePunctuation = CharacterSet(charactersIn: ",，。?？!！")

    private static let creditSpeakerSubstrings: [String] = [
        "词", "曲", "编", "录", "混", "母带", "监制", "制作", "发行", "出品",
        "和声", "合声", "和音", "伴唱", "吉他", "钢琴", "贝斯", "贝司", "鼓", "弦乐",
        "键盘", "合成器", "翻译", "版权", "鸣谢", "统筹", "企划", "宣传", "封面", "厂牌", "插画", "经纪",
        "studio", "record", "mix", "master", "vocal", "guitar", "bass", "drum", "cajon",
        "piano", "synth", "prod", "arrang", "lyric", "music", "compos", "engineer",
        "program", "credit", "copyright", "label", "publish", "chorus", "artist",
    ]

    private static let proseVerbs: Set<Character> = ["说", "问", "唱", "想", "道", "喊", "叫", "叹"]

    // MARK: - Precompiled Static Regexes

    private static let strictASCIIWordRegex: LyricsPattern = {
        let escaped = strictASCIIWords.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        return LyricsPattern("(?i)(?<![A-Z0-9])(?:\(escaped))(?![A-Z0-9])")
    }()

    private static let conservativeASCIIWordRegex: LyricsPattern = {
        let escaped = conservativeASCIIWords.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        return LyricsPattern("(?i)(?<![A-Z0-9])(?:\(escaped))(?![A-Z0-9])")
    }()

    private static let infoFieldColonRegex: LyricsPattern = {
        let escaped = infoFieldNames
            .sorted { $0.count > $1.count }
            .map(NSRegularExpression.escapedPattern(for:))
            .joined(separator: "|")
        return LyricsPattern(#"^\s*(?:"# + escaped + #")\s*[:：]"#, options: [.caseInsensitive])
    }()

    private static let embeddedCreditColonRegex: LyricsPattern = {
        let escaped = infoFieldNames
            .sorted { $0.count > $1.count }
            .map(NSRegularExpression.escapedPattern(for:))
            .joined(separator: "|")
        return LyricsPattern(
            #"(?:^|[\s\[\(\（\【])("# + escaped + #")(?:\s*[\u4e00-\u9fa5a-zA-Z]{0,3})?\s*[:：]"#,
            options: [.caseInsensitive]
        )
    }()

    private static let stripParensRegex = LyricsPattern(#"[（\(][^）\)]*[）\)]"#)

    // MARK: - Caller Rules

    /// `LyricsCreditRules` prepared for matching.
    private struct CompiledRules {
        let additional: [String]
        let excluded: Set<String>
        let removesPlatformNotices: Bool
        let noticePhrases: [String]
        let noticePatterns: [LyricsPattern]

        init(_ rules: LyricsCreditRules) {
            additional = rules.additionalKeywords.map(CreditLineRules.normalizedKeyword).filter { !$0.isEmpty }
            excluded = Set(rules.excludedKeywords.map(CreditLineRules.normalizedKeyword).filter { !$0.isEmpty })
            removesPlatformNotices = rules.removePlatformNotices
            noticePhrases = rules.additionalNoticePhrases.map(CreditLineRules.normalizedKeyword).filter { !$0.isEmpty }
            noticePatterns = rules.additionalNoticePatterns.compactMap(LyricsPattern.init(untrusted:))
        }

        static let standard = CompiledRules(.standard)

        func isExcluded(_ builtIn: String) -> Bool {
            !excluded.isEmpty && excluded.contains(CreditLineRules.normalizedKeyword(builtIn))
        }
    }

    /// Letters and digits only; symbols such as `@`, which have neither, are kept as written.
    private static func normalizedKeyword(_ keyword: String) -> String {
        let compact = compactInfoText(keyword)
        return compact.isEmpty ? keyword.trimmingCharacters(in: .whitespacesAndNewlines) : compact
    }

    /// Text before the first colon, reduced to letters and digits.
    private static func compactLabel(of text: String) -> String? {
        guard let colon = text.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return nil }
        let label = compactInfoText(String(text[..<colon]))
        return label.isEmpty ? nil : label
    }

    /// Built-in fields named by a label, without those that are only part of a longer match:
    /// `和声编写` names itself, not `和声`.
    private static func fields(inCompactLabel label: String) -> [String] {
        if compactSingleCharFields.contains(label) || compactExactFields.contains(label) { return [label] }
        let matches = compactFieldsMultiChar.filter(label.contains)
        return matches.filter { field in !matches.contains { $0 != field && $0.contains(field) } }
    }

    private static let compactExactFields = Set(infoFieldNames.map(compactInfoText))

    private static func hasOnlyExcludedFields(_ text: String, rules: CompiledRules) -> Bool {
        guard !rules.excluded.isEmpty, let label = compactLabel(of: text) else { return false }
        let fields = fields(inCompactLabel: label)
        return !fields.isEmpty && fields.allSatisfy(rules.excluded.contains)
    }

    private static func isCustomCreditOrNotice(_ text: String, compact: String, rules: CompiledRules) -> Bool {
        if !rules.additional.isEmpty {
            if rules.additional.contains(compact) { return true }
            if let label = compactLabel(of: text),
               rules.additional.contains(where: { label == $0 || ($0.count > 1 && label.contains($0)) }) {
                return true
            }
        }
        return rules.noticePhrases.contains { compact.contains($0) || text.contains($0) }
            || rules.noticePatterns.contains { $0.matches(text) }
    }

    /// Lines that are credits only in the right place: vocal-part labels and a bare `仅供参考`.
    private static func isPositionDependent(_ text: String, rules: CompiledRules) -> Bool {
        let compact = compactInfoText(text)
        guard !isCustomCreditOrNotice(text, compact: compact, rules: rules) else { return false }
        if PlatformNoticeRules.isBareDisclaimer(compact: compact) { return rules.removesPlatformNotices }
        guard let label = compactLabel(of: text) else { return false }
        let fields = fields(inCompactLabel: label)
        return !fields.isEmpty && fields.allSatisfy(vocalPartFields.contains)
            && embeddedCreditColonRegex.allMatches(in: text).allSatisfy { vocalPartFields.contains(compactInfoText($0[1])) }
            && !matchesWatermark(text, substrings: conservativeSubstrings, words: conservativeASCIIWordRegex,
                                 asciiWords: conservativeASCIIWords, rules: rules)
            && !(rules.removesPlatformNotices && PlatformNoticeRules.isNotice(text, compact: compact))
    }

    /// Position-dependent lines to keep: those in a run with lyrics on both sides and no other credit in it.
    private static func keptPositionDependentIndices(
        in texts: [String],
        rules: CompiledRules,
        isCredit: (Int) -> Bool
    ) -> Set<Int> {
        let dependent = Set(texts.indices.filter { isPositionDependent(texts[$0], rules: rules) })
        var kept = Set<Int>()
        var next = 0
        for index in dependent.sorted() where index >= next {
            var lower = index
            var upper = index
            var hasCredit = false
            func extends(to neighbor: Int) -> Bool {
                guard texts.indices.contains(neighbor) else { return false }
                if dependent.contains(neighbor) { return true }
                guard isCredit(neighbor) else { return false }
                hasCredit = true
                return true
            }
            while extends(to: lower - 1) { lower -= 1 }
            while extends(to: upper + 1) { upper += 1 }
            next = upper + 1
            if !hasCredit, lower > texts.startIndex, upper < texts.endIndex - 1 {
                kept.formUnion(lower...upper)
            }
        }
        return kept
    }

    // MARK: - Main Stripping Entry Point

    internal static func stripCredits(
        from groups: [LyricGroup],
        metadata: [String: [String]],
        titleHint: String?,
        artistHint: String?,
        rules: LyricsCreditRules
    ) -> (groups: [LyricGroup], removed: [LyricsRemovedLineRecord]) {
        guard !groups.isEmpty else { return (groups, []) }
        let rules = rules == .standard ? CompiledRules.standard : CompiledRules(rules)
        let keptIndices = keptPositionDependentIndices(in: groups.map(\.main.text), rules: rules) {
            isWholeLineSongInfo(groups[$0].main, lineIndex: $0, rules: rules)
        }

        let resolvedTitle = titleHint
            ?? metadata[LyricsMetadataKey.title]?.first
            ?? metadata["musicName"]?.first
        let resolvedArtist = artistHint
            ?? metadata[LyricsMetadataKey.artist]?.first

        // Forward pass: intro headers, leading credits block (up to 25 lines), and conservative body scan.
        var kept: [(originalIndex: Int, group: LyricGroup)] = []
        kept.reserveCapacity(groups.count)
        var removed: [LyricsRemovedLineRecord] = []
        var inLeadingCreditsBlock = true

        for (index, group) in groups.enumerated() {
            let line = group.main
            if isLikelyIntroTitleCreditLine(
                line,
                lineIndex: index,
                title: resolvedTitle,
                artist: resolvedArtist
            ) {
                removed.append(LyricsRemovedLineRecord(
                    originalIndex: index,
                    startTime: line.range.start,
                    text: line.text.trimmingCharacters(in: .whitespacesAndNewlines),
                    reason: .introTitleHeader
                ))
                continue
            }

            let effectiveIndex = (inLeadingCreditsBlock && index < 25) ? min(index, 9) : index
            let isKept = !inLeadingCreditsBlock && keptIndices.contains(index)
            if !isKept, isWholeLineSongInfo(line, lineIndex: effectiveIndex, rules: rules) {
                removed.append(LyricsRemovedLineRecord(
                    originalIndex: index,
                    startTime: line.range.start,
                    text: line.text.trimmingCharacters(in: .whitespacesAndNewlines),
                    reason: .creditLine
                ))
                continue
            }

            inLeadingCreditsBlock = false
            kept.append((index, group))
        }

        // Backward pass: trailing continuous credit block (up to last 10 remaining lines).
        if kept.count > 1 {
            var trailingRemoved: [LyricsRemovedLineRecord] = []
            var scanned = 0
            while scanned < 10, kept.count > 1, let last = kept.last {
                scanned += 1
                let line = last.group.main
                if isTrailingCreditLine(line, title: resolvedTitle, artist: resolvedArtist, rules: rules) {
                    kept.removeLast()
                    trailingRemoved.append(LyricsRemovedLineRecord(
                        originalIndex: last.originalIndex,
                        startTime: line.range.start,
                        text: line.text.trimmingCharacters(in: .whitespacesAndNewlines),
                        reason: .creditLine
                    ))
                } else {
                    break
                }
            }
            removed.append(contentsOf: trailingRemoved.reversed())
        }

        removed.sort { $0.originalIndex < $1.originalIndex }
        return (kept.map(\.group), removed)
    }

    // MARK: - Side Track & Speaker Guard Helpers

    internal static func sideTrackCreditIndices(in texts: [String], rules: LyricsCreditRules) -> Set<Int> {
        let rules = rules == .standard ? CompiledRules.standard : CompiledRules(rules)
        let texts = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        func isCredit(_ index: Int) -> Bool {
            guard !texts[index].isEmpty else { return false }
            return index < 10
                ? isStrictSongInfoLine(texts[index], allowShortSymbolOnly: true, rules: rules)
                : isConservativeSongInfoLine(texts[index], rules: rules)
        }
        let kept = keptPositionDependentIndices(in: texts, rules: rules, isCredit: isCredit)
        return Set(texts.indices.filter { !kept.contains($0) && isCredit($0) })
    }

    internal static func isCreditSpeakerLabel(_ label: String) -> Bool {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        if matchesInfoFieldLine("\(trimmed):")
            || isStrictSongInfoLine("\(trimmed):", allowShortSymbolOnly: false, rules: .standard) {
            return true
        }
        let lower = trimmed.lowercased()
        if creditSpeakerSubstrings.contains(where: { lower.contains($0) }) {
            return true
        }
        if trimmed.count >= 2, let last = trimmed.last, proseVerbs.contains(last) {
            return true
        }
        return false
    }

    // MARK: - Rule Evaluators

    private static func isWholeLineSongInfo(_ line: LyricLine, lineIndex: Int, rules: CompiledRules) -> Bool {
        let compactText = line.words.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let spacedText = line.words
            .map { $0.text.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !compactText.isEmpty || !spacedText.isEmpty else { return false }

        if lineIndex < 10 {
            if isStrictSongInfoLine(spacedText, allowShortSymbolOnly: true, rules: rules)
                || isStrictSongInfoLine(compactText, allowShortSymbolOnly: true, rules: rules) {
                return true
            }
        }

        if isConservativeSongInfoLine(spacedText, rules: rules) || isConservativeSongInfoLine(compactText, rules: rules) {
            return true
        }

        return false
    }

    private static func isTrailingCreditLine(
        _ line: LyricLine,
        title: String?,
        artist: String?,
        rules: CompiledRules
    ) -> Bool {
        let compactText = line.words.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let spacedText = line.words
            .map { $0.text.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !compactText.isEmpty else { return false }

        if isStrictSongInfoLine(spacedText, allowShortSymbolOnly: false, rules: rules)
            || isStrictSongInfoLine(compactText, allowShortSymbolOnly: false, rules: rules) {
            return true
        }
        if compactText.contains(" - ") {
            if let title, !title.isEmpty, compactText.localizedCaseInsensitiveContains(title) {
                return true
            }
            if let artist, !artist.isEmpty, compactText.localizedCaseInsensitiveContains(artist) {
                return true
            }
        }
        return false
    }

    private static func isStrictSongInfoLine(
        _ trimmedText: String,
        allowShortSymbolOnly: Bool,
        rules: CompiledRules
    ) -> Bool {
        if allowShortSymbolOnly && isShortSymbolOnlyLine(trimmedText) {
            return true
        }
        if isCustomOrPlatformLine(trimmedText, rules: rules)
            || matchesWatermark(trimmedText, substrings: strictSubstrings, words: strictASCIIWordRegex,
                                asciiWords: strictASCIIWords, rules: rules) {
            return true
        }
        guard !hasOnlyExcludedFields(trimmedText, rules: rules) else { return false }
        return matchesCompactedInfoFieldLine(trimmedText)
            || matchesInfoFieldLine(trimmedText)
            || matchesEmbeddedCredit(trimmedText, rules: rules)
    }

    private static func isConservativeSongInfoLine(_ trimmedText: String, rules: CompiledRules) -> Bool {
        if isCustomOrPlatformLine(trimmedText, rules: rules)
            || matchesWatermark(trimmedText, substrings: conservativeSubstrings, words: conservativeASCIIWordRegex,
                                asciiWords: conservativeASCIIWords, rules: rules) {
            return true
        }
        if bareConservativeInfoFields.contains(trimmedText), !rules.isExcluded(trimmedText) {
            return true
        }
        return !hasOnlyExcludedFields(trimmedText, rules: rules) && matchesInfoFieldLine(trimmedText)
    }

    private static func isCustomOrPlatformLine(_ text: String, rules: CompiledRules) -> Bool {
        let compact = compactInfoText(text)
        if isCustomCreditOrNotice(text, compact: compact, rules: rules) { return true }
        return rules.removesPlatformNotices
            && (PlatformNoticeRules.isBareDisclaimer(compact: compact)
                || PlatformNoticeRules.isNotice(text, compact: compact))
    }

    private static func matchesWatermark(
        _ text: String,
        substrings: [String],
        words: LyricsPattern,
        asciiWords: [String],
        rules: CompiledRules
    ) -> Bool {
        for keyword in substrings where text.localizedCaseInsensitiveContains(keyword) {
            if !rules.isExcluded(keyword) { return true }
        }
        guard !rules.excluded.isEmpty else { return words.matches(text) }
        return words.allMatches(in: text).contains { match in !asciiWords.contains {
            $0.caseInsensitiveCompare(match[0]) == .orderedSame && rules.isExcluded($0)
        } }
    }

    private static func matchesEmbeddedCredit(_ text: String, rules: CompiledRules) -> Bool {
        guard !rules.excluded.isEmpty else { return embeddedCreditColonRegex.matches(text) }
        return embeddedCreditColonRegex.allMatches(in: text).contains { !rules.isExcluded($0[1]) }
    }

    private static func isShortSymbolOnlyLine(_ trimmedText: String) -> Bool {
        guard trimmedText.count <= 8 else { return false }
        return trimmedText.allSatisfy { ch in
            ch.isWhitespace || ch.isPunctuation || ch.isSymbol
        }
    }

    private static func matchesCompactedInfoFieldLine(_ trimmedText: String) -> Bool {
        let compacted = trimmedText
            .filter { !$0.isWhitespace }
            .replacingOccurrences(of: "：", with: ":")
            .lowercased()
        return compactedFieldPrefixes.contains { compacted.hasPrefix($0) }
    }

    private static func matchesInfoFieldLine(_ trimmedText: String) -> Bool {
        if infoFieldColonRegex.matches(trimmedText) {
            return true
        }

        let normalized = trimmedText.replacingOccurrences(of: "：", with: ":")
        guard let colonIndex = normalized.firstIndex(of: ":") else {
            return false
        }

        let compactPrefix = compactInfoText(String(normalized[..<colonIndex]))
        guard !compactPrefix.isEmpty else { return false }

        if compactSingleCharFields.contains(compactPrefix) {
            return true
        }
        if compactFieldsMultiChar.contains(where: { compactPrefix == $0 || compactPrefix.contains($0) }) {
            return true
        }
        return false
    }

    private static func isLikelyIntroTitleCreditLine(
        _ line: LyricLine,
        lineIndex: Int,
        title: String?,
        artist: String?
    ) -> Bool {
        guard lineIndex < 3 else { return false }

        let reconstructed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let spaced = line.words
            .map { $0.text.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let candidateText = (reconstructed.contains("-") || reconstructed.contains("—") || reconstructed.contains("–"))
            ? reconstructed
            : spaced

        let dashParts: [String]
        if let separator = [" - ", " — ", " – ", "—", "–"].first(where: { candidateText.contains($0) }) {
            dashParts = candidateText.components(separatedBy: separator)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        } else if line.words.count >= 3, candidateText.contains("-") {
            dashParts = candidateText.components(separatedBy: "-")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        } else {
            return false
        }

        guard dashParts.count == 2 else { return false }
        let left = dashParts[0]
        let right = dashParts[1]
        let compactLeft = compactInfoText(left)
        let compactRight = compactInfoText(right)
        guard !compactLeft.isEmpty, !compactRight.isEmpty, compactLeft != compactRight else {
            return false
        }

        // Exact metadata match against title/artist is always an intro title header.
        let metaTitle = compactInfoText(title ?? "")
        let metaArtist = compactInfoText(artist ?? "")
        if (!metaTitle.isEmpty && (compactLeft == metaTitle || compactRight == metaTitle))
            || (!metaArtist.isEmpty && (compactLeft == metaArtist || compactRight == metaArtist)) {
            return true
        }

        // Strict fallback heuristic for untagged intro title-artist lines (first 2 lines only).
        guard lineIndex < 2, candidateText.count <= 80, left.count <= 50, right.count <= 50 else {
            return false
        }

        let strippedParens = stripParensRegex.replacingMatches(in: candidateText, with: "")
        if strippedParens.rangeOfCharacter(from: forbiddenSentencePunctuation) != nil {
            return false
        }

        let rightWords = right.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard rightWords.count <= 6 else { return false }
        if rightWords.contains(where: { sentenceVerbs.contains($0) }) {
            return false
        }

        return true
    }

    internal static func compactInfoText(_ text: String) -> String {
        text
            .precomposedStringWithCompatibilityMapping
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }
}
