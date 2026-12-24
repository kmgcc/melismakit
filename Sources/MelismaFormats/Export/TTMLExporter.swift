import Foundation
import MelismaModel

/// Serializes `MelismaModel.LyricsDocument` to absolute-time TTML.
internal enum TTMLExporter {
    internal static func export(
        _ document: LyricsDocument,
        options: LyricsExportOptions
    ) -> LyricsExportResult {
        var diagnostics: [LyricsExportDiagnostic] = []

        // 1. Prepare a closed working copy without mutating the caller's document.
        let (closedGroups, autoClosedCount) = closingOpenRanges(in: document)
        if autoClosedCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .openLineAutoClosed,
                affectedCount: autoClosedCount,
                message: "Auto-closed \(autoClosedCount) open line(s) to produce valid TTML end timestamps."
            ))
        }

        // 2. Collect feature flags & export loss diagnostics (if caller disabled optional sections).
        var hasRuby = false
        var hasWordAttributesForWordRoman = 0
        var affectedTranslationCount = 0
        var affectedRomanizationCount = 0
        var anyWordTimed = false

        for group in closedGroups {
            let lines = [group.main] + (group.background.map { [$0] } ?? [])
            for line in lines {
                if line.isWordTimed || line.hasEffectiveWordTiming {
                    anyWordTimed = true
                }
                for word in line.words {
                    if !word.ruby.isEmpty {
                        hasRuby = true
                        anyWordTimed = true
                    }
                    if word.isObscene || word.emptyBeat != nil {
                        anyWordTimed = true
                    }
                    if !word.romanization.isEmpty {
                        hasWordAttributesForWordRoman += 1
                    }
                }
                affectedTranslationCount += line.translations.filter {
                    sideLayerLosesInformation($0, included: options.includeTranslations)
                }.count
                affectedRomanizationCount += line.romanizations.filter {
                    sideLayerLosesInformation($0, included: options.includeRomanizations)
                }.count
            }
        }

        if affectedTranslationCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .translations,
                affectedCount: affectedTranslationCount,
                message: "Translation content, timing or word attributes could not be preserved (\(affectedTranslationCount) layer(s))."
            ))
        }
        if affectedRomanizationCount > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .romanizations,
                affectedCount: affectedRomanizationCount,
                message: "Romanization content, timing or word attributes could not be preserved (\(affectedRomanizationCount) layer(s))."
            ))
        }
        if hasWordAttributesForWordRoman > 0 {
            diagnostics.append(LyricsExportDiagnostic(
                kind: .wordAttributes,
                affectedCount: hasWordAttributesForWordRoman,
                message: "Per-word romanization strings cannot be represented on word spans (\(hasWordAttributesForWordRoman) word(s))."
            ))
        }
        if !options.includeMetadata {
            var omittedKeys = Set(document.metadata.keys.filter { !ExportFormatting.isInternalMetadataKey($0) })
            if let title = document.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                omittedKeys.insert(LyricsMetadataKey.title)
            }
            if !omittedKeys.isEmpty {
                diagnostics.append(LyricsExportDiagnostic(
                    kind: .metadata,
                    affectedCount: omittedKeys.count,
                    message: "Document metadata was omitted by export options (\(omittedKeys.count) key(s))."
                ))
            }
        }

        // 3. Determine timing mode and agents.
        let effectiveMode: LyricsTimingMode = {
            if anyWordTimed { return .word }
            return document.declaredTimingMode ?? .line
        }()

        let agents = collectAgents(from: document, groups: closedGroups)

        // 4. Assemble XML document.
        let pretty = options.prettyPrintXML
        let nl = pretty ? "\n" : ""
        func indent(_ level: Int) -> String {
            pretty ? String(repeating: "  ", count: level) : ""
        }

        var xml = ""
        xml.reserveCapacity(max(256, closedGroups.count * 160))

        // Root <tt>
        var rootAttrs: [String] = [
            #"xmlns="http://www.w3.org/ns/ttml""#,
            #"xmlns:ttm="http://www.w3.org/ns/ttml#metadata""#,
            #"xmlns:amll="http://www.example.com/ns/amll""#,
            #"xmlns:itunes="http://itunes.apple.com/lyric-ttml-extensions""#,
        ]
        if hasRuby {
            rootAttrs.append(#"xmlns:tts="http://www.w3.org/ns/ttml#styling""#)
        }
        rootAttrs.append("itunes:timing=\"\(effectiveMode.rawValue)\"")
        if let docLang = document.metadata["language"]?.first,
           !docLang.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rootAttrs.append("xml:lang=\"\(ExportFormatting.escapeXML(docLang))\"")
        }
        xml += "<tt \(rootAttrs.joined(separator: " "))>\(nl)"

        // <head><metadata>
        xml += "\(indent(1))<head>\(nl)"
        xml += "\(indent(2))<metadata>\(nl)"
        for agent in agents {
            if let name = agent.name, !name.isEmpty {
                xml += "\(indent(3))<ttm:agent type=\"\(ExportFormatting.escapeXML(agent.type))\" xml:id=\"\(ExportFormatting.escapeXML(agent.id))\"><ttm:name type=\"full\">\(ExportFormatting.escapeXML(name))</ttm:name></ttm:agent>\(nl)"
            } else {
                xml += "\(indent(3))<ttm:agent type=\"\(ExportFormatting.escapeXML(agent.type))\" xml:id=\"\(ExportFormatting.escapeXML(agent.id))\"/>\(nl)"
            }
        }

        if options.includeMetadata {
            if let title = document.title ?? document.metadata[LyricsMetadataKey.title]?.first,
               !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                xml += "\(indent(3))<ttm:title>\(ExportFormatting.escapeXML(title))</ttm:title>\(nl)"
            }

            let sortedKeys = document.metadata.keys.sorted()
            for key in sortedKeys {
                guard !ExportFormatting.isInternalMetadataKey(key),
                      key != LyricsMetadataKey.title else {
                    continue
                }
                for value in document.metadata[key] ?? [] {
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { continue }
                    xml += "\(indent(3))<amll:meta key=\"\(ExportFormatting.escapeXML(key))\" value=\"\(ExportFormatting.escapeXML(trimmed))\"/>\(nl)"
                }
            }
        }

        xml += "\(indent(2))</metadata>\(nl)"
        xml += "\(indent(1))</head>\(nl)"

        // <body>
        var bodyAttrString = ""
        if let mediaDuration = document.mediaDuration, mediaDuration.isFinite, mediaDuration >= 0 {
            bodyAttrString = " dur=\"\(ExportFormatting.ttmlTimestamp(mediaDuration))\""
        }

        if closedGroups.isEmpty {
            xml += "\(indent(1))<body\(bodyAttrString)></body>\(nl)"
        } else {
            xml += "\(indent(1))<body\(bodyAttrString)>\(nl)"
            let blocks = partitionIntoDivBlocks(closedGroups)
            var lineCounter = 0

            for block in blocks {
                let divBegin = block.groups.map { groupStart($0) }.min() ?? 0
                let divEnd = block.groups.map { groupEnd($0) }.max() ?? divBegin
                var divAttrs = [
                    "begin=\"\(ExportFormatting.ttmlTimestamp(divBegin))\"",
                    "end=\"\(ExportFormatting.ttmlTimestamp(divEnd))\"",
                ]
                if let songPart = block.songPart, !songPart.isEmpty {
                    divAttrs.append("itunes:song-part=\"\(ExportFormatting.escapeXML(songPart))\"")
                }
                xml += "\(indent(2))<div \(divAttrs.joined(separator: " "))>\(nl)"

                for group in block.groups {
                    lineCounter += 1
                    let pBegin = groupStart(group)
                    let pEnd = groupEnd(group)
                    let agentID = resolvedAgentID(for: group.main, knownAgents: agents)
                    let key = (group.main.sourceID?.isEmpty == false) ? group.main.sourceID! : "L\(lineCounter)"

                    var pAttrs = [
                        "begin=\"\(ExportFormatting.ttmlTimestamp(pBegin))\"",
                        "end=\"\(ExportFormatting.ttmlTimestamp(pEnd))\"",
                        "ttm:agent=\"\(ExportFormatting.escapeXML(agentID))\"",
                        "itunes:key=\"\(ExportFormatting.escapeXML(key))\"",
                    ]
                    if !group.main.language.isEmpty {
                        pAttrs.append("xml:lang=\"\(ExportFormatting.escapeXML(group.main.language))\"")
                    }

                    xml += "\(indent(3))<p \(pAttrs.joined(separator: " "))>"
                    xml += renderLineBody(group.main)

                    if let bg = group.background {
                        let bgBegin = ExportFormatting.ttmlTimestamp(bg.range.start)
                        let bgEnd = ExportFormatting.ttmlTimestamp(bg.range.end ?? bg.range.start)
                        xml += "<span ttm:role=\"x-bg\" begin=\"\(bgBegin)\" end=\"\(bgEnd)\">"
                        xml += renderLineBody(bg)
                        xml += renderSideLayers(bg, options: options)
                        xml += "</span>"
                    }

                    xml += renderSideLayers(group.main, options: options)
                    xml += "</p>\(nl)"
                }

                xml += "\(indent(2))</div>\(nl)"
            }
            xml += "\(indent(1))</body>\(nl)"
        }

        xml += "</tt>"

        return LyricsExportResult(text: xml, format: .ttml, diagnostics: diagnostics)
    }

    // MARK: - Open Range Auto-Closing (Temporary Copy)

    private static func closingOpenRanges(in document: LyricsDocument) -> ([LyricGroup], Int) {
        var groups = document.groups
        var autoClosedCount = 0

        let mediaDuration: Double? = {
            guard let dur = document.mediaDuration,
                  (0...LyricsTimestamp.latestPlausibleTime).contains(dur) else { return nil }
            return dur
        }()

        func nextStart(after index: Int, greaterThan start: Double) -> Double? {
            guard index + 1 < groups.count else { return nil }
            for j in (index + 1)..<groups.count where !groups[j].main.isBackground {
                let s = groups[j].main.range.start
                if s > start && s <= LyricsTimestamp.latestPlausibleTime { return s }
            }
            return nil
        }

        func closeLine(_ line: inout LyricLine, fallbackEnd: Double?) {
            let safeStart = (line.range.start.isFinite && line.range.start >= 0) ? line.range.start : 0
            line.range.start = safeStart

            // Close any open words first.
            for idx in line.words.indices {
                let ws = (line.words[idx].range.start.isFinite && line.words[idx].range.start >= 0)
                    ? line.words[idx].range.start
                    : safeStart
                line.words[idx].range.start = ws
                if line.words[idx].range.end == nil || line.words[idx].range.end?.isFinite == false {
                    if let nextWord = line.words[(idx + 1)...].first(where: { !$0.isWhitespaceOnly }) {
                        line.words[idx].range.end = max(ws, nextWord.range.start)
                    } else if let lineEnd = line.range.end, lineEnd.isFinite {
                        line.words[idx].range.end = max(ws, lineEnd)
                    } else if let fallbackEnd, fallbackEnd >= ws {
                        line.words[idx].range.end = fallbackEnd
                    } else {
                        line.words[idx].range.end = ws + (line.isWordTimed
                            ? LyricsDurationEstimate.word(line.words[idx].text)
                            : LyricsDurationEstimate.line(line.text))
                    }
                } else if let we = line.words[idx].range.end, we < ws {
                    line.words[idx].range.end = ws
                }
            }

            if line.range.end == nil || line.range.end?.isFinite == false {
                let candidate: Double
                if let maxWordEnd = line.words.compactMap(\.range.end).max(), line.isWordTimed {
                    candidate = max(safeStart, maxWordEnd)
                } else if let fallbackEnd, fallbackEnd >= safeStart {
                    candidate = fallbackEnd
                } else {
                    candidate = safeStart + LyricsDurationEstimate.line(line.text)
                }
                line.range.end = candidate
                if line.words.count == 1, !line.isWordTimed {
                    line.words[0].range.end = candidate
                }
                autoClosedCount += 1
            } else if let le = line.range.end, le < safeStart {
                line.range.end = safeStart
            }
        }

        for i in groups.indices {
            let start = groups[i].main.range.start
            let fallback = nextStart(after: i, greaterThan: start) ?? mediaDuration
            closeLine(&groups[i].main, fallbackEnd: fallback)
            if var bg = groups[i].background {
                let bgFallback = groups[i].main.range.end ?? fallback
                closeLine(&bg, fallbackEnd: bgFallback)
                groups[i].background = bg
            }
        }

        return (groups, autoClosedCount)
    }

    // MARK: - Agents & Div Partitioning

    private struct AgentDecl {
        var id: String
        var type: String
        var name: String?
    }

    private static func collectAgents(from document: LyricsDocument, groups: [LyricGroup]) -> [AgentDecl] {
        var declaredIDs = Set<String>()
        var agents: [AgentDecl] = []

        func addAgent(id: String, defaultType: String) {
            guard declaredIDs.insert(id).inserted else { return }
            let type = document.metadata["agent.\(id).type"]?.first ?? defaultType
            let name = document.metadata["agent.\(id).name"]?.first
            agents.append(AgentDecl(id: id, type: type, name: name))
        }

        addAgent(id: "v1", defaultType: "person")
        let hasDuet = groups.contains { $0.main.isDuet || $0.main.agent == "v2" }
        if hasDuet {
            addAgent(id: "v2", defaultType: "other")
        }

        // Include any additional agents referenced by lines or metadata.
        for group in groups {
            let a = group.main.agent
            if !a.isEmpty {
                addAgent(id: a, defaultType: group.main.isDuet ? "other" : "person")
            }
        }
        for key in document.metadata.keys.sorted() where key.hasPrefix("agent.") && key.hasSuffix(".type") {
            let id = String(key.dropFirst("agent.".count).dropLast(".type".count))
            if !id.isEmpty {
                addAgent(id: id, defaultType: "person")
            }
        }

        return agents
    }

    private static func resolvedAgentID(for line: LyricLine, knownAgents: [AgentDecl]) -> String {
        if !line.agent.isEmpty && line.agent != "v1" && line.agent != "v2" {
            return line.agent
        }
        return line.isDuet ? "v2" : "v1"
    }

    private struct DivBlock {
        var blockIndex: Int?
        var songPart: String?
        var groups: [LyricGroup]
    }

    private static func partitionIntoDivBlocks(_ groups: [LyricGroup]) -> [DivBlock] {
        var blocks: [DivBlock] = []
        for group in groups {
            let blockIdx = group.main.blockIndex
            let part = group.main.songPart?.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedPart = (part?.isEmpty == false) ? part : nil

            if var last = blocks.last,
               last.blockIndex == blockIdx,
               last.songPart == normalizedPart {
                last.groups.append(group)
                blocks[blocks.count - 1] = last
            } else {
                blocks.append(DivBlock(blockIndex: blockIdx, songPart: normalizedPart, groups: [group]))
            }
        }
        return blocks
    }

    private static func groupStart(_ group: LyricGroup) -> Double {
        if let bg = group.background {
            return min(group.main.range.start, bg.range.start)
        }
        return group.main.range.start
    }

    private static func groupEnd(_ group: LyricGroup) -> Double {
        let mainEnd = group.main.range.end ?? group.main.range.start
        if let bg = group.background {
            return max(mainEnd, bg.range.end ?? bg.range.start)
        }
        return mainEnd
    }

    // MARK: - Line Content & Side Layer Rendering

    private static func renderLineBody(_ line: LyricLine) -> String {
        let needsWordSpans = line.isWordTimed
            || line.hasEffectiveWordTiming
            || line.words.contains { !$0.ruby.isEmpty || $0.isObscene || $0.emptyBeat != nil }

        if !needsWordSpans {
            let pieces = line.text.components(separatedBy: "\n")
            return pieces.map(ExportFormatting.escapeXML).joined(separator: "<br/>")
        }

        var xml = ""
        for word in line.words {
            if word.text == "\n" {
                xml += "<br/>"
                continue
            }
            if word.isHorizontalSpacing {
                xml += ExportFormatting.escapeXML(word.text)
                continue
            }

            let begin = ExportFormatting.ttmlTimestamp(word.range.start)
            let end = ExportFormatting.ttmlTimestamp(word.range.end ?? word.range.start)
            var extraAttrs = ""
            if word.isObscene {
                extraAttrs += #" amll:obscene="true""#
            }
            if let emptyBeat = word.emptyBeat {
                extraAttrs += #" amll:empty-beat="\#(emptyBeat)""#
            }

            if !word.ruby.isEmpty {
                xml += "<span tts:ruby=\"container\" begin=\"\(begin)\" end=\"\(end)\"\(extraAttrs)>"
                xml += "<span tts:ruby=\"base\">\(ExportFormatting.escapeXML(word.text))</span>"
                xml += "<span tts:ruby=\"textContainer\">"
                for syllable in word.ruby {
                    let rBegin = ExportFormatting.ttmlTimestamp(syllable.range.start)
                    let rEnd = ExportFormatting.ttmlTimestamp(syllable.range.end ?? syllable.range.start)
                    xml += "<span tts:ruby=\"text\" begin=\"\(rBegin)\" end=\"\(rEnd)\">\(ExportFormatting.escapeXML(syllable.text))</span>"
                }
                xml += "</span></span>"
            } else if word.text.contains("\n") {
                let parts = word.text.components(separatedBy: "\n")
                for (idx, part) in parts.enumerated() {
                    if idx > 0 { xml += "<br/>" }
                    if !part.isEmpty {
                        xml += "<span begin=\"\(begin)\" end=\"\(end)\"\(extraAttrs)>\(ExportFormatting.escapeXML(part))</span>"
                    }
                }
            } else {
                xml += "<span begin=\"\(begin)\" end=\"\(end)\"\(extraAttrs)>\(ExportFormatting.escapeXML(word.text))</span>"
            }
        }
        return xml
    }

    private static func sideLayerLosesInformation(_ layer: LyricTextLayer, included: Bool) -> Bool {
        guard included else { return !layer.text.isEmpty || layer.isWordTimed }
        return layer.words.contains { word in
            !word.range.isClosed || !word.ruby.isEmpty || word.isObscene
                || word.emptyBeat != nil || !word.romanization.isEmpty
                || !ExportFormatting.isRepresentable(word.range.start, precision: .milliseconds)
                || !ExportFormatting.isRepresentable(word.range.end, precision: .milliseconds)
        }
    }

    private static func renderSideLayers(_ line: LyricLine, options: LyricsExportOptions) -> String {
        var xml = ""
        func append(_ layer: LyricTextLayer, role: String, fallbackLanguage: String = "") {
            guard !layer.text.isEmpty || layer.isWordTimed else { return }
            let lang = layer.language.isEmpty ? fallbackLanguage : layer.language
            let langAttr = lang.isEmpty ? "" : " xml:lang=\"\(ExportFormatting.escapeXML(lang))\""
            xml += "<span ttm:role=\"\(role)\"\(langAttr) xml:space=\"preserve\">"
            // Open or malformed timing has no faithful inline representation. Keep its
            // text instead of inventing timestamps, and report the affected layer.
            if case .timed(let words) = layer.content, words.allSatisfy({ $0.range.isClosed }) {
                for word in words {
                    let begin = ExportFormatting.ttmlTimestamp(word.range.start)
                    let end = ExportFormatting.ttmlTimestamp(word.range.end ?? word.range.start)
                    let key = word.sourceID.map { " itunes:key=\"\(ExportFormatting.escapeXML($0))\"" } ?? ""
                    xml += "<span begin=\"\(begin)\" end=\"\(end)\"\(key)>\(ExportFormatting.escapeXML(word.text))</span>"
                }
            } else {
                xml += ExportFormatting.escapeXML(layer.text)
            }
            xml += "</span>"
        }
        if options.includeTranslations {
            for layer in line.translations {
                append(layer, role: "x-translation", fallbackLanguage: options.defaultTranslationLanguage)
            }
        }
        if options.includeRomanizations {
            for layer in line.romanizations {
                append(layer, role: "x-roman")
            }
        }
        return xml
    }
}
