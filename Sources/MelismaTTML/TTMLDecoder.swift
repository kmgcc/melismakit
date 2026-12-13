// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import MelismaModel

/// Decodes AMLL and W3C TTML lyric documents into `MelismaModel.LyricsDocument`.
public struct TTMLDecoder: Sendable {
    public let options: TTMLDecoderOptions

    public var profile: TTMLTimingProfile { options.profile }

    public init(options: TTMLDecoderOptions = TTMLDecoderOptions()) {
        self.options = options
    }

    public init(profile: TTMLTimingProfile) {
        self.options = TTMLDecoderOptions(profile: profile)
    }

    public func decode(_ string: String) throws -> LyricsDocument {
        try decode(Data(string.utf8))
    }

    /// A structured child keeps XML work off the caller's executor and inherits cancellation.
    public func decodeAsync(_ data: Data) async throws -> LyricsDocument {
        try Task.checkCancellation()
        async let output = try decode(data)
        let result = try await output
        try Task.checkCancellation()
        return result
    }

    public func decode(_ data: Data) throws -> LyricsDocument {
        try Task.checkCancellation()
        if data.count > options.maximumInputBytes {
            throw TTMLDecodingError.inputTooLarge(byteCount: data.count, limit: options.maximumInputBytes)
        }
        if containsDoctypeDeclaration(in: data) {
            throw TTMLDecodingError.externalEntitiesDisallowed
        }

        let tree = XMLTree(maximumDepth: options.maximumElementDepth)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldReportNamespacePrefixes = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = tree
        let parsed = parser.parse()

        if tree.wasCancelled || Task.isCancelled {
            throw CancellationError()
        }
        if tree.hasDoctype {
            throw TTMLDecodingError.externalEntitiesDisallowed
        }
        if tree.exceededDepth {
            throw TTMLDecodingError.nestingTooDeep(limit: options.maximumElementDepth)
        }
        guard parsed, parser.parserError == nil, tree.stack.isEmpty, let root = tree.root else {
            throw TTMLDecodingError.invalidXML(parser.parserError?.localizedDescription ?? "Invalid XML")
        }

        let acceptsLegacyNamespace = options.profile == .amllAbsolute
        guard root.name == "tt", root.uri == TTMLNamespace.tt || (acceptsLegacyNamespace && root.uri.isEmpty) else {
            throw TTMLDecodingError.unexpectedRoot("Expected tt in the standard TTML namespace.")
        }

        return try DocumentBuilder(root, profile: options.profile).build()
    }

    private func containsDoctypeDeclaration(in data: Data) -> Bool {
        // Fast scan of the XML prologue for DOCTYPE/ENTITY declarations before XMLParser runs.
        let sampleLength = min(data.count, 4096)
        let prefix = String(decoding: data.prefix(sampleLength), as: UTF8.self)
        return prefix.range(of: "<!DOCTYPE", options: [.caseInsensitive]) != nil
    }
}

private enum TTMLNamespace {
    static let tt = "http://www.w3.org/ns/ttml"
    static let metadata = "http://www.w3.org/ns/ttml#metadata"
    static let styling = "http://www.w3.org/ns/ttml#styling"
    static let parameter = "http://www.w3.org/ns/ttml#parameter"
    static let xml = "http://www.w3.org/XML/1998/namespace"
    static let itunes = "http://itunes.apple.com/lyric-ttml-extensions"
    static let itunesInternal = "http://music.apple.com/lyric-ttml-internal"
    static let amll = "http://www.example.com/ns/amll"

    static func matches(_ actual: String?, expected: String) -> Bool {
        guard let actual else { return false }
        if actual == expected { return true }
        if expected == itunes {
            return actual == itunesInternal
        }
        return false
    }
}

private struct InternalTimeRange {
    var start: Double
    var end: Double

    var asLyricRange: LyricRange {
        LyricRange(start: start, end: end.isFinite ? end : nil)
    }
}

private final class XMLNode {
    enum Content { case text(String), node(XMLNode) }
    let name: String
    let uri: String
    let attributes: [String: String]
    let namespaces: [String: String]
    var content: [Content] = []
    weak var parent: XMLNode?
    var time = InternalTimeRange(start: 0, end: .infinity)

