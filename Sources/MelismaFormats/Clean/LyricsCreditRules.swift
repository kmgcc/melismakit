import Foundation

/// Caller adjustments to the lines removed by `LyricsCleanOptions.stripCreditLines` and
/// `LyricsTrackMergeOptions.stripCreditLines`.
///
/// Keywords ignore case, character width, spaces, and punctuation. The rules have no effect when
/// `stripCreditLines` is `false`.
public struct LyricsCreditRules: Equatable, Hashable, Sendable {
    /// Extra labels that mark a credit line, anywhere in the song: `"编舞"` removes `编舞：某某`,
    /// `编舞指导：某某`, and a line reading only `编舞`. A keyword of one character must be the whole label.
    public var additionalKeywords: [String]
    /// Built-in keywords to stop using: `"和声"` keeps `和声：啦啦啦` while `和声编写：某某` is still
    /// removed. `additionalKeywords` wins when both contain a keyword.
    public var excludedKeywords: [String]
    /// Whether to remove platform notices such as `本歌词由 AI 生成`, `歌词仅供参考`, or
    /// `10亿现金激励，千亿流量扶持！` (default `true`).
    public var removePlatformNotices: Bool
    /// Extra notice texts; a line containing one of them is removed. Applies regardless of `removePlatformNotices`.
    public var additionalNoticePhrases: [String]
    /// Extra notices as case-insensitive ICU regular expressions searched in each line. Invalid
    /// expressions are ignored. Applies regardless of `removePlatformNotices`.
    public var additionalNoticePatterns: [String]

    public init(
        additionalKeywords: [String] = [],
        excludedKeywords: [String] = [],
        removePlatformNotices: Bool = true,
        additionalNoticePhrases: [String] = [],
        additionalNoticePatterns: [String] = []
    ) {
        self.additionalKeywords = additionalKeywords
        self.excludedKeywords = excludedKeywords
        self.removePlatformNotices = removePlatformNotices
        self.additionalNoticePhrases = additionalNoticePhrases
        self.additionalNoticePatterns = additionalNoticePatterns
    }

    /// Built-in keywords and platform notices only.
    public static let standard = LyricsCreditRules()
}
