#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
import CoreText
import NaturalLanguage

struct TextAtom {
    var word: LyricWord
    var chunk = 0
    var emphasis: EmphasisEnvelope?
    var characterOffset = 0
    /// Wrapped fragments share one authored time range and one sweep.
    var isContinuation = false
    /// Index of the authored word this atom was cut from.
    var source = 0
    /// This character's own romanization syllable, when the word's
    /// romanization has exactly one syllable per character.
    var syllable: String?
}

struct GlyphPlacement {
    var text: String
    var origin: CGPoint
    var width: Double
    var font: CTFont
    var characterIndex: Int?
}

struct WordPlacement {
    var atom: TextAtom
    var rect: CGRect
    var pieces: [GlyphPlacement]
    var width: Double
    var fontSize: Double
    var fadeHeight: Double
}

struct LineTextLayout {
    var words: [WordPlacement]
    var sublines: [GlyphPlacement]
    var height: Double
    var width: Double
    var fontSize: Double
    var isDynamic: Bool
    var mainLineCount: Int = 1
    var sublineCount: Int = 0
    var horizontalAlignment: LyricsHorizontalAlignment = .left
    /// Width needed about the chosen anchor to enclose every shaped glyph.
    /// Includes overhang, so an out-of-column glyph is not hidden by merely measuring its span.
    var inkWidth: Double = 0
}

struct GroupTextLayout {
    var main: LineTextLayout
    var background: LineTextLayout?
    var padding: Double
    var gap: Double
    var width: Double
    /// One main row without wrapping, annotations, translations or backing vocals.
    var singleRowHeight: Double {
        main.fontSize * Self.lineHeightFactor + main.fontSize * Self.mainBottomInsetFactor + padding * 2
    }
    fileprivate static let lineHeightFactor = 1.42
    fileprivate static let mainBottomInsetFactor = 0.05

    var collapsedHeight: Double { main.height + padding*2 }
    var expandedHeight: Double { collapsedHeight + (background.map { $0.height+gap } ?? 0) }
    var visualLineWeight: Double {
        Double(max(1, main.mainLineCount)) + Double(max(0, main.sublineCount)) * 0.45
    }
}

final class TextLayoutEngine {
    private(set) var layoutCount = 0
    // Reuse the word tokenizer across rows. Constructing one for each word
    // repeatedly initializes NaturalLanguage's language resources during
    // the entry reflow on the main thread.
    private let wordTokenizer = NLTokenizer(unit: .word)

    // Named weights and numeric axis values may differ (e.g. SF Semibold vs 600).
    private struct FontKey: Hashable {
        var family: String?
        var size: Double
        var weight: LyricsFontWeight
        var fallback: String?
    }
    private var fontCache: [FontKey: CTFont] = [:]
    private var staticFamilyCache: [String: [FontMember]] = [:]

    private struct MeasureKey: Hashable {
        var text: String
        var family: String?
        var familyCJK: String?
        var size: Double
        var weight: LyricsFontWeight
    }
    private var runCache: [MeasureKey: [(text: String, font: CTFont)]] = [:]
    private var widthCache: [MeasureKey: Double] = [:]

    /// Called before installing a new document: clears text-level caches (whose keys vary
    /// per song) while retaining font-level caches for reuse across track switches.
    func beginInstall() {
        runCache.removeAll(keepingCapacity: false)
        widthCache.removeAll(keepingCapacity: false)
    }

    /// Clears text-level measurement caches and releases backing hash storage.
    func clear() {
        runCache.removeAll(keepingCapacity: false)
        widthCache.removeAll(keepingCapacity: false)
    }

    private func normalizedFamily(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed != "system-ui" else { return nil }
        return trimmed
    }

    private struct RowMetrics {
        var halfLeading: Double
        var baseline: Double
    }

    /// Keep one baseline across scripts and successive lines, independent of
    /// which particular glyphs happen to have ascenders, descenders, or accents.
    /// The row advance already includes leading: distribute it above and below
    /// the shared typographic box instead of leaving all of it under the ink.
    private func rowMetrics(_ config: LyricsConfiguration, size: Double, advance: Double) -> RowMetrics {
        let latin = font(config, size: size, text: "A")
        let cjk = font(config, size: size, text: "中")
        let ascent = Double(max(CTFontGetAscent(latin), CTFontGetAscent(cjk)))
        let descent = Double(max(CTFontGetDescent(latin), CTFontGetDescent(cjk)))
        let halfLeading = (advance - ascent - descent) / 2
        return RowMetrics(halfLeading: halfLeading, baseline: halfLeading + ascent)
    }

    /// Convert a row's shared baseline into the top-origin used by glyph masks
    /// for one font run.
    private func glyphOriginY(top: Double, baselineAscent: Double, font: CTFont) -> Double {
        top + baselineAscent - Double(CTFontGetAscent(font))
    }

    private func measureKey(_ text: String, _ config: LyricsConfiguration, _ size: Double) -> MeasureKey {
        MeasureKey(
            text: text,
            family: normalizedFamily(config.typography.fontFamily),
            familyCJK: normalizedFamily(config.typography.cjkFontFamily),
            size: size,
            weight: config.resolvedFontWeight
        )
    }

    func group(_ group: PreparedGroup, width: Double, config: LyricsConfiguration, dynamic: Bool, hasDuet: Bool) -> GroupTextLayout {
        layoutCount += 1
        let size = config.resolvedFontSize(for: width)
        let pad = config.resolvedHorizontalPadding(for: width)
        let inner = max(20, width - pad * 2)
        let content: Double
        if width <= 500 {
            content = max(10, hasDuet ? inner * 0.88 : inner)
        } else {
            content = max(10, hasDuet ? inner * 0.85 - size * 0.2 : inner - size * 0.4)
        }
        let naturalWrap = config.usesNaturalWrapping(for: width)
        // Alignment is physical, not a reversal of glyphs or timed spans. If either
        // singer uses the opposite lane, preserve both original lane alignments.
        func alignment(for line: LyricLine) -> LyricsHorizontalAlignment {
            if line.isDuet { return .right }
            return hasDuet ? .left : config.layout.horizontalAlignment
        }
        let backgroundLayout: LineTextLayout? = group.background.map { bgLine in
            var bgConfig = config
            let bgFamily = normalizedFamily(config.typography.backgroundFontFamily)
            bgConfig.typography.fontFamily = bgFamily ?? config.typography.fontFamily
            bgConfig.typography.cjkFontFamily = bgFamily ?? config.typography.cjkFontFamily
            bgConfig.typography.fontWeight = config.resolvedBackgroundFontWeight
            let bgSize = config.resolvedBackgroundFontSize(for: width)
            return line(bgLine, alignment: alignment(for: bgLine), authored: group.source.background, width: content, viewportWidth: width, config: bgConfig, dynamic: dynamic, fontSize: bgSize, naturalWrap: naturalWrap)
        }
        return GroupTextLayout(
            main: line(group.main, alignment: alignment(for: group.main), authored: group.source.main, width: content, viewportWidth: width, config: config, dynamic: dynamic, fontSize: size, naturalWrap: naturalWrap),
            background: backgroundLayout,
            padding: size * 0.4,
            gap: size * 0.3,
            width: width
        )
    }

