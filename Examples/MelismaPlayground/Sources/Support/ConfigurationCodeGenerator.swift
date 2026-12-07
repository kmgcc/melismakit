import Foundation
import MelismaKit

/// Saved named preset (persisted cleanly via `LyricsConfiguration`'s native `Codable` conformance,
/// guaranteeing 100% lossless round-trip of EVERY actual public property).
struct SavedLyricsPreset: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var savedAt: Date = Date()
    var configuration: LyricsConfiguration
}

/// Built-in candidate comparison presets for Human Gate #1 default evaluation.
enum CandidateComparisonPreset: String, CaseIterable, Identifiable {
    case v1Candidate = "1.0 候选默认"
    case muciRef = "Muci 参考"
    case meloXRef = "MeloX 参考"
    case amllRef = "AMLL 风格参考"

    var id: String { rawValue }

    var configuration: LyricsConfiguration {
        var config = LyricsConfiguration()
        switch self {
        case .v1Candidate:
            return config
        case .muciRef:
            config.typography.fontSize = 36
            config.typography.fontWeight = .semibold
            config.layout.focusPosition = 0.27
            config.layout.focusAnchor = .center
            config.layout.interludeDotScale = 1.45
            config.motion.springDuration = 0.50
            config.motion.springBounce = 0.75
            config.motion.dynamicSpringDuration = true
            config.motion.focusesInterludeSlot = true
            config.effects.blurRadius = 2.25
            config.effects.maxBlurRadius = 4.5
            config.effects.blurTransition = 0.45
            return config
        case .meloXRef:
            config.typography.fontSize = 32
            config.typography.fontWeight = .bold
            config.typography.secondaryFontWeight = .medium
            config.layout.focusPosition = 0.075
            config.layout.focusAnchor = .top
            config.layout.horizontalPadding = 22
            config.layout.interludeDotScale = 2.0
            config.motion.springDuration = 0.50
            config.motion.springBounce = 0.34
            config.motion.dynamicSpringDuration = true
            config.motion.focusesInterludeSlot = true
            config.effects.blurTransition = 0.40
            config.behavior.timing.isLeadInEnabled = false
            config.behavior.timing.bridgeShortGap = 1.8
            config.behavior.timing.preservesCompletedParallelHighlight = false
            return config
        case .amllRef:
            config.layout.focusPosition = 0.35
            config.layout.focusAnchor = .center
            config.layout.interludeDotScale = 1.15
            config.motion.springDuration = 0.50
            config.motion.springBounce = 0.30
            config.motion.dynamicSpringDuration = false
            config.motion.focusesInterludeSlot = false
            config.behavior.timing.advanceStrategy = .conservative
            config.behavior.interaction.browseResumeDelay = nil
            return config
        }
    }
}

