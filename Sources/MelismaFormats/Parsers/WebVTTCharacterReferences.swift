// HTML character references in WebVTT §4.2.2 / §6.4. Decode text tokens only, never reinterpret
// the result as markup. No browser, XML document, network lookup or mutable global parser.
internal enum WebVTTCharacterReferences {
    private static let named: [Substring: String] = {
        var table: [Substring: String] = [:]
        table.reserveCapacity(2231)
        for row in packedNames.split(separator: "\n") {
            let fields = row.split(separator: " ")
            let scalars = fields[0].split(separator: ",").compactMap { piece in
                UInt32(piece, radix: 16).flatMap(Unicode.Scalar.init)
            }
            let value = String(String.UnicodeScalarView(scalars))
            for name in fields.dropFirst() { table[name] = value }
        }
        return table
    }()

    private static let c1Replacements: [UInt32: UInt32] = [
        0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026,
        0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0160,
        0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018, 0x92: 0x2019,
        0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014,
        0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153,
        0x9E: 0x017E, 0x9F: 0x0178,
    ]

    static func decode(_ text: String) -> String {
        let bytes = text.utf8
        guard var amp = bytes.firstIndex(of: 38) else { return text }
        var result = "", cursor = bytes.startIndex
        result.reserveCapacity(bytes.count)
        while true {
            result += String(decoding: bytes[cursor..<amp], as: UTF8.self)
            cursor = bytes.index(after: amp)
            let value = reference(bytes[cursor...])
            if let value {
                result += value.text
                cursor = value.end
            } else {
                result += "&"
            }
            guard let next = bytes[cursor...].firstIndex(of: 38) else { break }
            amp = next
        }
        result += String(decoding: bytes[cursor...], as: UTF8.self)
        return result
    }

    private static func reference(_ input: Substring.UTF8View) -> (text: String, end: String.Index)? {
        guard let first = input.first else { return nil }
        var i = input.startIndex
        if first == 35 { // &#decimal; or &#xhex;
            input.formIndex(after: &i)
            var radix: UInt32 = 10
            if i != input.endIndex, input[i] == 120 || input[i] == 88 {
                radix = 16
                input.formIndex(after: &i)
            }
            let digitStart = i
            var n: UInt32 = 0
            while i != input.endIndex, let d = digit(input[i]), d < radix {
                if n <= 0x10FFFF { n = n * radix + d } // saturate before oversized values overflow
                input.formIndex(after: &i)
            }
            guard digitStart != i else { return nil }
            if i != input.endIndex, input[i] == 59 { input.formIndex(after: &i) }
            let cp = n == 0 ? 0xFFFD : (c1Replacements[n] ?? n)
            return (String(Unicode.Scalar(cp) ?? "\u{FFFD}"), i)
        }

        // HTML's longest matching name; bounded by the longest entry, not the length of a cue.
        var remaining = maximumNameBytes
        while remaining > 0, i != input.endIndex {
            let b = input[i]
            guard (65...90).contains(b) || (97...122).contains(b) || (48...57).contains(b) else { break }
            input.formIndex(after: &i)
            remaining -= 1
        }
        if remaining > 0, i != input.endIndex, input[i] == 59 { input.formIndex(after: &i) }
        guard i > input.startIndex else { return nil }
        let candidate = String(decoding: input[..<i], as: UTF8.self)
        var prefix = candidate[...]
        while !prefix.isEmpty {
            if let value = named[prefix] { return (value, i) }
            prefix = prefix.dropLast()
            input.formIndex(before: &i)
        }
        return nil
    }

    private static func digit(_ byte: UInt8) -> UInt32? {
        switch byte {
        case 48...57: UInt32(byte - 48)
        case 65...70: UInt32(byte - 55)
        case 97...102: UInt32(byte - 87)
        default: nil
        }
    }
}