    /// Resolve one concrete face for the script represented by `text`.
    /// When `fontFamily` / `cjkFontFamily` is `nil`, delegates cleanly to the
    /// system font and Apple's native cross-script fallback chain.
    fileprivate func font(_ config: LyricsConfiguration, size: Double, text: String? = nil) -> CTFont {
        let cjk = text.map(isCJK) ?? false
        let family = (cjk ? normalizedFamily(config.typography.cjkFontFamily) : nil)
            ?? normalizedFamily(config.typography.fontFamily)
        let weight = config.resolvedFontWeight
        var key = FontKey(family: family, size: size, weight: weight, fallback: nil)
        let numeric: Bool
        if case .css = weight { numeric = true } else { numeric = false }
        if !(numeric && cjk), let cached = fontCache[key] { return cached }
        let custom = family.flatMap { PlatformFont(name: $0, size: size) }
        let base = custom ?? PlatformFont.systemFont(ofSize: size, weight: weight.platformWeight)
        let css = weight.resolvedCSSWeight
        var face = base as CTFont
        if numeric, cjk, let text {
            // Apply the axis to the actual fallback for this run, including
            // regional Han, kana and Hangul, before Core Text rounds the weight.
            face = CTFontCreateForString(face, text as CFString, CFRange(location: 0, length: text.utf16.count))
            key.fallback = CTFontCopyPostScriptName(face) as String
            if let cached = fontCache[key] { return cached }
        }
        let resolved: CTFont
        if numeric, let varied = Self.variableFont(face, weight: css) {
            resolved = varied
        } else if let custom {
            let italic = CTFontGetSymbolicTraits(custom as CTFont).contains(.traitItalic)
            resolved = resolveFont(base: custom, config: config, size: size, cssWeight: css, italic: italic)
        } else {
            resolved = base as CTFont
        }
        // Scrubbing can visit hundreds of different axis coordinates.
        if fontCache.count >= 128 { fontCache.removeAll(keepingCapacity: true) }
        fontCache[key] = resolved
        return resolved
    }

    private static let weightAxis = 0x77676874 // OpenType 'wght'

    fileprivate static func weightRange(_ font: CTFont) -> ClosedRange<Double>? {
        guard let axes = CTFontCopyVariationAxes(font) as? [[String: Any]],
              let axis = axes.first(where: { ($0[kCTFontVariationAxisIdentifierKey as String] as? NSNumber)?.intValue == weightAxis }),
              let min = axis[kCTFontVariationAxisMinimumValueKey as String] as? Double,
              let max = axis[kCTFontVariationAxisMaximumValueKey as String] as? Double,
              min < max else { return nil }
        return min...max
    }

    private static func variableFont(_ font: CTFont, weight: Double) -> CTFont? {
        guard let range = weightRange(font) else { return nil }
        let value = min(range.upperBound, max(range.lowerBound, weight))
        let descriptor = CTFontDescriptorCreateCopyWithVariation(
            CTFontCopyFontDescriptor(font), NSNumber(value: weightAxis), CGFloat(value))
        return CTFontCreateCopyWithAttributes(font, 0, nil, descriptor)
    }

    #if os(macOS)
    /// The nearest `NSFont.Weight` to a CSS weight (100...900).
    static func systemWeight(forCSSWeight cssWeight: Double) -> NSFont.Weight {
        let weights: [NSFont.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]
        let index = Int(((cssWeight - 100) / 100).rounded())
        return weights[max(0, min(weights.count - 1, index))]
    }
    #elseif os(iOS)
    /// The nearest `UIFont.Weight` to a CSS weight (100...900).
    static func systemWeight(forCSSWeight cssWeight: Double) -> UIFont.Weight {
        let weights: [UIFont.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]
        let index = Int(((cssWeight - 100) / 100).rounded())
        return weights[max(0, min(weights.count - 1, index))]
    }
    #endif

    private struct FontMember {
        let name: String
        let label: String
        /// AppKit's 1...11 weight scale.
        let weight: Double
        /// Core Text width trait: 0 is a normal width, negative is condensed.
        let width: Double

        /// Condensed, compressed and extended faces share a family with the
        /// normal width (Helvetica Neue lists Condensed Bold and Condensed
        /// Black), but a lyric weight setting must never switch the width.
        var isNormalWidth: Bool {
            guard abs(width) < 0.05 else { return false }
            let lower = label.lowercased()
            return !["condensed", "compressed", "narrow", "expanded", "extended", "wide"].contains { lower.contains($0) }
        }
    }

    /// The faces of `base`'s family, with their style labels and weights.
    private func familyMembers(of base: PlatformFont) -> [FontMember]? {
        let name = CTFontCopyFamilyName(base as CTFont) as String
        if let cached = staticFamilyCache[name] { return cached }
        let members = readFamilyMembers(of: base)
        if staticFamilyCache.count >= 32 { staticFamilyCache.removeAll(keepingCapacity: true) }
        staticFamilyCache[name] = members
        return members
    }

    private func readFamilyMembers(of base: PlatformFont) -> [FontMember]? {
        #if os(macOS)
        guard let family = base.familyName,
              let members = NSFontManager.shared.availableMembers(ofFontFamily: family) else { return nil }
        return members.compactMap { row in
            guard let name = row.first as? String, !name.isEmpty else { return nil }
            let label = row.count > 1 ? String(describing: row[1]) : name
            let weight = row.count > 2 ? ((row[2] as? NSNumber)?.doubleValue ?? 5) : 5
            let face = CTFontCreateWithName(name as CFString, CTFontGetSize(base as CTFont), nil)
            let traits = CTFontCopyTraits(face) as NSDictionary
            let width = (traits[kCTFontWidthTrait as String] as? NSNumber)?.doubleValue ?? 0
            return FontMember(name: name, label: label, weight: weight, width: width)
        }
        #elseif os(iOS)
        // UIKit lists PostScript names only; read each face's style name and
        // Core Text weight, then express the weight on AppKit's scale so the
        // selection below is identical on both platforms.
        return UIFont.fontNames(forFamilyName: base.familyName).map { name in
            let face = CTFontCreateWithName(name as CFString, CTFontGetSize(base as CTFont), nil)
            let label = (CTFontCopyName(face, kCTFontStyleNameKey) as String?) ?? name
            let traits = CTFontCopyTraits(face) as NSDictionary
            let weight = (traits[kCTFontWeightTrait as String] as? NSNumber)?.doubleValue ?? 0
            let width = (traits[kCTFontWidthTrait as String] as? NSNumber)?.doubleValue ?? 0
            return FontMember(name: name, label: label, weight: appKitWeight(forCoreTextWeight: weight), width: width)
        }
        #endif
    }