/// Exhaustive diff-only Swift code generator covering EVERY public property across all 8 groups
/// of `LyricsConfiguration`. When `config == LyricsConfiguration()`, emits a single clean line.
enum LyricsConfigurationCodeGenerator {
    static func generateSwift(for config: LyricsConfiguration) -> String {
        let base = LyricsConfiguration()
        if config == base {
            return """
            import MelismaKit

            let configuration = LyricsConfiguration()
            """
        }

        var lines: [String] = [
            "import MelismaKit",
            "",
            "var configuration = LyricsConfiguration()",
        ]

        // 1. Typography
        let t = config.typography, bt = base.typography
        if t.fontFamily != bt.fontFamily { lines.append("configuration.typography.fontFamily = \(fmtOptString(t.fontFamily))") }
        if t.cjkFontFamily != bt.cjkFontFamily { lines.append("configuration.typography.cjkFontFamily = \(fmtOptString(t.cjkFontFamily))") }
        if t.fontSize != bt.fontSize { lines.append("configuration.typography.fontSize = \(fmtOptDouble(t.fontSize))") }
        if t.fontWeight != bt.fontWeight { lines.append("configuration.typography.fontWeight = \(fmtOptWeight(t.fontWeight))") }
        if t.secondaryFontFamily != bt.secondaryFontFamily { lines.append("configuration.typography.secondaryFontFamily = \(fmtOptString(t.secondaryFontFamily))") }
        if t.secondaryFontSize != bt.secondaryFontSize { lines.append("configuration.typography.secondaryFontSize = \(fmtOptDouble(t.secondaryFontSize))") }
        if t.secondaryFontWeight != bt.secondaryFontWeight { lines.append("configuration.typography.secondaryFontWeight = \(fmtOptWeight(t.secondaryFontWeight))") }

        // 2. Layout
        let l = config.layout, bl = base.layout
        if l.focusPosition != bl.focusPosition { lines.append("configuration.layout.focusPosition = \(fmtOptDouble(l.focusPosition))") }
        if l.focusAnchor != bl.focusAnchor { lines.append("configuration.layout.focusAnchor = .\(l.focusAnchor.rawValue)") }
        if l.focusOffset != bl.focusOffset { lines.append("configuration.layout.focusOffset = \(fmtDouble(l.focusOffset))") }
        if l.horizontalPadding != bl.horizontalPadding { lines.append("configuration.layout.horizontalPadding = \(fmtOptDouble(l.horizontalPadding))") }
        if l.lineWrapping != bl.lineWrapping { lines.append("configuration.layout.lineWrapping = .\(l.lineWrapping.rawValue)") }
        if l.hidesPassedLines != bl.hidesPassedLines { lines.append("configuration.layout.hidesPassedLines = \(l.hidesPassedLines)") }
        if l.alwaysPostpositionsBackground != bl.alwaysPostpositionsBackground { lines.append("configuration.layout.alwaysPostpositionsBackground = \(l.alwaysPostpositionsBackground)") }
        if l.interludeDotScale != bl.interludeDotScale { lines.append("configuration.layout.interludeDotScale = \(fmtDouble(l.interludeDotScale))") }

        // 3. Appearance
        let a = config.appearance, ba = base.appearance
        if a.palette != ba.palette {
            if let pal = a.palette {
                if pal == .dark {
                    lines.append("configuration.appearance.palette = .dark")
                } else if pal == .light {
                    lines.append("configuration.appearance.palette = .light")
                } else {
                    lines.append("configuration.appearance.palette = \(fmtPalette(pal))")
                }
            } else {
                lines.append("configuration.appearance.palette = nil")
            }
        }
        if a.backdropColor != ba.backdropColor { lines.append("configuration.appearance.backdropColor = \(fmtOptColor(a.backdropColor))") }
        if a.contentOpacity != ba.contentOpacity { lines.append("configuration.appearance.contentOpacity = \(fmtDouble(a.contentOpacity))") }
        if a.inactiveRowOpacity != ba.inactiveRowOpacity { lines.append("configuration.appearance.inactiveRowOpacity = \(fmtDouble(a.inactiveRowOpacity))") }
        let comp = a.compositing, bcomp = ba.compositing
        if comp.renderPass != bcomp.renderPass { lines.append("configuration.appearance.compositing.renderPass = .\(comp.renderPass.rawValue)") }
        if comp.isOpaqueSurface != bcomp.isOpaqueSurface { lines.append("configuration.appearance.compositing.isOpaqueSurface = \(comp.isOpaqueSurface)") }
        if comp.surfaceBlendMode != bcomp.surfaceBlendMode { lines.append("configuration.appearance.compositing.surfaceBlendMode = .\(comp.surfaceBlendMode.rawValue)") }
        if comp.channelBlend != bcomp.channelBlend {
            lines.append("configuration.appearance.compositing.channelBlend = LyricsChannelBlend(inactive: \(fmtOptBlend(comp.channelBlend.inactive)), current: \(fmtOptBlend(comp.channelBlend.current)), highlight: \(fmtOptBlend(comp.channelBlend.highlight)))")
        }
        if comp.hidesActiveMainLine != bcomp.hidesActiveMainLine { lines.append("configuration.appearance.compositing.hidesActiveMainLine = \(comp.hidesActiveMainLine)") }

        // 4. Motion
        let m = config.motion, bm = base.motion
        if m.isSpringEnabled != bm.isSpringEnabled { lines.append("configuration.motion.isSpringEnabled = \(m.isSpringEnabled)") }
        if m.springDuration != bm.springDuration { lines.append("configuration.motion.springDuration = \(fmtDouble(m.springDuration))") }
        if m.springBounce != bm.springBounce { lines.append("configuration.motion.springBounce = \(fmtDouble(m.springBounce))") }
        if m.dynamicSpringDuration != bm.dynamicSpringDuration { lines.append("configuration.motion.dynamicSpringDuration = \(m.dynamicSpringDuration)") }
        if m.customPositionSpring != bm.customPositionSpring {
            if let s = m.customPositionSpring {
                lines.append("configuration.motion.customPositionSpring = \(fmtSpring(s))")
            } else {
                lines.append("configuration.motion.customPositionSpring = nil")
            }
        }
        if m.resizeSpring != bm.resizeSpring { lines.append("configuration.motion.resizeSpring = \(fmtSpring(m.resizeSpring))") }
        if m.clickStagger != bm.clickStagger { lines.append("configuration.motion.clickStagger = \(fmtDouble(m.clickStagger))") }
        if m.backgroundTransition != bm.backgroundTransition { lines.append("configuration.motion.backgroundTransition = \(fmtDouble(m.backgroundTransition))") }
        if m.focusesInterludeSlot != bm.focusesInterludeSlot { lines.append("configuration.motion.focusesInterludeSlot = \(m.focusesInterludeSlot)") }
        if m.exitFade != bm.exitFade { lines.append("configuration.motion.exitFade = \(fmtDouble(m.exitFade))") }
        if m.catchUpMinimum != bm.catchUpMinimum { lines.append("configuration.motion.catchUpMinimum = \(fmtDouble(m.catchUpMinimum))") }
        if m.catchUpMaximum != bm.catchUpMaximum { lines.append("configuration.motion.catchUpMaximum = \(fmtDouble(m.catchUpMaximum))") }

        // 5. Effects
        let e = config.effects, be = base.effects
        if e.highlightMode != be.highlightMode { lines.append("configuration.effects.highlightMode = .\(e.highlightMode.rawValue)") }
        if e.wordFadeWidth != be.wordFadeWidth { lines.append("configuration.effects.wordFadeWidth = \(fmtDouble(e.wordFadeWidth))") }
        if e.forcesLineTiming != be.forcesLineTiming { lines.append("configuration.effects.forcesLineTiming = \(e.forcesLineTiming)") }
        if e.isBlurEnabled != be.isBlurEnabled { lines.append("configuration.effects.isBlurEnabled = \(e.isBlurEnabled)") }
        if e.blurRadius != be.blurRadius { lines.append("configuration.effects.blurRadius = \(fmtDouble(e.blurRadius))") }
        if e.maxBlurRadius != be.maxBlurRadius { lines.append("configuration.effects.maxBlurRadius = \(fmtDouble(e.maxBlurRadius))") }
        if e.blurTransition != be.blurTransition { lines.append("configuration.effects.blurTransition = \(fmtDouble(e.blurTransition))") }
        if e.bakesSettledBlur != be.bakesSettledBlur { lines.append("configuration.effects.bakesSettledBlur = \(e.bakesSettledBlur)") }
        if e.isScaleEnabled != be.isScaleEnabled { lines.append("configuration.effects.isScaleEnabled = \(e.isScaleEnabled)") }
        if e.isEmphasisEnabled != be.isEmphasisEnabled { lines.append("configuration.effects.isEmphasisEnabled = \(e.isEmphasisEnabled)") }
        if e.isGlowEnabled != be.isGlowEnabled { lines.append("configuration.effects.isGlowEnabled = \(e.isGlowEnabled)") }
        if e.glowRadiusScale != be.glowRadiusScale { lines.append("configuration.effects.glowRadiusScale = \(fmtDouble(e.glowRadiusScale))") }

        // 6. Content
        let c = config.content, bc = base.content
        if c.showsTranslation != bc.showsTranslation { lines.append("configuration.content.showsTranslation = \(c.showsTranslation)") }
        if c.showsRomanization != bc.showsRomanization { lines.append("configuration.content.showsRomanization = \(c.showsRomanization)") }
        if c.showsRuby != bc.showsRuby { lines.append("configuration.content.showsRuby = \(c.showsRuby)") }
        if c.preferredTranslationLanguage != bc.preferredTranslationLanguage { lines.append("configuration.content.preferredTranslationLanguage = \(fmtOptString(c.preferredTranslationLanguage))") }
        if c.preferredRomanizationLanguage != bc.preferredRomanizationLanguage { lines.append("configuration.content.preferredRomanizationLanguage = \(fmtOptString(c.preferredRomanizationLanguage))") }
        if c.obscenityFilter != bc.obscenityFilter { lines.append("configuration.content.obscenityFilter = .\(c.obscenityFilter.rawValue)") }
        if c.obscenityMaskCharacter != bc.obscenityMaskCharacter { lines.append("configuration.content.obscenityMaskCharacter = \(fmtString(c.obscenityMaskCharacter))") }
        if c.footerText != bc.footerText { lines.append("configuration.content.footerText = \(fmtOptString(c.footerText))") }

        // 7. Behavior
        let bt2 = config.behavior.timing, bbt2 = base.behavior.timing
        if bt2.isLeadInEnabled != bbt2.isLeadInEnabled { lines.append("configuration.behavior.timing.isLeadInEnabled = \(bt2.isLeadInEnabled)") }
        if bt2.advanceStrategy != bbt2.advanceStrategy { lines.append("configuration.behavior.timing.advanceStrategy = .\(bt2.advanceStrategy.rawValue)") }
        if bt2.trackOffset != bbt2.trackOffset { lines.append("configuration.behavior.timing.trackOffset = \(fmtDouble(bt2.trackOffset))") }
        if bt2.visualAdvance != bbt2.visualAdvance { lines.append("configuration.behavior.timing.visualAdvance = \(fmtDouble(bt2.visualAdvance))") }
        if bt2.seekOffset != bbt2.seekOffset { lines.append("configuration.behavior.timing.seekOffset = \(fmtDouble(bt2.seekOffset))") }
        if bt2.leadIn != bbt2.leadIn { lines.append("configuration.behavior.timing.leadIn = \(fmtDouble(bt2.leadIn))") }
        if bt2.nearSwitchGap != bbt2.nearSwitchGap { lines.append("configuration.behavior.timing.nearSwitchGap = \(fmtDouble(bt2.nearSwitchGap))") }
        if bt2.bridgeShortGap != bbt2.bridgeShortGap { lines.append("configuration.behavior.timing.bridgeShortGap = \(fmtDouble(bt2.bridgeShortGap))") }
        if bt2.preservesCompletedParallelHighlight != bbt2.preservesCompletedParallelHighlight { lines.append("configuration.behavior.timing.preservesCompletedParallelHighlight = \(bt2.preservesCompletedParallelHighlight)") }
        if bt2.highlightAnticipation != bbt2.highlightAnticipation { lines.append("configuration.behavior.timing.highlightAnticipation = \(fmtDouble(bt2.highlightAnticipation))") }

        let bi = config.behavior.interaction, bbi = base.behavior.interaction
        if bi.browseResumeDelay != bbi.browseResumeDelay { lines.append("configuration.behavior.interaction.browseResumeDelay = \(fmtOptDouble(bi.browseResumeDelay))") }
        if bi.pointerExitDelay != bbi.pointerExitDelay { lines.append("configuration.behavior.interaction.pointerExitDelay = \(fmtDouble(bi.pointerExitDelay))") }
        if bi.showsHoverBackground != bbi.showsHoverBackground { lines.append("configuration.behavior.interaction.showsHoverBackground = \(bi.showsHoverBackground)") }
        if bi.showsTapHighlight != bbi.showsTapHighlight { lines.append("configuration.behavior.interaction.showsTapHighlight = \(bi.showsTapHighlight.map(String.init) ?? "nil")") }

        let bo = config.behavior.outro, bbo = base.behavior.outro
        if bo.autoHide != bbo.autoHide { lines.append("configuration.behavior.outro.autoHide = \(bo.autoHide)") }
        if bo.minimumDuration != bbo.minimumDuration { lines.append("configuration.behavior.outro.minimumDuration = \(fmtDouble(bo.minimumDuration))") }
        if bo.hideDelay != bbo.hideDelay { lines.append("configuration.behavior.outro.hideDelay = \(fmtDouble(bo.hideDelay))") }
        if bo.fadeDuration != bbo.fadeDuration { lines.append("configuration.behavior.outro.fadeDuration = \(fmtDouble(bo.fadeDuration))") }

        // 8. Performance
        let p = config.performance, bp = base.performance
        if p.cacheBudgetBytes != bp.cacheBudgetBytes { lines.append("configuration.performance.cacheBudgetBytes = \(p.cacheBudgetBytes)") }
        if p.overscan != bp.overscan { lines.append("configuration.performance.overscan = \(fmtDouble(p.overscan))") }
        if p.renderScale != bp.renderScale { lines.append("configuration.performance.renderScale = \(fmtDouble(p.renderScale))") }
        if p.fpsCap != bp.fpsCap { lines.append("configuration.performance.fpsCap = \(p.fpsCap)") }

        return lines.joined(separator: "\n")
    }