    init(_ name: String, _ uri: String, _ attributes: [String: String], _ namespaces: [String: String]) {
        self.name = name
        self.uri = uri
        self.attributes = attributes
        self.namespaces = namespaces
    }

    var children: [XMLNode] {
        content.compactMap {
            if case .node(let n) = $0 { return n }
            return nil
        }
    }

    var descendants: [XMLNode] {
        children.flatMap { [$0] + $0.descendants }
    }

    var text: String {
        content.map {
            switch $0 {
            case .text(let t): return t
            case .node(let n): return n.text
            }
        }.joined()
    }

    func attr(_ name: String, uri: String? = nil) -> String? {
        if uri == nil { return attributes[name] }
        return attributes.first { key, _ in
            let pair = key.split(separator: ":", maxSplits: 1).map(String.init)
            return pair.count == 2
                && pair[1] == name
                && TTMLNamespace.matches(namespaces[pair[0]], expected: uri!)
        }?.value
    }

    func inherited(_ name: String, uri: String) -> String? {
        attr(name, uri: uri) ?? parent?.inherited(name, uri: uri)
    }

    var role: String { attr("role", uri: TTMLNamespace.metadata) ?? "" }
    var rubyRole: String { attr("ruby", uri: TTMLNamespace.styling) ?? "" }
    var language: String { inherited("lang", uri: TTMLNamespace.xml) ?? "" }

    var key: String {
        attr("id", uri: TTMLNamespace.xml)
            ?? attr("key", uri: TTMLNamespace.itunes)
            ?? attr("key")
            ?? attributes.first { $0.key.hasSuffix(":key") }?.value
            ?? ""
    }

    var preservesSpace: Bool { inherited("space", uri: TTMLNamespace.xml) == "preserve" }
}

private final class XMLTree: NSObject, XMLParserDelegate {
    let maximumDepth: Int
    var root: XMLNode?
    var stack: [XMLNode] = []
    var namespaces = ["xml": TTMLNamespace.xml]
    var hasDoctype = false
    var exceededDepth = false
    var wasCancelled = false
    private var elementCount = 0

    init(maximumDepth: Int) {
        self.maximumDepth = maximumDepth
    }

    func parser(_ parser: XMLParser, didStartMappingPrefix prefix: String, toURI namespaceURI: String) {
        namespaces[prefix] = namespaceURI
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String]
    ) {
        elementCount += 1
        if (elementCount & 0x3F) == 0 && Task.isCancelled {
            wasCancelled = true
            parser.abortParsing()
            return
        }
        if stack.count >= maximumDepth {
            exceededDepth = true
            parser.abortParsing()
            return
        }
        var scope = stack.last?.namespaces ?? ["xml": TTMLNamespace.xml]
        scope.merge(namespaces) { _, new in new }
        namespaces = ["xml": TTMLNamespace.xml]
        let node = XMLNode(elementName, namespaceURI ?? "", attributeDict, scope)
        node.parent = stack.last
        if let parent = stack.last {
            parent.content.append(.node(node))
        } else {
            root = node
        }
        stack.append(node)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        _ = stack.popLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.content.append(.text(string))
    }

    func parser(_ parser: XMLParser, foundIgnorableWhitespace whitespace: String) {
        stack.last?.content.append(.text(whitespace))
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        stack.last?.content.append(.text(String(decoding: CDATABlock, as: UTF8.self)))
    }

    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) {
        hasDoctype = true
        parser.abortParsing()
    }

    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
        hasDoctype = true
        parser.abortParsing()
    }

    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? {
        hasDoctype = true
        parser.abortParsing()
        return nil
    }
}

private final class DocumentBuilder {
    let root: XMLNode
    let profile: TTMLTimingProfile
    var frameRate = 30.0
    var subFrameRate = 1.0
    var tickRate = 1.0
    var diagnostics: [LyricsDiagnostic] = []
    var nextBlockIndex = 0
    var blockIndices: [ObjectIdentifier: Int] = [:]