    private func resolveFont(base: PlatformFont, config: LyricsConfiguration, size: Double, cssWeight: Double, italic: Bool) -> CTFont {
        // NSFontDescriptor's numeric weight trait is only a hint for many
        // families (Helvetica Neue and PingFang silently resolve every value
        // to the regular face).  Resolve a concrete family member instead so
        // the light/dark independent lyric weight settings actually reach the
        // glyph bitmap cache.
        if let parsed = familyMembers(of: base) {
            let normalWidth = parsed.filter(\.isNormalWidth)
            let members = normalWidth.isEmpty ? parsed : normalWidth
            let candidates = members.filter { member in
                let lower = member.label.lowercased()
                return lower.contains("italic") == italic
            }
            let pool = candidates.isEmpty ? members : candidates
            let tokens: [String]
            switch cssWeight {
            case ...150: tokens = ["ultralight", "ultra light", "extralight"]
            case ...250: tokens = ["extra light", "extralight", "thin", "ultralight"]
            case ...350: tokens = ["light"]
            case ...450: tokens = ["regular", "normal", "book"]
            case ...550: tokens = ["medium"]
            case ...650: tokens = ["semibold", "demibold", "demi", "medium"]
            case ...750: tokens = ["bold"]
            case ...850: tokens = ["heavy"]
            default: tokens = ["black"]
            }
            // AppKit's member labels are not consistent across families. In
            // particular, Inter exposes `ExtraBold`/`Black` while PingFang
            // exposes only `Semibold`; asking for an exact token therefore
            // made the 900 setting resolve to an arbitrary middle face. The
            // extrema are intentional: choose the lightest/thickest available
            // member, then use semantic labels for the middle CSS weights.
            let selected: FontMember?
            if cssWeight <= 150 {
                selected = pool.min { $0.weight < $1.weight }
            } else if cssWeight >= 850 {
                selected = pool.max { $0.weight < $1.weight }
            } else {
                selected = tokens.lazy.compactMap { token in
                    pool.first { member in
                        let label = member.label.lowercased().replacingOccurrences(of: "italic", with: "")
                            .replacingOccurrences(of: " ", with: "")
                        return label == token.replacingOccurrences(of: " ", with: "")
                    }
                }.first ?? pool.min {
                    abs($0.weight - appKitWeight(for: cssWeight))
                        < abs($1.weight - appKitWeight(for: cssWeight))
                }
            }
            if let selected,
               let resolved = PlatformFont(name: selected.name, size: size) {
                return resolved as CTFont
            }
        }

        #if os(macOS)
        let descriptor = base.fontDescriptor.addingAttributes([
            .traits: [NSFontDescriptor.TraitKey.weight: config.resolvedFontWeight.coreTextSymbolicWeight]
        ])
        return (NSFont(descriptor: descriptor, size: size) ?? base) as CTFont
        #elseif os(iOS)
        let descriptor = base.fontDescriptor.addingAttributes([
            .traits: [UIFontDescriptor.TraitKey.weight: config.resolvedFontWeight.coreTextSymbolicWeight]
        ])
        return UIFont(descriptor: descriptor, size: size) as CTFont
        #endif
    }
    static func shape(_ text: String, font: CTFont) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:[NSAttributedString.Key(kCTFontAttributeName as String):font,NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String):true]))
    }
    static func width(_ text: String, font: CTFont) -> Double { CTLineGetTypographicBounds(shape(text,font:font),nil,nil,nil) }

    /// Split a string into contiguous Latin/CJK runs.  A run keeps its own
    /// resolved face, so a mixed line never gets shaped entirely by whichever
    /// family CoreText happens to choose first.
    private func fontRuns(_ text: String, config: LyricsConfiguration, size: Double) -> [(text: String, font: CTFont)] {
        guard !text.isEmpty else { return [] }
        let key = measureKey(text, config, size)
        if let cached = runCache[key] { return cached }
        var result: [(text: String, font: CTFont)] = []
        var current = ""
        var currentIsCJK: Bool?
        for character in text {
            let value = String(character)
            let isCharacterCJK = isCJK(value)
            if let currentIsCJK, currentIsCJK != isCharacterCJK, !current.isEmpty {
                result.append((current, font(config, size: size, text: current)))
                current = ""
            }
            currentIsCJK = isCharacterCJK
            current.append(character)
        }
        if !current.isEmpty {
            result.append((current, font(config, size: size, text: current)))
        }
        runCache[key] = result
        return result
    }

    private func measuredWidth(_ text: String, config: LyricsConfiguration, size: Double) -> Double {
        guard !text.isEmpty else { return 0 }
        let key = measureKey(text, config, size)
        if let cached = widthCache[key] { return cached }
        let width = fontRuns(text, config: config, size: size)
            .reduce(0) { $0 + Self.width($1.text, font: $1.font) }
        widthCache[key] = width
        return width
    }

    private func selectLayer(_ layers: [LyricTextLayer], preferred: String?, fallbackToLocale: Bool) -> LyricTextLayer? {
        guard !layers.isEmpty else { return nil }
        func match(_ tag: String) -> LyricTextLayer? {
            let lowered = tag.lowercased()
            if let exact = layers.first(where: { $0.language.lowercased() == lowered }) {
                return exact
            }
            let base = lowered.split(separator: "-").first.map(String.init) ?? lowered
            if !base.isEmpty,
               let prefixMatch = layers.first(where: {
                   let lang = $0.language.lowercased()
                   return lang == base || lang.hasPrefix(base + "-")
               }) {
                return prefixMatch
            }
            return nil
        }
        if let preferred = preferred?.trimmingCharacters(in: .whitespacesAndNewlines), !preferred.isEmpty {
            if let hit = match(preferred) { return hit }
        } else if fallbackToLocale {
            for preferredLocale in Locale.preferredLanguages {
                if let hit = match(preferredLocale) { return hit }
            }
        }
        return layers.first
    }

    private func line(_ original: LyricLine, alignment: LyricsHorizontalAlignment, authored: LyricLine?, width: Double, viewportWidth: Double, config: LyricsConfiguration, dynamic: Bool, fontSize: Double, naturalWrap: Bool = false) -> LineTextLayout {
        var line = original
        var subConfig = config
        let secondaryFamily = normalizedFamily(config.typography.secondaryFontFamily)
        subConfig.typography.fontFamily = secondaryFamily ?? config.typography.fontFamily
        subConfig.typography.cjkFontFamily = secondaryFamily ?? config.typography.cjkFontFamily
        subConfig.typography.fontWeight = config.resolvedSecondaryFontWeight
        let subSize = config.resolvedSecondaryFontSize(for: viewportWidth)
        let roman = config.content.showsRomanization
            ? selectLayer(line.romanizations, preferred: config.content.preferredRomanizationLanguage, fallbackToLocale: false)
            : nil
        let sungWordIndices = line.words.indices.filter {
            !line.words[$0].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        // Syllables sit under their words only when the line sweeps word by
        // word; a line-timed row shows the whole romanization as one sub-line.
        let romanUnderWords = dynamic && !(roman?.words.isEmpty ?? true)
        if romanUnderWords, let roman, roman.words.count == sungWordIndices.count {
            // Apple-style sidecars author one syllable span per main span.
            // Pair them by order, which is immune to clock adjustments and to
            // syllables whose timing differs slightly from the main span.
            for (k, i) in sungWordIndices.enumerated() { line.words[i].romanization = roman.words[k].text }
        } else if romanUnderWords, let roman {
            var cursor = 0
            for i in sungWordIndices {
                let main = line.words[i].range
                let mainEnd = main.resolvedEnd
                var best: (index:Int,score:Double)?
                for j in cursor..<roman.words.count {
                    let sub = roman.words[j].range
                    let subEnd = sub.resolvedEnd
                    if abs(main.start-sub.start)<=0.002 { best = (j,1); break }
                    let intersection = max(0,min(mainEnd,subEnd)-max(main.start,sub.start))
                    let score = intersection/max(0.001,max(mainEnd,subEnd)-min(main.start,sub.start))
                    if score >= 0.1 && score > (best?.score ?? 0) { best = (j,score) }
                    if sub.start >= mainEnd { break }
                }
                if let best { line.words[i].romanization = roman.words[best.index].text; cursor = best.index+1 }
            }
        }
        if !config.content.showsRuby { for i in line.words.indices { line.words[i].ruby = [] } }
        var atoms = makeAtoms(line, dynamic: dynamic, tokenizer: wordTokenizer,
                              groupsEmphasisByWord: config.effects.groupsEmphasisByWord, authored: authored)
        for i in atoms.indices where atoms[i].word.isObscene && config.content.obscenityFilter != .disabled {
            let chars = Array(atoms[i].word.text)
            atoms[i].word.text = chars.enumerated().map { index, ch in
                if ch.isWhitespace || (config.content.obscenityFilter == .partial && (index == 0 || index == chars.count - 1)) { return String(ch) }
                return config.content.obscenityMaskCharacter
            }.joined()
        }
        let hasRuby = atoms.contains { !$0.word.ruby.isEmpty }
        let romanSize = max(10, fontSize * 0.5)
        let romanGap = romanSize * 0.3
        let hasRoman = romanUnderWords && line.words.contains { !$0.romanization.isEmpty }
        let secondaryTexts = [romanUnderWords ? nil : roman?.text, config.content.showsTranslation
            ? selectLayer(line.translations, preferred: config.content.preferredTranslationLanguage, fallbackToLocale: true)?.text : nil]
            .compactMap { $0 }.filter { $0.contains { !$0.isWhitespace } }
        let mainAdvance = fontSize * GroupTextLayout.lineHeightFactor
        let annotationAdvance = fontSize * 0.5
        let secondaryAdvance = subSize * GroupTextLayout.lineHeightFactor
        let trailingInset = fontSize * (original.isBackground ? 0.4 : GroupTextLayout.mainBottomInsetFactor)
        let mainMetrics = rowMetrics(config, size: fontSize, advance: mainAdvance)
        let annotations = hasRuby || hasRoman ? rowMetrics(config, size: romanSize, advance: annotationAdvance) : nil
        let secondary = secondaryTexts.isEmpty ? nil : rowMetrics(subConfig, size: subSize, advance: secondaryAdvance)
        // With sublines, trailingInset is an interior gap; without them it is
        // outside the last baseline. Balance the whole block's outer margins
        // without moving a single row boundary, wrap, hover rect or focus target.
        let topMargin = (hasRuby ? annotations : nil)?.halfLeading ?? mainMetrics.halfLeading
        let lastMainMargin = (hasRoman ? annotations : nil)?.halfLeading ?? mainMetrics.halfLeading
        let bottomMargin = secondary?.halfLeading ?? (lastMainMargin + trailingInset)
        let blockOffset = (bottomMargin - topMargin) / 2
        let mainBaseline = mainMetrics.baseline + blockOffset
        let romanBaseline = (annotations?.baseline ?? 0) + blockOffset
        // Split only an atom that cannot fit on an empty row. Keep ordinary
        // runs intact for shaping, and retain the original clock for motion.
        func baseWidth(of atom: TextAtom) -> Double {
            if atom.emphasis != nil && config.effects.isEmphasisEnabled {
                return atom.word.text.reduce(0) { $0 + measuredWidth(String($1), config: config, size: fontSize) }
            }
            return measuredWidth(atom.word.text, config: config, size: fontSize)
        }
        func advance(of atom: TextAtom) -> Double {
            let ruby = measuredWidth(atom.word.ruby.map(\.text).joined(), config: config, size: romanSize)
            return max(baseWidth(of: atom), ruby)
        }
        var atomWidths = atoms.map(advance)
        if atomWidths.contains(where: { $0 > width }) {
            var fragments: [TextAtom] = []
            for (index, atom) in atoms.enumerated() {
                guard atomWidths[index] > width, !atom.word.text.allSatisfy(\.isWhitespace) else {
                    fragments.append(atom)
                    continue
                }
                let characters = Array(atom.word.text)
                var start = 0
                while start < characters.count {
                    // Search on Swift Character boundaries, never inside an
                    // emoji sequence or a combining mark cluster.
                    var part = atom
                    var end = start + 1, upper = characters.count
                    while end < upper {
                        let mid = end + (upper - end + 1) / 2
                        part.word.text = String(characters[start..<mid])
                        if baseWidth(of: part) <= width { end = mid }
                        else { upper = mid - 1 }
                    }
                    part.word.text = String(characters[start..<end])
                    part.characterOffset += start
                    if start > 0 {
                        part.isContinuation = true
                        part.word.sourceID = atom.word.sourceID.map { "\($0)-wrap-\(start)" }
                        part.word.ruby = []
                    }
                    fragments.append(part)
                    start = end
                }
            }
            atoms = fragments
            atomWidths = atoms.map(advance)
        }
        var firstAtomOfSource: [Int: Int] = [:]
        for i in atoms.indices where firstAtomOfSource[atoms[i].source] == nil { firstAtomOfSource[atoms[i].source] = i }
        var words: [WordPlacement] = []
        let rowHeight = mainAdvance + (hasRuby ? annotationAdvance : 0) + (hasRoman ? annotationAdvance : 0)
        struct RomanRun { var first: Int; var last: Int; var text: String; var extra: Double }
        /// A syllable paired with its character sits under that character.
        /// Other romanization runs once per authored word within a row and
        /// stays on the row holding the word's first glyph.
        func romanRuns(_ row: [Int]) -> [RomanRun] {
            guard hasRoman else { return [] }
            var runs: [RomanRun] = []
            var k = 0
            while k < row.count {
                if let syllable = atoms[row[k]].syllable {
                    let gap = k+1 < row.count ? romanGap : 0
                    let extra = max(0, measuredWidth(syllable, config: config, size: romanSize)+gap-atomWidths[row[k]])
                    runs.append(.init(first: row[k], last: row[k], text: syllable, extra: extra))
                    k += 1
                    continue
                }
                let source = atoms[row[k]].source
                let romanization = line.words.indices.contains(source) ? line.words[source].romanization : ""
                guard !romanization.isEmpty, !atoms[row[k]].word.text.allSatisfy(\.isWhitespace) else { k += 1; continue }
                var end = k
                while end+1 < row.count, atoms[row[end+1]].source == source,
                      !atoms[row[end+1]].word.text.allSatisfy(\.isWhitespace) { end += 1 }
                let members = row[k...end]
                let holdsWordStart = members.contains(where: { firstAtomOfSource[source] == $0 })
                let text = holdsWordStart ? romanization : ""
                if !text.isEmpty {
                    let baseWidth = members.reduce(0) { $0+atomWidths[$1] }
                    let gap = end+1 < row.count ? romanGap : 0
                    let extra = max(0, measuredWidth(text, config: config, size: romanSize)+gap-baseWidth)
                    runs.append(.init(first: row[k], last: row[end], text: text, extra: extra))
                }
                k = end+1
            }
            return runs
        }
        func makeRows(_ advances: [Double]) -> [[Int]] {
            func wrapParagraph(_ indices: Range<Int>) -> [[Int]] {
                // Adjacent timed spans can form a single unspaced token. Prefer
                // their existing boundaries when that token exceeds the column.
                var chunks: [[Int]] = []
                var widths: [Double] = []
                for i in indices {
                    if i > indices.lowerBound, atoms[i - 1].chunk == atoms[i].chunk,
                       widths[widths.count - 1] + advances[i] <= width {
                        chunks[chunks.count - 1].append(i)
                        widths[widths.count - 1] += advances[i]
                    } else {
                        chunks.append([i])
                        widths.append(advances[i])
                    }
                }
                let texts = chunks.map { $0.map { atoms[$0].word.text }.joined() }
                let breaks = naturalWrap
                    ? naturalBreaks(widths:widths,texts:texts,width:width)
                    : balancedBreaks(widths:widths,texts:texts,width:width)
                var rows: [[Int]] = [[]]
                for i in chunks.indices {
                    if breaks.contains(i) && !rows[rows.count-1].isEmpty { rows.append([]) }
                    rows[rows.count-1].append(contentsOf:chunks[i])
                }
                var trimmedRows: [[Int]] = []
                for var row in rows {
                    while let first = row.first, atoms[first].word.text.allSatisfy(\.isWhitespace) {
                        row.removeFirst()
                    }
                    while let last = row.last, atoms[last].word.text.allSatisfy(\.isWhitespace) {
                        row.removeLast()
                    }
                    if !row.isEmpty {
                        trimmedRows.append(row)
                    }
                }
                return trimmedRows.isEmpty ? [[]] : trimmedRows
            }
            var wrapped: [[Int]] = []
            var start = atoms.startIndex
            for i in atoms.indices {
                let text = atoms[i].word.text
                guard text.contains(where: \.isNewline), text.allSatisfy(\.isWhitespace) else { continue }
                wrapped.append(contentsOf: wrapParagraph(start..<i))
                for _ in text.filter(\.isNewline).dropFirst() { wrapped.append([]) }
                start = i + 1
            }
            if wrapped.isEmpty { return wrapParagraph(start..<atoms.endIndex) }
            wrapped.append(contentsOf: wrapParagraph(start..<atoms.endIndex))
            return wrapped
        }
        // Rows wrap on the lyric alone, so turning romanization on keeps the
        // same line breaks. Only a row the syllables push past the column is
        // re-broken, with each word's syllable width counted.
        var rows = makeRows(atomWidths)
        var rowRuns = rows.map(romanRuns)
        func widthOfRow(_ r: Int) -> Double {
            rows[r].reduce(0) { $0+atomWidths[$1] } + rowRuns[r].reduce(0) { $0+$1.extra }
        }
        if hasRoman, rows.indices.contains(where: { widthOfRow($0) > width+0.5 }) {
            var extra = Array(repeating: 0.0, count: atoms.count)
            for run in romanRuns(Array(atoms.indices)) { extra[run.last] += run.extra }
            rows = makeRows(atoms.indices.map { atomWidths[$0] + extra[$0] })
            rowRuns = rows.map(romanRuns)
        }
        var y = 0.0
        for (r,row) in rows.enumerated() {
            var extraAfter: [Int: Double] = [:], runAt: [Int: RomanRun] = [:]
            for run in rowRuns[r] { extraAfter[run.last, default: 0] += run.extra; runAt[run.first] = run }
            let rowWidth = widthOfRow(r)
            var x = alignment.rowOrigin(width: rowWidth, in: width)
            var hasPlacedContentInRow = false
            for i in row {
                let atom = atoms[i]
                let w = atomWidths[i]
                let text = atom.word.text.trimmingCharacters(in:.whitespacesAndNewlines)
                if text.isEmpty {
                    if hasPlacedContentInRow { x += w }
                    continue
                }
                hasPlacedContentInRow = true
                let baseRuns = fontRuns(text, config: config, size: fontSize)
                // 复用 measuredWidth 的缓存：同一文本的预测量（atomWidths）与本处
                // 的居中宽度只做一次 Core Text 整形。
                let baseX = max(0, (w - baseWidth(of: atom)) / 2)
                let mainY = hasRuby ? annotationAdvance : 0
                var pieces: [GlyphPlacement] = []
                if atom.emphasis != nil && config.effects.isEmphasisEnabled {
                    // 逐字符保持字形身份与时间；同一 run 内只解析一次字体，
                    // 宽度仍按字符逐个度量。
                    var cx = baseX
                    var charIndex = 0
                    for run in baseRuns {
                        for ch in run.text {
                            let value = String(ch)
                            let cw = Self.width(value, font: run.font)
                            pieces.append(.init(
                                text: value,
                                origin: CGPoint(x: cx, y: glyphOriginY(top: mainY, baselineAscent: mainBaseline, font: run.font)),
                                width: cw,
                                font: run.font,
                                characterIndex: atom.characterOffset + charIndex
                            )); cx += cw
                            charIndex += 1
                        }
                    }
                } else {
                    var cx = baseX
                    for run in baseRuns {
                        let runWidth = Self.width(run.text, font: run.font)
                        pieces.append(.init(
                            text: run.text,
                            origin: CGPoint(x: cx, y: glyphOriginY(top: mainY, baselineAscent: mainBaseline, font: run.font)),
                            width: runWidth,
                            font: run.font
                        ))
                        cx += runWidth
                    }
                }
                if hasRuby {
                    let text = atom.word.ruby.map(\.text).joined()
                    let rubyRuns = fontRuns(text, config: config, size: romanSize)
                    let rw = measuredWidth(text, config: config, size: romanSize)
                    if !text.isEmpty {
                        var rx = (w-rw)/2
                        for run in rubyRuns {
                            let runWidth = Self.width(run.text, font: run.font)
                            pieces.append(.init(
                                text: run.text,
                                origin: CGPoint(x: rx, y: glyphOriginY(top: 0, baselineAscent: romanBaseline, font: run.font)),
                                width: runWidth,
                                font: run.font
                            ))
                            rx += runWidth
                        }
                    }
                }
                // The run starts where its word's first glyph starts, so each
                // row's syllables line up with the lyric's own left edge.
                if let run = runAt[i] {
                    var rx = baseX
                    for piece in fontRuns(run.text, config: config, size: romanSize) {
                        let runWidth = Self.width(piece.text, font: piece.font)
                        pieces.append(.init(
                            text: piece.text,
                            origin: CGPoint(
                                x: rx,
                                y: glyphOriginY(top: mainY + mainAdvance, baselineAscent: romanBaseline, font: piece.font)
                            ),
                            width: runWidth,
                            font: piece.font
                        ))
                        rx += runWidth
                    }
                }
                let advance = w + (extraAfter[i] ?? 0)
                words.append(.init(atom: atom, rect: CGRect(x: x, y: y, width: advance, height: rowHeight),
                                   pieces: pieces, width: advance, fontSize: fontSize, fadeHeight: rowHeight))
                x += advance
            }
            y += rowHeight
        }
        // The core's -1em margin cancels most of the product's 1.05em bottom padding.
        y += trailingInset
        var sublines: [GlyphPlacement] = []
        var sublineRowCount = 0
        func append(_ text: String) {
            guard let secondary else { return }
            let subBaseline = secondary.baseline + blockOffset
            let string = NSMutableAttributedString()
            for run in fontRuns(text, config: subConfig, size: subSize) {
                string.append(NSAttributedString(string: run.text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): run.font]))
            }
            let typesetter = CTTypesetterCreateWithAttributedString(string)
            var offset = 0
            while offset<string.length {
                while offset < string.length {
                    let ch = (text as NSString).character(at: offset)
                    if let scalar = UnicodeScalar(ch), CharacterSet.whitespacesAndNewlines.contains(scalar) {
                        offset += 1
                    } else {
                        break
                    }
                }
                guard offset < string.length else { break }
                let count = max(1,CTTypesetterSuggestLineBreak(typesetter,offset,width))
                let s = (text as NSString).substring(with:NSRange(location:offset,length:min(count,string.length-offset)))
                let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                let runs = fontRuns(trimmed, config: subConfig, size: subSize)
                let lineWidth = runs.reduce(0) { $0 + Self.width($1.text, font: $1.font) }
                var x = alignment.rowOrigin(width: lineWidth, in: width)
                for run in runs {
                    let runWidth = Self.width(run.text, font: run.font)
                    sublines.append(.init(
                        text: run.text,
                        origin: CGPoint(x: x, y: glyphOriginY(top: y, baselineAscent: subBaseline, font: run.font)),
                        width: runWidth,
                        font: run.font
                    ))
                    x += runWidth
                }
                offset += count; y += secondaryAdvance; sublineRowCount += 1
            }
        }
        // Pronunciation reads directly under the lyric, ahead of the translation.
        for text in secondaryTexts {
            append(text)
        }
        var inkWidth = 0.0
        let anchorX = width * alignment.unitAnchor
        func includeInk(at x: Double, width: Double) {
            switch alignment {
            case .left: inkWidth = max(inkWidth, abs(x + width - anchorX))
            case .right: inkWidth = max(inkWidth, abs(anchorX - x))
            case .center: inkWidth = max(inkWidth, 2 * max(abs(x - anchorX), abs(x + width - anchorX)))
            }
        }
        for word in words {
            for piece in word.pieces {
                includeInk(at: word.rect.minX + piece.origin.x, width: piece.width)
            }
        }
        for piece in sublines {
            includeInk(at: piece.origin.x, width: piece.width)
        }
        return LineTextLayout(
            words: words, sublines: sublines, height: max(fontSize*1.2, y),
            width: width, fontSize: fontSize, isDynamic: dynamic,
            mainLineCount: max(1, rows.count), sublineCount: sublineRowCount, horizontalAlignment: alignment,
            inkWidth: inkWidth
        )
    }
}