    static func encodeJSON(_ config: LyricsConfiguration) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(config)
    }

    static func decodeJSON(_ data: Data) throws -> LyricsConfiguration {
        try JSONDecoder().decode(LyricsConfiguration.self, from: data)
    }

    private static func fmtDouble(_ v: Double) -> String {
        let rounded = (v * 1000).rounded() / 1000
        if rounded == rounded.rounded() { return String(format: "%.1f", rounded) }
        return String(format: "%.3g", rounded)
    }

    private static func fmtOptDouble(_ v: Double?) -> String {
        v.map(fmtDouble) ?? "nil"
    }

    private static func fmtString(_ s: String) -> String {
        let escaped = s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private static func fmtOptString(_ s: String?) -> String {
        s.map(fmtString) ?? "nil"
    }

    private static func fmtWeight(_ w: LyricsFontWeight) -> String {
        switch w {
        case .ultraLight: return ".ultraLight"
        case .thin: return ".thin"
        case .light: return ".light"
        case .regular: return ".regular"
        case .medium: return ".medium"
        case .semibold: return ".semibold"
        case .bold: return ".bold"
        case .heavy: return ".heavy"
        case .black: return ".black"
        case .css(let v): return ".css(\(fmtDouble(v)))"
        }
    }

    private static func fmtOptWeight(_ w: LyricsFontWeight?) -> String {
        w.map(fmtWeight) ?? "nil"
    }

    private static func fmtOptBlend(_ b: LyricsBlendMode?) -> String {
        b.map { ".\($0.rawValue)" } ?? "nil"
    }

    private static func fmtColor(_ c: LyricsColor) -> String {
        "LyricsColor(\(fmtDouble(c.red)), \(fmtDouble(c.green)), \(fmtDouble(c.blue)), alpha: \(fmtDouble(c.alpha)), displayP3: \(c.usesDisplayP3))"
    }

    private static func fmtOptColor(_ c: LyricsColor?) -> String {
        c.map(fmtColor) ?? "nil"
    }

    private static func fmtSpring(_ s: SpringParameters) -> String {
        "SpringParameters(mass: \(fmtDouble(s.mass)), damping: \(fmtDouble(s.damping)), stiffness: \(fmtDouble(s.stiffness)), isSoft: \(s.isSoft))"
    }

    private static func fmtPalette(_ p: LyricsPalette) -> String {
        """
        LyricsPalette(
            mainActive: \(fmtColor(p.mainActive)),
            mainInactive: \(fmtColor(p.mainInactive)),
            lineTimingInactive: \(fmtOptColor(p.lineTimingInactive)),
            secondary: \(fmtColor(p.secondary)),
            lineTimingSecondary: \(fmtOptColor(p.lineTimingSecondary)),
            backgroundActive: \(fmtColor(p.backgroundActive)),
            backgroundInactive: \(fmtColor(p.backgroundInactive)),
            backgroundKaraoke: \(fmtColor(p.backgroundKaraoke)),
            emphasisGlow: \(fmtColor(p.emphasisGlow)),
            footer: \(fmtColor(p.footer)),
            backgroundBaseOpacity: \(fmtDouble(p.backgroundBaseOpacity)),
            backgroundKaraokeOpacity: \(fmtDouble(p.backgroundKaraokeOpacity))
        )
        """
    }
}
