import Foundation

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
        guard let text = decodedText(data) else { return nil }
        return normalizeNewlinesAndBOM(text)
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