/// Map a Core Text weight trait (-1...1) onto AppKit's 1...11 member scale,
/// using the system font's named weights as anchors.
private func appKitWeight(forCoreTextWeight weight: Double) -> Double {
    let anchors: [(ct: Double, appKit: Double)] = [
        (-1, 1), (-0.8, 2), (-0.6, 3), (-0.4, 4), (0, 5), (0.23, 6),
        (0.3, 8), (0.4, 9), (0.56, 10), (0.62, 11), (1, 12)
    ]
    let w = min(1, max(-1, weight.isFinite ? weight : 0))
    for (lower, upper) in zip(anchors, anchors.dropFirst()) where w <= upper.ct {
        let t = (w - lower.ct) / max(0.0001, upper.ct - lower.ct)
        return lower.appKit + (upper.appKit - lower.appKit) * t
    }
    return 11
}

private func appKitWeight(for cssWeight: Double) -> Double {
    switch cssWeight {
    case ...150: return 2
    case ...350: return 3
    case ...450: return 5
    case ...650: return 6
    case ...750: return 9
    default: return 11
    }
}

private func isCJK(_ text: String) -> Bool {
    text.unicodeScalars.contains { (0x2E80...0x9FFF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value) || (0xF900...0xFAFF).contains($0.value) }
}

