import Foundation

/// Built-in detection of statements that lyric platforms insert between lyric lines.
internal enum PlatformNoticeRules {
    /// Cheap test skipping the expressions below for ordinary lyrics.
    private static let hints = ["ai", "人工智能", "大模型", "机器", "仅供", "亿", "现金", "流量", "音乐人", "来自", "來自", "reference", "machine", "artificial"]

    private static let ai = #"(?:(?<![a-z])ai(?![a-z])|人工智能|大模型|机器(?=翻译|识别|生成|转写))"#
    private static let work = "(?:生成|创作|制作|翻译|识别|提供|合成|转写|听写)"
    private static let subject = "(?:歌词|字幕|翻译|译文|文本)"

    /// Matched against text reduced to lowercase letters and digits.
    private static let compactPatterns: [LyricsPattern] = [
        // 本歌词由…AI生成 / 以上翻译由大模型提供 / 该歌曲由AI创作
        "^(?:本|该|此|以上|以下|当前|部分)?(?:歌曲|音乐|作品)?的?\(subject)(?:内容|翻译|文本|译文)?.{0,16}\(ai).{0,12}\(work)",
        "^(?:本|该|此|以上|以下)(?:歌曲|音乐|作品|内容)(?:由|为|经|系|采用|使用|通过).{0,16}\(ai).{0,12}\(work)",
        // AI生成歌词，仅供参考
        "^\(ai)(?:自动|智能|辅助)?\(work)的?(?:\(subject)|内容|结果)?(?:仅供.{0,8})?$",
        // 歌词仅供参考 / 仅供学习交流使用
        "\(subject).{0,12}仅供.{0,8}参考",
        "仅供(?:个人)?(?:学习|试听|交流).{0,8}(?:交流|使用|参考|试听)",
        // 10亿现金激励，千亿流量扶持！
        "[0-9一二三四五六七八九十百千万两数]亿元?(?:现金|流量|资源|奖金|曝光).{0,6}(?:激励|扶持|补贴|奖励|分成|支持)",
        "(?:现金|流量)(?:激励|扶持|补贴)",
        "音乐人.{0,4}(?:激励|扶持|招募)",
        // 本歌曲来自网易音乐人
        "^\(sourceSubject)[来來]自(?:网易云?音乐|qq音乐|腾讯音乐|酷狗|酷我|咪咕|汽水音乐|抖音|音乐人).{0,10}$",
    ].map { LyricsPattern($0) }

    private static let sourceSubject = "(?:本|该|此|以上)(?:首)?(?:歌曲|音乐|作品|歌词|翻译)"

    /// 本歌曲来自〖网易音乐人〗. The whole source has to be bracketed, so this needs the text as written.
    private static let bracketedSource = LyricsPattern(#"^\s*"# + sourceSubject + #"\s*[来來]自\s*(?:〖[^〗]+〗|【[^】]+】)\s*[。.!！]?\s*$"#)

    /// 合作：name＠example.com. A label and an address, with nothing else on the line.
    private static let contact = LyricsPattern(
        #"^\s*[^:：]{1,12}[:：]\s*[a-z0-9._%+-]+\s*[@＠]\s*[a-z0-9-]+(?:\.[a-z0-9-]+)+\s*$"#,
        options: [.caseInsensitive]
    )

    private static let englishPatterns: [LyricsPattern] = [
        #"^(?:(?:these|this|the|all|some)\s+)?(?:lyrics?|translations?|subtitles?)\b.{0,24}\b(?:generated|translated|transcribed|created|provided)\b.{0,12}\b(?:ai|artificial intelligence|machine)\b"#,
        #"^(?:ai|machine)[-\s](?:generated|translated|transcribed)(?:\s+(?:lyrics?|translations?|subtitles?))?\s*(?:$|[.,;!(])"#,
        #"\b(?:lyrics?|translations?)\b.{0,12}\bfor reference only\b"#,
    ].map { LyricsPattern($0, options: .caseInsensitive) }

    internal static func isNotice(_ text: String, compact: String) -> Bool {
        if text.contains(where: { $0 == "@" || $0 == "＠" }), contact.matches(text) { return true }
        guard hints.contains(where: compact.contains) else { return false }
        return compactPatterns.contains { $0.matches(compact) }
            || bracketedSource.matches(text)
            || englishPatterns.contains { $0.matches(text) }
    }

    /// `仅供参考` on its own is also a plausible lyric, so its position has to decide.
    internal static func isBareDisclaimer(compact: String) -> Bool {
        ["仅供参考", "以上仅供参考", "以下仅供参考", "forreferenceonly"].contains(compact)
    }
}