    private static let whitespaceRegex = try! NSRegularExpression(pattern: "\\s+")
    private static let leadingParenRegex = try! NSRegularExpression(pattern: "^[（(]+")
    private static let trailingParenRegex = try! NSRegularExpression(pattern: "[）)]+$")
    private static let leadingSpacesRegex = try! NSRegularExpression(pattern: "^ +")
    private static let trailingSpacesRegex = try! NSRegularExpression(pattern: " +$")

    init(_ root: XMLNode, profile: TTMLTimingProfile) {
        self.root = root
        self.profile = profile
    }

    private let timedElementNames: Set<String> = ["body", "div", "p", "span", "br"]

    func isTTML(_ node: XMLNode) -> Bool {
        node.uri == TTMLNamespace.tt
            || (profile == .amllAbsolute && node.uri.isEmpty)
    }

    func time(_ value: String) throws -> Double {
        let s = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let factors: [(String, Double)] = [("ms", 0.001), ("h", 3600), ("m", 60), ("s", 1), ("f", 1 / frameRate), ("t", 1 / tickRate)]
        for (suffix, factor) in factors where s.hasSuffix(suffix) {
            if let n = Double(s.dropLast(suffix.count)), n.isFinite, n >= 0 { return n * factor }
            throw TTMLDecodingError.invalidTiming("Invalid time: \(s)")
        }
        if profile == .amllAbsolute, let seconds = Double(s), seconds.isFinite, seconds >= 0 {
            return seconds
        }
        let p = s.split(separator: ":", omittingEmptySubsequences: false)
        var result: Double
        switch p.count {
        case 2:
            guard let minutes = Double(p[0]), let sec = Double(p[1]),
                  minutes >= 0, sec >= 0, sec < 60 else {
                throw TTMLDecodingError.invalidTiming("Invalid standard TTML clock: \(s)")
            }
            result = minutes * 60 + sec
        case 3, 4:
            guard let h = Double(p[0]), let m = Double(p[1]), let sec = Double(p[2]),
                  h >= 0, m >= 0, m < 60, sec >= 0, sec < 60 else {
                throw TTMLDecodingError.invalidTiming("Invalid standard TTML clock: \(s)")
            }
            result = h * 3600 + m * 60 + sec
        default:
            throw TTMLDecodingError.invalidTiming("Invalid standard TTML clock: \(s)")
        }
        if p.count == 4 {
            let f = p[3].split(separator: ".", omittingEmptySubsequences: false)
            guard (1...2).contains(f.count), let frames = Double(f[0]), frames >= 0, frames < frameRate else {
                throw TTMLDecodingError.invalidTiming("Invalid frame time: \(s)")
            }
            result += frames / frameRate
            if f.count > 1 {
                guard let sub = Double(f[1]), sub >= 0, sub < subFrameRate else {
                    throw TTMLDecodingError.invalidTiming("Invalid subframe: \(s)")
                }
                result += sub / subFrameRate / frameRate
            }
        }
        guard result.isFinite else { throw TTMLDecodingError.invalidTiming("Nonfinite time") }
        return result
    }

    func resolveTimes(_ node: XMLNode, parent: InternalTimeRange, implicitStart: Double? = nil) throws {
        if profile == .amllAbsolute {
            try resolveAbsoluteTimes(node, parent: parent)
            return
        }

        let origin = implicitStart ?? parent.start
        let begin = try node.attr("begin").map(time) ?? 0
        let start = origin + begin
        var end = try node.attr("end").map { origin + (try time($0)) } ?? parent.end
        if let dur = node.attr("dur") { end = min(end, start + (try time(dur))) }
        guard end >= start || start >= parent.end else {
            throw TTMLDecodingError.invalidTiming("end precedes begin in \(node.name)")
        }
        let clampedStart = min(start, parent.end)
        node.time = InternalTimeRange(start: clampedStart, end: max(clampedStart, min(end, parent.end)))
        let sequential = node.attr("timeContainer") == "seq"
        var cursor = start
        for child in node.children where isTTML(child) {
            try resolveTimes(child, parent: node.time, implicitStart: sequential ? cursor : nil)
            if sequential { cursor = child.time.end }
        }
        if !node.time.end.isFinite {
            let ends = node.children.map(\.time.end)
            if !ends.isEmpty, ends.allSatisfy(\.isFinite) { node.time.end = ends.max()! }
        }
    }