func makeAtoms(_ line: LyricLine, dynamic: Bool, tokenizer sharedTokenizer: NLTokenizer? = nil,
               groupsEmphasisByWord: Bool = true, authored: LyricLine? = nil) -> [TextAtom] {
    var atoms: [TextAtom] = [], chunk = 0, mergingLatin = false
    // The fall starts when the last authored word highlight has finished, not
    // when a paragraph's container range happens to end.  Imported TTML can
    // have either range slightly ahead of the words, so prefer the actual
    // word clock and only fall back to the line range for wordless/legacy
    // lines.  Every emphasis chunk in the line still receives this one shared
    // boundary.
    let emphasisLineEnd = line.words.map { $0.range.resolvedEnd }.max() ?? line.range.resolvedEnd
    for (sourceIndex, word) in line.words.enumerated() {
        let firstAtom = atoms.count
        defer { for k in firstAtom..<atoms.count { atoms[k].source = sourceIndex } }
        if !dynamic {
            let tokenizer = sharedTokenizer ?? NLTokenizer(unit:.word); tokenizer.string = word.text
            // Include spaces/punctuation as independent nodes, matching the balancing policy.
            var cursor = word.text.startIndex
            tokenizer.enumerateTokens(in:word.text.startIndex..<word.text.endIndex) { range,_ in
                if range.lowerBound>cursor {
                    var w = word; w.text = String(word.text[cursor..<range.lowerBound]); w.sourceID = (word.sourceID ?? "\(sourceIndex)") + "-\(atoms.count)"; atoms.append(.init(word:w,chunk:chunk)); chunk += 1
                }
                var w = word; w.text = String(word.text[range]); w.sourceID = (word.sourceID ?? "\(sourceIndex)") + "-\(atoms.count)"; atoms.append(.init(word:w,chunk:chunk)); chunk += 1; cursor = range.upperBound; return true
            }
            if cursor<word.text.endIndex { var w = word; w.text = String(word.text[cursor...]); w.sourceID = (word.sourceID ?? "\(sourceIndex)") + "-\(atoms.count)"; atoms.append(.init(word:w,chunk:chunk)); chunk += 1 }
            continue
        }
        if !word.ruby.isEmpty { atoms.append(.init(word:word,chunk:chunk)); chunk += 1; mergingLatin = false; continue }
        var parts: [String] = []
        var pending = "", previousSpace: Bool?
        for ch in word.text {
            let space = ch.isWhitespace
            if let prev = previousSpace, prev != space { parts.append(pending); pending = "" }
            pending.append(ch); previousSpace = space
        }
        if !pending.isEmpty { parts.append(pending) }
        let total = max(1,word.text.filter { !$0.isWhitespace }.utf16.count)
        // Pinyin-style romanization has one syllable per character. Keeping
        // that pairing lets a long word wrap like plain text and still carry
        // the right syllables onto each row.
        let syllables = word.romanization.split(whereSeparator: \.isWhitespace).map(String.init)
        let characters = word.text.filter { !$0.isWhitespace }
        let perCharacter = !syllables.isEmpty
            && characters.allSatisfy { isCJK(String($0)) }
            && syllables.count == characters.count
        var characterIndex = 0
        var offset = 0
        for part in parts {
            let space = part.allSatisfy(\.isWhitespace)
            // Romanization never changes how the lyric itself is cut, so the
            // rows wrap the same way with or without it.
            let split = isCJK(part) ? part.map(String.init) : [part]
            for text in split {
                let count = space ? 0 : text.utf16.count
                var w = word; w.text = text; w.sourceID = (word.sourceID ?? "\(sourceIndex)") + "-\(atoms.count)"
                w.range = LyricRange(word.range.start+word.range.resolvedDuration*Double(offset)/Double(total),word.range.start+word.range.resolvedDuration*Double(offset+count)/Double(total))
                let latin = !space && !isCJK(text)
                if !latin || !mergingLatin { chunk += 1 }
                var atom = TextAtom(word:w,chunk:chunk)
                if perCharacter && !space { atom.syllable = syllables[characterIndex]; characterIndex += 1 }
                atoms.append(atom); mergingLatin = latin; offset += count
                if space { chunk += 1 }
            }
        }
    }
    do {
        var i = 0
        while i<atoms.count {
            guard isCJK(atoms[i].word.text), atoms[i].word.ruby.isEmpty else { i += 1; continue }
            let begin = i
            while i<atoms.count && isCJK(atoms[i].word.text) && atoms[i].word.ruby.isEmpty { i += 1 }
            let text = atoms[begin..<i].map { $0.word.text }.joined()
            let tokenizer = sharedTokenizer ?? NLTokenizer(unit:.word); tokenizer.string = text
            var ai = begin
            tokenizer.enumerateTokens(in:text.startIndex..<text.endIndex) { range,_ in
                var n = text[range].utf16.count; chunk += 1
                while n>0 && ai<i { atoms[ai].chunk = chunk; n -= atoms[ai].word.text.utf16.count; ai += 1 }; return true
            }
        }
    }
    guard dynamic else { return atoms }
    // Keep wrapping chunks independent of the authored emphasis boundaries.
    func key(_ atom: TextAtom) -> Int { groupsEmphasisByWord ? atom.chunk : atom.source }
    let lastInk = atoms.lastIndex { !$0.word.text.allSatisfy(\.isWhitespace) } ?? -1
    var i = 0
    while i < atoms.count {
        let start = i
        repeat { i += 1 } while i < atoms.count && key(atoms[i]) == key(atoms[start])
        let text = atoms[start..<i].map { $0.word.text }.joined().trimmingCharacters(in:.whitespacesAndNewlines)
        func qualifies(_ text: String, _ duration: Double) -> Bool {
            duration >= 1 && (isCJK(text) || (text.utf16.count>1 && text.utf16.count<=7))
        }
        let from = atoms[start..<i].map { $0.word.range.start }.min() ?? 0, to = atoms[start..<i].map { $0.word.range.resolvedEnd }.max() ?? 0
        let eligible: Bool
        if groupsEmphasisByWord {
            eligible = atoms[start..<i].contains { qualifies($0.word.text, $0.word.range.resolvedDuration) }
                || (!isCJK(text) && qualifies(text, to - from))
        } else {
            // Adaptive lead-in may stretch the first syllables. Use the original
            // duration for selection, then animate on the prepared word clock.
            let index = atoms[start].source
            let source = authored.flatMap { $0.words.indices.contains(index) ? $0.words[index].range : nil }
            let duration = source.flatMap { $0.isClosed ? $0.resolvedDuration : nil } ?? (to - from)
            eligible = duration >= 1 && text.contains { $0.isLetter || $0.isNumber }
        }
        if eligible {
            let characters = atoms[start..<i].reduce(0) { $0+$1.word.text.trimmingCharacters(in:.whitespacesAndNewlines).count }
            let ruby = atoms[start..<i].reduce(0) { $0+$1.word.ruby.reduce(0) { $0+$1.text.utf16.count } }
            let env = EmphasisEnvelope(start:from,duration:to-from,characters:characters,anchorCharacters:ruby>0 ? ruby : characters,isLast:(start..<i).contains(lastInk),isBackground:line.isBackground,lineEnd:emphasisLineEnd)
            var offset = 0
            for j in start..<i { atoms[j].emphasis = env; atoms[j].characterOffset = offset; offset += atoms[j].word.text.trimmingCharacters(in:.whitespacesAndNewlines).count }
        }
    }
    return atoms
}

