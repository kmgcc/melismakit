import Foundation
import CoreFoundation

/// Decodes raw lyric file bytes into normalized UTF-8 Swift strings.
///
/// Legacy desktop lyric tools frequently write files in non-UTF-8 code pages
/// (such as GB18030, Big5, Shift_JIS, or EUC-KR) or with UTF-16 byte order marks.
public enum LyricsTextDecoder {
    /// Detects the character encoding, strips leading/embedded BOM (`U+FEFF`),
    /// and normalizes line endings (`\r\n` and `\r`) to `\n`.
    ///
    /// Returns `nil` if the byte sequence cannot be decoded by any supported encoding.
    public static func decode(_ data: Data) -> String? {
        guard !data.starts(with: KRCParser.binarySignature), let text = decodedText(data) else { return nil }
        return normalizeNewlinesAndBOM(text)
    }

    /// Decodes at most `maximumBytes` bytes without interpreting binary containers as legacy text.
    /// Used by the parser and by editors that need to show the original text before parsing.
    /// - Throws: `LyricsFormatError` for oversized, empty or unreadable data, or ``LyricsImportError`` for a binary container.
    public static func decode(_ data: Data, maximumBytes: Int) throws -> String {
        guard data.count <= maximumBytes else { throw LyricsFormatError.inputTooLarge(byteCount: data.count, limit: maximumBytes) }
        guard !data.isEmpty else { throw LyricsFormatError.emptyInput }
        if data.starts(with: KRCParser.binarySignature) { throw LyricsImportError.unsupportedBinaryContainer(.krc) }
        guard let text = decode(data) else { throw LyricsFormatError.unreadableEncoding }
        return text
    }

    internal static func normalizeNewlinesAndBOM(_ text: String) -> String {
        var result = text
        if result.unicodeScalars.contains("\u{FEFF}") {
            result = result.replacingOccurrences(of: "\u{FEFF}", with: "")
        }
        if result.utf8.contains(UInt8(ascii: "\r")) {
            result = result
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
        }
        return result
    }

    private static func decodedText(_ data: Data) -> String? {
        for (mark, encoding) in byteOrderMarks where data.starts(with: mark) {
            return String(data: data.dropFirst(mark.count), encoding: encoding)
        }
        for encoding in encodingsWithoutByteOrderMark {
            if let text = String(data: data, encoding: encoding) {
                return text
            }
            #if os(Linux)
            // swift-corelibs-foundation exposes these encodings but its String initializer
            // doesn't implement every legacy code page. CoreFoundation uses ICU directly.
            let codePage = CFStringConvertNSStringEncodingToEncoding(encoding.rawValue)
            if encoding != .utf8, let value = data.withUnsafeBytes({ bytes in
                CFStringCreateWithBytes(nil, bytes.bindMemory(to: UInt8.self).baseAddress,
                                        bytes.count, codePage, false)
            }) {
                var units = [UInt16](repeating: 0, count: CFStringGetLength(value))
                CFStringGetCharacters(value, CFRange(location: 0, length: units.count), &units)
                return String(decoding: units, as: UTF16.self)
            }
            #endif
        }
        return nil
    }

    private static let byteOrderMarks: [([UInt8], String.Encoding)] = [
        ([0xEF, 0xBB, 0xBF], .utf8),
        ([0xFF, 0xFE], .utf16LittleEndian),
        ([0xFE, 0xFF], .utf16BigEndian),
    ]

    private static let encodingsWithoutByteOrderMark: [String.Encoding] = [
        .utf8,
        cfEncoding(.GB_18030_2000),
        cfEncoding(.big5),
        .shiftJIS,
        cfEncoding(.EUC_KR),
    ]

    private static func cfEncoding(_ encoding: CFStringEncodings) -> String.Encoding {
        String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(encoding.rawValue))
        )
    }
}