    private func resolveAbsoluteTimes(_ node: XMLNode, parent: InternalTimeRange) throws {
        let begin = try node.attr("begin").map(time)
        let end = try node.attr("end").map(time)
        let duration = try node.attr("dur").map(time)
        let start = begin ?? (node.name == "body" ? 0 : parent.start)
        var declaredEnd = end ?? parent.end
        if let duration {
            declaredEnd = min(declaredEnd, start + duration)
        }
        guard start.isFinite, start >= 0 else {
            throw TTMLDecodingError.invalidTiming("Invalid begin time in \(node.name)")
        }
        if declaredEnd < start {
            let inversion = start - declaredEnd
            guard profile == .amllAbsolute, inversion <= 0.05 else {
                throw TTMLDecodingError.invalidTiming("end precedes begin in \(node.name)")
            }
            diagnostics.append(LyricsDiagnostic(
                severity: .warning,
                code: "ttml.invertedRangeClamped",
                message: "Corrected a small inverted AMLL timing range in <\(node.name)> (\(inversion)s)."
            ))
            declaredEnd = start
        }

        node.time = InternalTimeRange(start: start, end: declaredEnd)
        for child in node.children where isTTML(child) {
            try resolveAbsoluteTimes(child, parent: node.time)
        }

        let timedChildren = node.children.filter(isTTML)
        let childStarts = timedChildren.map(\.time.start).filter(\.isFinite)
        let childEnds = timedChildren.map(\.time.end).filter(\.isFinite)
        if begin == nil, node.name != "body", let first = childStarts.min() {
            node.time.start = first
        }
        if end == nil, duration == nil, let last = childEnds.max() {
            node.time.end = last
        }
        if node.time.end < node.time.start {
            throw TTMLDecodingError.invalidTiming("end precedes begin in \(node.name)")
        }

        for child in timedChildren {
            let outside = child.time.start < node.time.start - 0.000_001
                || (node.time.end.isFinite && child.time.end > node.time.end + 0.000_001)
            if outside {
                diagnostics.append(LyricsDiagnostic(
                    severity: .info,
                    code: "ttml.childOutsideParent",
                    message: "AMLL timing range does not contain <\(child.name)> in <\(node.name)>."
                ))
            }
        }
    }