/// Balanced paragraph objective, using widths measured by Core Text.
func balancedBreaks(widths: [Double], texts: [String], width: Double) -> Set<Int> {
    let n = widths.count
    guard n>0, widths.reduce(0,+)>width else { return [] }
    var prefix = [0.0]; for w in widths { prefix.append(prefix.last!+w) }
    var costs = Array(repeating:Double.infinity,count:n+1), next = Array(repeating:n,count:n+1)
    costs[n] = 0
    let punctuation = CharacterSet(charactersIn:",.;:!?，。；：！？、）】》」』’”)]}>~…")
    for i in (0..<n).reversed() {
        for j in (i+1)...n {
            let w = prefix[j]-prefix[i]
            if w>width && j>i+1 { break }
            var cost = pow(width-w,2)*(w>width ? 1000 : 1)
            if j<n {
                let text = texts[j-1]
                if text.unicodeScalars.last.map({ punctuation.contains($0) }) == true { cost -= pow(width*0.6,2) }
                else if text.allSatisfy(\.isWhitespace) { cost -= pow(width*0.4,2) }
                else { cost += pow(width*(isCJK(texts[j]) ? 0.15 : 0.5),2) }
            }
            if cost+costs[j]<costs[i] { costs[i] = cost+costs[j]; next[i] = j }
        }
    }
    var result: Set<Int> = [], cursor = 0
    while cursor<n {
        let nextIndex = next[cursor]
        cursor = nextIndex
        guard cursor < n else { break }
        while cursor < n && texts[cursor].allSatisfy(\.isWhitespace) {
            cursor += 1
        }
        if cursor < n {
            result.insert(cursor)
        }
    }
    return preventOrphanBreak(breaks: result, widths: widths, texts: texts, width: width)
}

