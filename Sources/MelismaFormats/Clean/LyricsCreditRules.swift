import Foundation

/// Caller adjustments to the lines removed by `LyricsCleanOptions.stripCreditLines` and
/// `LyricsTrackMergeOptions.stripCreditLines`.
///
/// Keywords ignore case, character width, spaces, and punctuation. The rules have no effect when
/// `stripCreditLines` is `false`.
public struct LyricsCreditRules: Equatable, Hashable, Sendable {
    /// Extra labels that mark a credit line anywhere in the song: for example, `"Choreography"` (or `"编舞"`)
    /// removes `"Choreography: Name"`, `"Choreography Director: Name"`, and a standalone `"Choreography"` line.
    /// A single-character keyword must match the entire label.
    public var additionalKeywords: [String]
    /// Built-in keywords to disable: for example, excluding `"Chorus"` (or `"和声"`) keeps `"Chorus: la la la"`
    /// while still removing role compounds such as `"Chorus Arrangement: Name"`. `additionalKeywords` wins when
    /// both lists contain the same keyword.
    public var excludedKeywords: [String]
    /// Whether to remove built-in platform notices such as AI-generation disclaimers, "lyrics for reference only",
    /// promotional banners (e.g. `本歌词由 AI 生成`, `歌词仅供参考`, `10亿现金激励，千亿流量扶持！`), and
    /// contact-email lines (default `true`).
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