    func build() throws -> LyricsDocument {
        try Task.checkCancellation()

        let timeBase = root.attr("timeBase", uri: TTMLNamespace.parameter) ?? "media"
        guard timeBase == "media" else {
            throw TTMLDecodingError.invalidTiming("Unsupported TTML timeBase: \(timeBase)")
        }
        frameRate = Double(root.attr("frameRate", uri: TTMLNamespace.parameter) ?? "30") ?? 0
        subFrameRate = Double(root.attr("subFrameRate", uri: TTMLNamespace.parameter) ?? "1") ?? 0
        if let mult = root.attr("frameRateMultiplier", uri: TTMLNamespace.parameter) {
            let n = mult.split(whereSeparator: { $0 == " " || $0 == "\t" }).compactMap { Double($0) }
            guard n.count == 2, n[1] > 0 else {
                throw TTMLDecodingError.invalidTiming("Invalid frameRateMultiplier")
            }
            frameRate *= n[0] / n[1]
        }
        let defaultTickRate = root.attr("frameRate", uri: TTMLNamespace.parameter) == nil
            ? "1"
            : String(frameRate * subFrameRate)
        tickRate = Double(root.attr("tickRate", uri: TTMLNamespace.parameter) ?? defaultTickRate) ?? 0
        guard frameRate > 0, subFrameRate > 0, tickRate > 0 else {
            throw TTMLDecodingError.invalidTiming("Invalid TTML clock rates")
        }

        let all = root.descendants
        let hasLegacyTimedNodes = all.contains { timedElementNames.contains($0.name) && $0.uri.isEmpty }
        if hasLegacyTimedNodes {
            if profile == .w3cRelative {
                throw TTMLDecodingError.unexpectedRoot("Unnamespaced timed content is not valid for the W3C relative profile.")
            }
            diagnostics.append(LyricsDiagnostic(
                severity: .info,
                code: "ttml.legacyNamespaceShadow",
                message: "Accepted legacy AMLL namespace shadows without rewriting the source XML."
            ))
        }
        if all.contains(where: { ["set", "animate", "image", "audio"].contains($0.name) && $0.uri == TTMLNamespace.tt }) {
            diagnostics.append(LyricsDiagnostic(
                severity: .info,
                code: "ttml.embeddedMediaIgnored",
                message: "Embedded media/set/animate are outside the AMLL lyric profile."
            ))
        }
        if all.contains(where: { $0.name == "region" || $0.name == "style" }) {
            diagnostics.append(LyricsDiagnostic(
                severity: .info,
                code: "ttml.styleRegionIgnored",
                message: "Subtitle region/style layout is not applied; lyric typography is supplied by the host."
            ))
        }
        guard let body = root.children.first(where: { $0.name == "body" && isTTML($0) }) else {
            throw TTMLDecodingError.missingBody
        }

        let explicitBodyEnd: Double? = {
            let begin = (try? body.attr("begin").map(time)) ?? 0
            if let dur = body.attr("dur"), let d = try? time(dur), d.isFinite {
                return begin + d
            }
            if let end = body.attr("end"), let e = try? time(end), e.isFinite {
                return e
            }
            return nil
        }()

        try Task.checkCancellation()
        let metadata = collectMetadata(all)
        let declaredTimingMode = resolveDeclaredTimingMode()
        let effectiveParseMode = declaredTimingMode ?? inferTimingMode(body)
        try Task.checkCancellation()
        try resolveTimes(body, parent: InternalTimeRange(start: 0, end: .infinity))

        try Task.checkCancellation()
        let agents = Dictionary(
            all.filter { $0.name == "agent" && $0.uri == TTMLNamespace.metadata }
                .map { ($0.key, $0.attr("type") ?? "person") },
            uniquingKeysWith: { _, b in b }
        )
        // One ordered lookup per paragraph, including repeated languages and background parts.
        var sidecars: [String: [XMLNode]] = [:]
        for entry in all where entry.name == "text" {
            guard let key = entry.attr("for"), !key.isEmpty,
                  let container = entry.parent,
                  container.name == "translation" || container.name == "transliteration" else { continue }
            sidecars[key, default: []].append(entry)
        }
        var lastAgent: String?
        var lastSide = false
        var groups: [LyricGroup] = []

        for p in body.descendants where p.name == "p" && isTTML(p) {
            try Task.checkCancellation()
            let sourceID = p.key.isEmpty ? nil : p.key
            var main = try line(p, sourceID: sourceID, timingMode: effectiveParseMode)
            main.agent = p.inherited("agent", uri: TTMLNamespace.metadata)
                ?? p.attr("agent")
                ?? "v1"
            main.songPart = songPart(for: p)
            main.blockIndex = blockIndex(for: p)

            let kind = agents[main.agent] ?? "person"
            if kind == "group" {
                main.isDuet = false
            } else {
                if lastAgent == nil { lastSide = kind == "other" }
                else if main.agent != lastAgent { lastSide.toggle() }
                main.isDuet = lastSide
                lastAgent = main.agent
            }

            var bg: LyricLine?
            let backgrounds = p.descendants.filter { candidate in
                guard candidate.role == "x-bg" else { return false }
                var parent = candidate.parent
                while let ancestor = parent, ancestor !== p {
                    if ["x-bg", "x-translation", "x-roman"].contains(ancestor.role) { return false }
                    parent = ancestor.parent
                }
                return true
            }
            if let b = backgrounds.first {
                let bgID = b.key.isEmpty ? sourceID.map { "\($0)-bg" } : b.key
                bg = try line(b, sourceID: bgID, timingMode: effectiveParseMode)
                bg?.isBackground = true
                bg?.isDuet = main.isDuet
                if var bgl = bg, !bgl.words.isEmpty {
                    bgl.words[0].text = replacing(Self.leadingParenRegex, in: bgl.words[0].text, with: "")
                    let lastIdx = bgl.words.count - 1
                    bgl.words[lastIdx].text = replacing(Self.trailingParenRegex, in: bgl.words[lastIdx].text, with: "")
                    bg = bgl
                }
            }
            if let sourceID, let entries = sidecars[sourceID] {
                attachSidecars(entries, main: &main, background: &bg)
            }
            groups.append(LyricGroup(main: main, background: bg))

            for (index, b) in backgrounds.dropFirst().enumerated() {
                let extraID = b.key.isEmpty ? sourceID.map { "\($0)-extra-bg-\(index)" } : b.key
                var extra = try line(b, sourceID: extraID, timingMode: effectiveParseMode)
                extra.isBackground = true
                extra.isDuet = main.isDuet
                extra.agent = main.agent
                extra.songPart = main.songPart
                extra.blockIndex = main.blockIndex
                let promotedIndex = groups.count
                groups.append(LyricGroup(main: extra))
                diagnostics.append(LyricsDiagnostic(
                    severity: .warning,
                    code: "ttml.extraBackgroundPromoted",
                    message: "Additional background voice promoted to an independent group.",
                    groupIndex: promotedIndex
                ))
            }
        }

        let explicitTitle = metadata[LyricsMetadataKey.title]?.first ?? metadata["musicName"]?.first
        return LyricsDocument(
            groups: groups,
            title: explicitTitle,
            mediaDuration: explicitBodyEnd,
            declaredTimingMode: declaredTimingMode,
            metadata: metadata,
            diagnostics: diagnostics
        )
    }