/// Natural left-to-right greedy wrapping for compact mobile widths, packing each
/// line full before wrapping at chunk/word boundaries without leaving large
/// empty gaps on the trailing edge.
func naturalBreaks(widths: [Double], texts: [String], width: Double) -> Set<Int> {
    let n = widths.count
    guard n > 0, widths.reduce(0, +) > width else { return [] }
    var result: Set<Int> = []
    var lineWidth = 0.0
    var hasContent = false
    for i in 0..<n {
        let text = texts[i]
        if text == "\n" {
            lineWidth = 0
            hasContent = false
            continue
        }
        let isSpace = text.allSatisfy(\.isWhitespace)
        if isSpace {
            if hasContent {
                lineWidth += widths[i]
            }
            continue
        }
        if hasContent && lineWidth + widths[i] > width + 0.5 {
            result.insert(i)
            lineWidth = widths[i]
            hasContent = true
        } else {
            lineWidth += widths[i]
            hasContent = true
        }
    }
    return preventOrphanBreak(breaks: result, widths: widths, texts: texts, width: width)
}

/// Pulls the trailing chunk of the penultimate row onto the final row when
/// soft wrapping would otherwise strand a single CJK character (孤字) or a
/// single short Latin word (孤词) on the last line of a paragraph.
func preventOrphanBreak(breaks: Set<Int>, widths: [Double], texts: [String], width: Double) -> Set<Int> {
    let n = widths.count
    guard n > 1, !breaks.isEmpty else { return breaks }
    let lineStartForbidden = CharacterSet(charactersIn: ",.;:!?，。；：！？、）】》」』’”)]}>~…")

    // Partition chunks into paragraphs separated by explicit hard newlines.
    var paragraphs: [Range<Int>] = []
    var paraStart = 0
    for i in 0..<n where texts[i] == "\n" {
        if paraStart < i { paragraphs.append(paraStart..<i) }
        paraStart = i + 1
    }
    if paraStart < n { paragraphs.append(paraStart..<n) }

    var adjusted = breaks
    for para in paragraphs {
        var rowStarts = [para.lowerBound]
        for i in (para.lowerBound + 1)..<para.upperBound where adjusted.contains(i) {
            rowStarts.append(i)
        }
        guard rowStarts.count >= 2 else { continue }
        let lastRowStart = rowStarts[rowStarts.count - 1]
        let prevRowStart = rowStarts[rowStarts.count - 2]

        let lastRange = lastRowStart..<para.upperBound
        let prevRange = prevRowStart..<lastRowStart

        let lastNonSpace = lastRange.filter { !texts[$0].allSatisfy(\.isWhitespace) }
        let prevNonSpace = prevRange.filter { !texts[$0].allSatisfy(\.isWhitespace) }
        guard let lastFirst = lastNonSpace.first,
              let lastLast = lastNonSpace.last,
              prevNonSpace.count >= 2,
              let candidate = prevNonSpace.last else { continue }

        let lastText = lastNonSpace.map { texts[$0] }.joined()
        let lastIsCJK = isCJK(lastText)
        let lastMeaningfulCount = lastText.unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0)
                && !CharacterSet.punctuationCharacters.contains($0)
        }.count
        let lastWidth = (lastFirst...lastLast).reduce(0.0) { $0 + widths[$1] }

        let isOrphan: Bool = lastIsCJK
            ? (lastMeaningfulCount == 1)
            : (lastNonSpace.count == 1 && lastWidth < width * 0.45)
        guard isOrphan else { continue }

        // Respect kinsoku / punctuation rules: do not pull a punctuation-only
        // or closing-punctuation chunk to the start of the last line.
        let candidateText = texts[candidate]
        if let firstScalar = candidateText.unicodeScalars.first,
           lineStartForbidden.contains(firstScalar) {
            continue
        }

        // Do not create a 1-character CJK orphan on the penultimate line either.
        if lastIsCJK {
            let remainingPrevText = prevNonSpace.dropLast().map { texts[$0] }.joined()
            let remainingPrevMeaningful = remainingPrevText.unicodeScalars.filter {
                !CharacterSet.whitespacesAndNewlines.contains($0)
                    && !CharacterSet.punctuationCharacters.contains($0)
            }.count
            if remainingPrevMeaningful < 2 { continue }
        }

        let newLastWidth = (candidate...lastLast).reduce(0.0) { $0 + widths[$1] }
        guard newLastWidth <= width + 0.5 else { continue }

        adjusted.remove(lastRowStart)
        adjusted.insert(candidate)
    }
    return adjusted
}

