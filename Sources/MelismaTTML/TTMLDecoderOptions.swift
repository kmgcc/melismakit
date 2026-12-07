import Foundation

/// Time semantics of the input TTML document.
///
/// AMLL TTML places every timed element on the media-absolute clock by default;
/// generic W3C parent-relative timing is opt-in so media lyrics are never
/// accidentally reinterpreted.
public enum TTMLTimingProfile: String, CaseIterable, Hashable, Codable, Sendable {
    case amllAbsolute
    case w3cRelative
}

/// Configuration and safety limits for `TTMLDecoder`.
public struct TTMLDecoderOptions: Equatable, Hashable, Sendable {
    public var profile: TTMLTimingProfile
    /// Maximum accepted input size in bytes (default 10 MB).
    public var maximumInputBytes: Int
    /// Maximum allowed XML element nesting depth (default 64).
    public var maximumElementDepth: Int

    public init(
        profile: TTMLTimingProfile = .amllAbsolute,
        maximumInputBytes: Int = 10 * 1024 * 1024,
        maximumElementDepth: Int = 64
    ) {
        self.profile = profile
        self.maximumInputBytes = max(1024, maximumInputBytes)
        self.maximumElementDepth = max(8, maximumElementDepth)
    }
}

/// Errors thrown while decoding a TTML document.
public enum TTMLDecodingError: Error, LocalizedError, Equatable, Hashable, Sendable {
    case inputTooLarge(byteCount: Int, limit: Int)
    case nestingTooDeep(limit: Int)
    case externalEntitiesDisallowed
    case invalidXML(String)
    case unexpectedRoot(String)
    case missingBody
    case invalidTiming(String)

    public var errorDescription: String? {
        switch self {
        case .inputTooLarge(let byteCount, let limit):
            return "TTML input exceeds maximum size (\(byteCount) bytes > \(limit) bytes)."
        case .nestingTooDeep(let limit):
            return "TTML XML nesting depth exceeds limit (\(limit))."
        case .externalEntitiesDisallowed:
            return "External entities and DOCTYPE declarations are not supported in lyric TTML."
        case .invalidXML(let detail):
            return detail
        case .unexpectedRoot(let detail):
            return detail
        case .missingBody:
            return "TTML body element is missing."
        case .invalidTiming(let detail):
            return detail
        }
    }
}