    private func appendMetadata(_ value: String?, key: String, into metadata: inout [String: [String]]) {
        guard let value else { return }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !metadata[key, default: []].contains(trimmed) {
            metadata[key, default: []].append(trimmed)
        }
    }

    private func collectMetadata(_ all: [XMLNode]) -> [String: [String]] {
        var metadata: [String: [String]] = [:]
        appendMetadata("ttml", key: LyricsMetadataKey.sourceFormat, into: &metadata)
        appendMetadata(root.attr("lang", uri: TTMLNamespace.xml), key: "language", into: &metadata)
        if let rawTiming = root.attr("timing", uri: TTMLNamespace.itunes) {
            appendMetadata(rawTiming, key: "timingMode", into: &metadata)
        }

        for node in all {
            if node.name == "meta", TTMLNamespace.matches(node.uri, expected: TTMLNamespace.amll),
               let key = node.attr("key"), let value = node.attr("value") {
                appendMetadata(value, key: key, into: &metadata)
                if key == "musicName" {
                    appendMetadata(value, key: LyricsMetadataKey.title, into: &metadata)
                }
            }
            if node.name == "title", node.uri == TTMLNamespace.metadata {
                appendMetadata(node.text, key: LyricsMetadataKey.title, into: &metadata)
            }
            if node.name == "songwriter", node.parent?.name == "songwriters" {
                appendMetadata(node.text, key: "songwriters", into: &metadata)
            }
            if node.name == "agent", node.uri == TTMLNamespace.metadata, !node.key.isEmpty {
                let prefix = "agent.\(node.key)"
                appendMetadata(node.attr("type"), key: "\(prefix).type", into: &metadata)
                appendMetadata(node.text, key: "\(prefix).name", into: &metadata)
            }
        }
        return metadata
    }

    private func resolveDeclaredTimingMode() -> LyricsTimingMode? {
        if let raw = root.attr("timing", uri: TTMLNamespace.itunes)?.lowercased() {
            if raw == "line" { return .line }
            if raw == "word" { return .word }
        }
        return nil
    }

    private func inferTimingMode(_ body: XMLNode) -> LyricsTimingMode {
        let hasTimedWordSpan = body.descendants.contains { node in
            guard node.name == "span", isTTML(node) else { return false }
            guard node.role != "x-bg" else { return false }
            var current: XMLNode? = node
            while let candidate = current, candidate !== body {
                if candidate.role == "x-translation" || candidate.role == "x-roman" { return false }
                current = candidate.parent
            }
            return node.attr("begin") != nil || node.attr("end") != nil || node.attr("dur") != nil
        }
        return hasTimedWordSpan ? .word : .line
    }