struct MaskPath {
    struct Point { var time: Double; var position: Double }
    var points: [Point] = []
    private var anticipation: [Point] = []
    init(_ words: [WordPlacement], fadeWidth: Double) {
        // A flattened LRC/TTML line is often tokenized into several visual
        // words even though every token carries the same line-level range.
        // Treat that range as one authored sweep. Without this special case,
        // collapsing duplicate time knots leaves the cursor at the end of the
        // line on the very first sample (the one-word “good night” symptom).
        let spanWords = words.filter {
            !$0.atom.word.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && $0.atom.word.range.isClosed
        }
        let singleTimedSpan: Bool = {
            guard let first = spanWords.first else { return false }
            let sharedRange = spanWords.allSatisfy {
                abs($0.atom.word.range.start - first.atom.word.range.start) < 0.001
                    && abs($0.atom.word.range.resolvedEnd - first.atom.word.range.resolvedEnd) < 0.001
            }
            // Timed ruby syllables are a real sub-word sweep even when the
            // base word itself has one line-level range. Preserve those knots.
            let rubyHasDistinctTiming = spanWords.contains { placement in
                placement.atom.word.ruby.contains {
                    abs($0.range.start - placement.atom.word.range.start) >= 0.001
                        || abs($0.range.resolvedEnd - placement.atom.word.range.resolvedEnd) >= 0.001
                }
            }
            return sharedRange && !rubyHasDistinctTiming
        }()
        // Metal centers the feather on the cursor. Start with its leading
        // edge at x=0 and center each interior knot on the word boundary.
        let halfFeather = fadeWidth * 0.5
        var x = -halfFeather
        points = [Point(time:words.first?.atom.word.range.start ?? 0,position:x)]
        for (i,placement) in words.enumerated() {
            var word = placement.atom.word
            if word.text.allSatisfy(\.isWhitespace) {
                let before = words.prefix(i).last(where: { !$0.atom.word.text.allSatisfy(\.isWhitespace) })?.atom.word.range.resolvedEnd
                let after = words.dropFirst(i+1).first(where: { !$0.atom.word.text.allSatisfy(\.isWhitespace) })?.atom.word.range.start
                let start = before ?? after ?? word.range.start
                word.range = LyricRange(start,max(start,after ?? start))
            }
            if !placement.atom.isContinuation {
                points.append(.init(time:word.range.start,position:x))
            }
            let ruby = word.ruby.filter { !$0.text.isEmpty }
            if !ruby.isEmpty {
                let length = max(1,ruby.reduce(0) { $0+$1.text.utf16.count })
                for (j,r) in ruby.enumerated() {
                    points.append(.init(time:max(word.range.start,r.range.start),position:x))
                    x += placement.width*Double(r.text.utf16.count)/Double(length)
                    if i == 0 && j == 0 { x += halfFeather }
                    if i == words.count-1 && j == ruby.count-1 { x += halfFeather }
                    points.append(.init(time:min(word.range.resolvedEnd,max(r.range.start,r.range.resolvedEnd)),position:x))
                }
            } else {
                x += placement.width + (i == 0 ? halfFeather : 0) + (i == words.count-1 ? halfFeather : 0)
                if i + 1 == words.count || !words[i + 1].atom.isContinuation {
                    points.append(.init(time:word.range.resolvedEnd,position:x))
                }
            }
        }
        if singleTimedSpan,
           let first = spanWords.first,
           let last = points.last,
           first.atom.word.range.resolvedEnd > first.atom.word.range.start {
            points = [
                Point(time: first.atom.word.range.start, position: points.first?.position ?? -halfFeather),
                Point(time: first.atom.word.range.resolvedEnd, position: last.position)
            ]
        }
        // A malformed overlapping word must not reorder the spatial sweep.
        // Keep document order and clamp backwards timestamps to the last boundary.
        for i in points.indices.dropFirst() { points[i].time = max(points[i-1].time,points[i].time) }
        // Collapse duplicate time boundaries before constructing a continuous
        // forward corridor. Low-distance spans include timed whitespace: moving
        // only across a space looks frozen even though the cursor is advancing.
        var knots: [Point] = []
        for point in points {
            if knots.last?.time == point.time { knots[knots.count-1] = point }
            else { knots.append(point) }
        }
        anticipation = knots.map { Point(time:$0.time,position:0) }
        if knots.count > 2 {
            for i in 1..<(knots.count-1) {
                let a = knots[i-1], b = knots[i], next = knots[i+1]
                if b.time-a.time > 0.03 && b.position-a.position <= fadeWidth*0.7 {
                    anticipation[i].position = min(max(0,next.position-b.position)*0.12,fadeWidth*0.6)
                }
            }
        }
    }
    func anticipatedPosition(at time: Double, amount: Double) -> Double {
        let exact = position(at:time)
        guard amount > 0, let first = anticipation.first, time >= first.time else { return exact }
        var lo = 0, hi = anticipation.count
        while lo < hi { let m = (lo+hi)/2; if anticipation[m].time <= time { lo = m+1 } else { hi = m } }
        guard lo < anticipation.count else { return exact }
        let a = anticipation[max(0,lo-1)], b = anticipation[lo]
        let lead = a.position+(b.position-a.position)*Curves.clamp((time-a.time)/max(0.000001,b.time-a.time))
        return exact+lead*min(1,amount/0.12)
    }
    func position(at time: Double) -> Double {
        guard let first = points.first else { return 0 }
        if time<first.time { return first.position }
        var lo = 0, hi = points.count
        while lo<hi { let m = (lo+hi)/2; if points[m].time<=time { lo = m+1 } else { hi = m } }
        if lo>=points.count { return points.last!.position }
        let a = points[max(0,lo-1)], b = points[lo]
        return a.position+(b.position-a.position)*Curves.clamp((time-a.time)/max(0.000001,b.time-a.time))
    }
}

/// Sample the same faces used by the renderer without exposing the layout engine.
@_spi(Playground) public final class LyricsFontInspector {
    private let engine = TextLayoutEngine()

    private struct Selection: Equatable {
        let family: String?
        let weight: LyricsFontWeight
        let size: Double
    }

    // Keep just the last face for each preview glyph while other sliders move.
    private var samples: [String: (Selection, String)] = [:]

    public init() {}

    public func familyName(for text: String, family: String?, weight: LyricsFontWeight,
                           size: Double) -> String {
        let selection = Selection(family: family, weight: weight, size: size)
        if let cached = samples[text], cached.0 == selection { return cached.1 }
        var config = LyricsConfiguration()
        config.typography.fontFamily = family
        config.typography.fontWeight = weight
        let base = engine.font(config, size: size, text: text)
        let face = CTFontCreateForString(base, text as CFString, CFRange(location: 0, length: text.utf16.count))
        let name = CTFontCopyFamilyName(face) as String
        samples[text] = (selection, name)
        return name
    }
}