    private func songPart(for line: XMLNode) -> String? {
        var ancestor = line.parent
        while let node = ancestor {
            if node.name == "div" {
                let value = node.attr("song-part", uri: TTMLNamespace.itunes)
                    ?? node.attr("songPart", uri: TTMLNamespace.itunes)
                if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return value.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            ancestor = node.parent
        }
        return nil
    }

    private func blockIndex(for line: XMLNode) -> Int {
        var ancestor = line.parent
        while let node = ancestor {
            if node.name == "div" {
                let identifier = ObjectIdentifier(node)
                if let existing = blockIndices[identifier] { return existing }
                nextBlockIndex += 1
                blockIndices[identifier] = nextBlockIndex
                return nextBlockIndex
            }
            if node.name == "body" { break }
            ancestor = node.parent
        }
        nextBlockIndex += 1
        return nextBlockIndex
    }

    private func replacing(_ regex: NSRegularExpression, in text: String, with template: String) -> String {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }

    func normalized(_ text: String, in node: XMLNode) -> String {
        if node.preservesSpace { return text }
        if text.contains("\n"), text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "" }
        return replacing(Self.whitespaceRegex, in: text, with: " ")
    }

    func line(_ node: XMLNode, sourceID: String?, timingMode: LyricsTimingMode) throws -> LyricLine {
        var words: [LyricWord] = []
        var translations: [LyricTextLayer] = []
        var romans: [LyricTextLayer] = []
        var timed = false
        let wordTiming = timingMode == .word

        func visit(_ current: XMLNode) {
            for item in current.content {
                switch item {
                case .text(let text):
                    let t = normalized(text, in: current)
                    if !t.isEmpty {
                        words.append(LyricWord(text: t, range: current.time.asLyricRange))
                    }
                case .node(let child):
                    if child.role == "x-bg" { continue }
                    if child.role == "x-translation" || child.role == "x-roman" {
                        let layer = inlineLayer(child)
                        if child.role == "x-translation" { translations.append(layer) } else { romans.append(layer) }
                        continue
                    }
                    if child.name == "br" {
                        words.append(LyricWord(text: "\n", range: current.time.asLyricRange))
                        continue
                    }
                    if child.rubyRole == "container" {
                        let base = child.descendants.filter { $0.rubyRole == "base" }.map(\.text).joined()
                        let ruby = child.descendants.filter { $0.rubyRole == "text" }.map {
                            RubySyllable(
                                text: normalized($0.text, in: $0),
                                range: (wordTiming ? $0.time : node.time).asLyricRange
                            )
                        }
                        var w = LyricWord(
                            sourceID: child.key.isEmpty ? nil : child.key,
                            text: base,
                            range: (wordTiming ? child.time : node.time).asLyricRange,
                            ruby: ruby
                        )
                        w.isObscene = child.attributes.contains { $0.key.hasSuffix(":obscene") && $0.value == "true" }
                        words.append(w)
                        timed = timed || (wordTiming && (child.attr("begin") != nil || ruby.contains { $0.range != node.time.asLyricRange }))
                        continue
                    }
                    if !isTTML(child) { continue }
                    let nested = child.children.contains { $0.name == "span" || $0.name == "br" }
                    if nested { visit(child); continue }
                    let t = normalized(child.text, in: child)
                    if !t.isEmpty {
                        var word = LyricWord(
                            sourceID: child.key.isEmpty ? nil : child.key,
                            text: t,
                            range: (wordTiming ? child.time : node.time).asLyricRange
                        )
                        word.isObscene = child.attributes.contains { $0.key.hasSuffix(":obscene") && $0.value == "true" }
                        word.emptyBeat = child.attributes.first { $0.key.hasSuffix(":empty-beat") }.flatMap { Int($0.value) }
                        words.append(word)
                        timed = timed || (wordTiming && (child.attr("begin") != nil || child.attr("end") != nil || child.attr("dur") != nil))
                    }
                }
            }
        }

        visit(node)
        if !node.preservesSpace {
            while words.first?.text == " " { words.removeFirst() }
            while words.last?.text == " " { words.removeLast() }
            if !words.isEmpty {
                words[0].text = replacing(Self.leadingSpacesRegex, in: words[0].text, with: "")
                let last = words.count - 1
                words[last].text = replacing(Self.trailingSpacesRegex, in: words[last].text, with: "")
            }
        }
        if !timed, !words.isEmpty {
            words = [LyricWord(text: words.map(\.text).joined(), range: node.time.asLyricRange)]
        }
        guard node.time.end.isFinite || words.isEmpty else {
            throw TTMLDecodingError.invalidTiming("Unbounded lyric \(sourceID ?? "<unnamed>"): provide end or dur")
        }
        return LyricLine(
            sourceID: sourceID,
            range: node.time.asLyricRange,
            words: words,
            translations: translations,
            romanizations: romans,
            isWordTimed: timed,
            language: node.language
        )
    }

    /// Inline translations and romanizations may have their own timing even if
    /// the foreground is line-timed. Use resolved times (including relative TTML).
    private func inlineLayer(_ node: XMLNode) -> LyricTextLayer {
        var words: [LyricWord] = []
        var pendingText = ""
        for item in node.content {
            switch item {
            case .text(let text):
                pendingText += normalized(text, in: node)
            case .node(let span):
                guard span.name == "span", isTTML(span),
                      span.attr("begin") != nil || span.attr("end") != nil || span.attr("dur") != nil else {
                    pendingText += normalized(span.text, in: span)
                    continue
                }
                if !words.isEmpty {
                    words[words.count - 1].text += pendingText
                    pendingText = ""
                }
                words.append(LyricWord(
                    sourceID: span.key.isEmpty ? nil : span.key,
                    text: pendingText + normalized(span.text, in: span),
                    range: span.time.asLyricRange
                ))
                pendingText = ""
            }
        }
        guard !words.isEmpty else {
            let text = node.preservesSpace ? pendingText : pendingText.trimmingCharacters(in: .whitespacesAndNewlines)
            return LyricTextLayer(language: node.language, text: text)
        }
        let last = words.count - 1
        words[last].text += pendingText
        if !node.preservesSpace {
            words[0].text = replacing(Self.leadingSpacesRegex, in: words[0].text, with: "")
            words[last].text = replacing(Self.trailingSpacesRegex, in: words[last].text, with: "")
        }
        return LyricTextLayer(language: node.language, words: words)
    }

    func attachSidecars(_ entries: [XMLNode], main: inout LyricLine, background: inout LyricLine?) {
        for entry in entries {
            guard let container = entry.parent else { continue }
            func layer(_ n: XMLNode) -> LyricTextLayer {
                var timedWords: [LyricWord] = []
                var hasAnyTimedChild = false
                for item in n.content {
                    switch item {
                    case .text(let t):
                        let norm = normalized(t, in: n)
                        if !norm.isEmpty, !timedWords.isEmpty {
                            // Attach inter-syllable whitespace onto the previous timed token so
                            // `LyricTextLayer.text` reconstructs spacing faithfully.
                            timedWords[timedWords.count - 1].text += norm
                        }
                    case .node(let c):
                        guard c.role != "x-bg" else { continue }
                        if let b = c.attr("begin"), let e = c.attr("end"),
                           let start = try? time(b), let end = try? time(e) {
                            hasAnyTimedChild = true
                            timedWords.append(LyricWord(
                                sourceID: c.key.isEmpty ? nil : c.key,
                                text: normalized(c.text, in: c),
                                range: LyricRange(start: start, end: end)
                            ))
                        }
                    }
                }
                if hasAnyTimedChild {
                    if !timedWords.isEmpty {
                        timedWords[0].text = replacing(Self.leadingSpacesRegex, in: timedWords[0].text, with: "")
                        let last = timedWords.count - 1
                        timedWords[last].text = replacing(Self.trailingSpacesRegex, in: timedWords[last].text, with: "")
                    }
                    return LyricTextLayer(language: entry.language, words: timedWords)
                }
                let text = n.content.map { item -> String in
                    switch item {
                    case .text(let t): return normalized(t, in: n)
                    case .node(let c): return c.role == "x-bg" ? "" : c.text
                    }
                }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                return LyricTextLayer(language: entry.language, text: text)
            }
            if container.name == "translation" {
                main.translations.append(layer(entry))
            } else {
                main.romanizations.append(layer(entry))
            }
            if let bg = entry.children.first(where: { $0.role == "x-bg" }), background != nil {
                if container.name == "translation" {
                    background?.translations.append(layer(bg))
                } else {
                    background?.romanizations.append(layer(bg))
                }
            }
        }
    }
}
