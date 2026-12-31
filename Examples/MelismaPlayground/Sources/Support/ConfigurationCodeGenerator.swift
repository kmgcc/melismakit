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

/// Built-in comparison presets for default evaluation.
enum CandidateComparisonPreset: String, CaseIterable, Identifiable {
    case standard = "AM 移动端"
    case muciRef = "Muci 参考"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .standard: return String(localized: "AM 移动端")
        case .muciRef: return String(localized: "Muci 参考")
        }
    }

    var configuration: LyricsConfiguration {
        var config = LyricsConfiguration()
        switch self {
        case .standard:
            config.typography.fontFamily = " "
            #if os(iOS)
            config.typography.fontWeight = .css(700)
            config.typography.secondaryFontWeight = .css(700)
            #else
            config.typography.fontWeight = .css(600)
            config.typography.secondaryFontWeight = .css(500)
            #endif
            config.layout.focusOffset = 120
            config.motion.exitFadeDelay = 0.05
            config.motion.exitBlurDelay = 0.05
            config.effects.glowRadiusScale = 0.65
            config.effects.glowExposure = 0.85
            config.behavior.interaction.browseResumeDelay = 3
            config.behavior.interaction.showsHoverBackground = true
            config.behavior.outro.autoHide = false
            return config
        case .muciRef:
            config.typography.fontSize = 36
            config.typography.fontWeight = .css(100)
            config.typography.secondaryFontWeight = .css(200)
            config.layout.focusPosition = 0.27
            config.layout.focusAnchor = .top
            config.layout.focusOffset = 0
            config.layout.interludeDotScale = 1.6
            config.motion.springDuration = 0.50
            config.motion.springBounce = 0.75
            config.motion.dynamicSpringDuration = true
            config.motion.focusesInterludeSlot = true
            config.effects.blurRadius = 2.25
            config.effects.maxBlurRadius = 4.5
            config.effects.blurTransition = 0.45
            config.behavior.interaction.browseResumeDelay = 2
            return config
        }
    }
}

/// Generates an editable Swift representation of a complete configuration or its changes from defaults.
enum LyricsConfigurationCodeGenerator {
    static func generateSwift(for config: LyricsConfiguration, includeDefaults: Bool) -> String {
        let base = LyricsConfiguration()
        if !includeDefaults && config == base {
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
        if includeDefaults || t.fontFamily != bt.fontFamily { lines.append("configuration.typography.fontFamily = \(fmtOptString(t.fontFamily))") }
        if includeDefaults || t.cjkFontFamily != bt.cjkFontFamily { lines.append("configuration.typography.cjkFontFamily = \(fmtOptString(t.cjkFontFamily))") }
        if includeDefaults || t.fontSize != bt.fontSize { lines.append("configuration.typography.fontSize = \(fmtOptDouble(t.fontSize))") }
        if includeDefaults || t.fontWeight != bt.fontWeight { lines.append("configuration.typography.fontWeight = \(fmtOptWeight(t.fontWeight))") }
        if includeDefaults || t.secondaryFontFamily != bt.secondaryFontFamily { lines.append("configuration.typography.secondaryFontFamily = \(fmtOptString(t.secondaryFontFamily))") }
        if includeDefaults || t.secondaryFontSize != bt.secondaryFontSize { lines.append("configuration.typography.secondaryFontSize = \(fmtOptDouble(t.secondaryFontSize))") }
        if includeDefaults || t.secondaryFontWeight != bt.secondaryFontWeight { lines.append("configuration.typography.secondaryFontWeight = \(fmtOptWeight(t.secondaryFontWeight))") }
        if includeDefaults || t.backgroundFontFamily != bt.backgroundFontFamily { lines.append("configuration.typography.backgroundFontFamily = \(fmtOptString(t.backgroundFontFamily))") }
        if includeDefaults || t.backgroundFontSize != bt.backgroundFontSize { lines.append("configuration.typography.backgroundFontSize = \(fmtOptDouble(t.backgroundFontSize))") }
        if includeDefaults || t.backgroundFontWeight != bt.backgroundFontWeight { lines.append("configuration.typography.backgroundFontWeight = \(fmtOptWeight(t.backgroundFontWeight))") }

        // 2. Layout
        let l = config.layout, bl = base.layout
        if includeDefaults || l.focusPosition != bl.focusPosition { lines.append("configuration.layout.focusPosition = \(fmtOptDouble(l.focusPosition))") }
        if includeDefaults || l.focusAnchor != bl.focusAnchor { lines.append("configuration.layout.focusAnchor = .\(l.focusAnchor.rawValue)") }
        if includeDefaults || l.focusOffset != bl.focusOffset { lines.append("configuration.layout.focusOffset = \(fmtDouble(l.focusOffset))") }
        if includeDefaults || l.horizontalPadding != bl.horizontalPadding { lines.append("configuration.layout.horizontalPadding = \(fmtOptDouble(l.horizontalPadding))") }
        if includeDefaults || l.horizontalAlignment != bl.horizontalAlignment { lines.append("configuration.layout.horizontalAlignment = .\(l.horizontalAlignment.rawValue)") }
        if includeDefaults || l.lineWrapping != bl.lineWrapping { lines.append("configuration.layout.lineWrapping = .\(l.lineWrapping.rawValue)") }
        if includeDefaults || l.hidesPassedLines != bl.hidesPassedLines { lines.append("configuration.layout.hidesPassedLines = \(l.hidesPassedLines)") }
        if includeDefaults || l.alwaysPostpositionsBackground != bl.alwaysPostpositionsBackground { lines.append("configuration.layout.alwaysPostpositionsBackground = \(l.alwaysPostpositionsBackground)") }
        if includeDefaults || l.interludeDotScale != bl.interludeDotScale { lines.append("configuration.layout.interludeDotScale = \(fmtDouble(l.interludeDotScale))") }

        // 3. Appearance
        let a = config.appearance, ba = base.appearance
        if includeDefaults || a.palette != ba.palette {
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
        if includeDefaults || a.backdropColor != ba.backdropColor { lines.append("configuration.appearance.backdropColor = \(fmtOptColor(a.backdropColor))") }
        if includeDefaults || a.contentOpacity != ba.contentOpacity { lines.append("configuration.appearance.contentOpacity = \(fmtDouble(a.contentOpacity))") }
        if includeDefaults || a.inactiveRowOpacity != ba.inactiveRowOpacity { lines.append("configuration.appearance.inactiveRowOpacity = \(fmtDouble(a.inactiveRowOpacity))") }
        let comp = a.compositing, bcomp = ba.compositing
        if includeDefaults || comp.renderPass != bcomp.renderPass { lines.append("configuration.appearance.compositing.renderPass = .\(comp.renderPass.rawValue)") }
        if includeDefaults || comp.isOpaqueSurface != bcomp.isOpaqueSurface { lines.append("configuration.appearance.compositing.isOpaqueSurface = \(comp.isOpaqueSurface)") }
        if includeDefaults || comp.surfaceBlendMode != bcomp.surfaceBlendMode { lines.append("configuration.appearance.compositing.surfaceBlendMode = .\(comp.surfaceBlendMode.rawValue)") }
        if includeDefaults || comp.channelBlend != bcomp.channelBlend {
            lines.append("configuration.appearance.compositing.channelBlend = LyricsChannelBlend(inactive: \(fmtOptBlend(comp.channelBlend.inactive)), current: \(fmtOptBlend(comp.channelBlend.current)), highlight: \(fmtOptBlend(comp.channelBlend.highlight)))")
        }

        // 4. Motion
        let m = config.motion, bm = base.motion
        if includeDefaults || m.isSpringEnabled != bm.isSpringEnabled { lines.append("configuration.motion.isSpringEnabled = \(m.isSpringEnabled)") }
        if includeDefaults || m.springDuration != bm.springDuration { lines.append("configuration.motion.springDuration = \(fmtDouble(m.springDuration))") }
        if includeDefaults || m.springBounce != bm.springBounce { lines.append("configuration.motion.springBounce = \(fmtDouble(m.springBounce))") }
        if includeDefaults || m.dynamicSpringDuration != bm.dynamicSpringDuration { lines.append("configuration.motion.dynamicSpringDuration = \(m.dynamicSpringDuration)") }
        if includeDefaults || m.customPositionSpring != bm.customPositionSpring {
            if let s = m.customPositionSpring {
                lines.append("configuration.motion.customPositionSpring = \(fmtSpring(s))")
            } else {
                lines.append("configuration.motion.customPositionSpring = nil")
            }
        }
        if includeDefaults || m.resizeSpring != bm.resizeSpring { lines.append("configuration.motion.resizeSpring = \(fmtSpring(m.resizeSpring))") }
        if includeDefaults || m.clickStagger != bm.clickStagger { lines.append("configuration.motion.clickStagger = \(fmtDouble(m.clickStagger))") }
        if includeDefaults || m.backgroundTransition != bm.backgroundTransition { lines.append("configuration.motion.backgroundTransition = \(fmtDouble(m.backgroundTransition))") }
        if includeDefaults || m.focusesInterludeSlot != bm.focusesInterludeSlot { lines.append("configuration.motion.focusesInterludeSlot = \(m.focusesInterludeSlot)") }
        if includeDefaults || m.compactsInterludeSlot != bm.compactsInterludeSlot { lines.append("configuration.motion.compactsInterludeSlot = \(m.compactsInterludeSlot)") }
        if includeDefaults || m.exitFade != bm.exitFade { lines.append("configuration.motion.exitFade = \(fmtDouble(m.exitFade))") }
        if includeDefaults || m.exitFadeDelay != bm.exitFadeDelay { lines.append("configuration.motion.exitFadeDelay = \(fmtDouble(m.exitFadeDelay))") }
        if includeDefaults || m.exitBlurDelay != bm.exitBlurDelay { lines.append("configuration.motion.exitBlurDelay = \(fmtDouble(m.exitBlurDelay))") }
        if includeDefaults || m.outroExitDuration != bm.outroExitDuration { lines.append("configuration.motion.outroExitDuration = \(fmtDouble(m.outroExitDuration))") }
        if includeDefaults || m.catchUpMinimum != bm.catchUpMinimum { lines.append("configuration.motion.catchUpMinimum = \(fmtDouble(m.catchUpMinimum))") }
        if includeDefaults || m.catchUpMaximum != bm.catchUpMaximum { lines.append("configuration.motion.catchUpMaximum = \(fmtDouble(m.catchUpMaximum))") }

        // 5. Effects
        let e = config.effects, be = base.effects
        if includeDefaults || e.highlightMode != be.highlightMode { lines.append("configuration.effects.highlightMode = .\(e.highlightMode.rawValue)") }
        if includeDefaults || e.wordFadeWidth != be.wordFadeWidth { lines.append("configuration.effects.wordFadeWidth = \(fmtDouble(e.wordFadeWidth))") }
        if includeDefaults || e.topEdgeFadeFraction != be.topEdgeFadeFraction { lines.append("configuration.effects.topEdgeFadeFraction = \(fmtDouble(e.topEdgeFadeFraction))") }
        if includeDefaults || e.bottomEdgeFadeFraction != be.bottomEdgeFadeFraction { lines.append("configuration.effects.bottomEdgeFadeFraction = \(fmtDouble(e.bottomEdgeFadeFraction))") }
        if includeDefaults || e.forcesLineTiming != be.forcesLineTiming { lines.append("configuration.effects.forcesLineTiming = \(e.forcesLineTiming)") }
        if includeDefaults || e.isBlurEnabled != be.isBlurEnabled { lines.append("configuration.effects.isBlurEnabled = \(e.isBlurEnabled)") }
        if includeDefaults || e.blurRadius != be.blurRadius { lines.append("configuration.effects.blurRadius = \(fmtDouble(e.blurRadius))") }
        if includeDefaults || e.blurRowStep != be.blurRowStep { lines.append("configuration.effects.blurRowStep = \(fmtDouble(e.blurRowStep))") }
        if includeDefaults || e.maxBlurRadius != be.maxBlurRadius { lines.append("configuration.effects.maxBlurRadius = \(fmtDouble(e.maxBlurRadius))") }
        if includeDefaults || e.blurTransition != be.blurTransition { lines.append("configuration.effects.blurTransition = \(fmtDouble(e.blurTransition))") }
        if includeDefaults || e.bakesSettledBlur != be.bakesSettledBlur { lines.append("configuration.effects.bakesSettledBlur = \(e.bakesSettledBlur)") }
        if includeDefaults || e.isInactiveRowScaleEnabled != be.isInactiveRowScaleEnabled { lines.append("configuration.effects.isInactiveRowScaleEnabled = \(e.isInactiveRowScaleEnabled)") }
        if includeDefaults || e.inactiveRowScale != be.inactiveRowScale { lines.append("configuration.effects.inactiveRowScale = \(fmtDouble(e.inactiveRowScale))") }
        if includeDefaults || e.isEmphasisEnabled != be.isEmphasisEnabled { lines.append("configuration.effects.isEmphasisEnabled = \(e.isEmphasisEnabled)") }
        if includeDefaults || e.groupsEmphasisByWord != be.groupsEmphasisByWord { lines.append("configuration.effects.groupsEmphasisByWord = \(e.groupsEmphasisByWord)") }
        if includeDefaults || e.isGlowEnabled != be.isGlowEnabled { lines.append("configuration.effects.isGlowEnabled = \(e.isGlowEnabled)") }
        if includeDefaults || e.glowRadiusScale != be.glowRadiusScale { lines.append("configuration.effects.glowRadiusScale = \(fmtDouble(e.glowRadiusScale))") }
        if includeDefaults || e.glowExposure != be.glowExposure { lines.append("configuration.effects.glowExposure = \(fmtDouble(e.glowExposure))") }

        // 6. Content
        let c = config.content, bc = base.content
        if includeDefaults || c.showsTranslation != bc.showsTranslation { lines.append("configuration.content.showsTranslation = \(c.showsTranslation)") }
        if includeDefaults || c.showsRomanization != bc.showsRomanization { lines.append("configuration.content.showsRomanization = \(c.showsRomanization)") }
        if includeDefaults || c.showsRuby != bc.showsRuby { lines.append("configuration.content.showsRuby = \(c.showsRuby)") }
        if includeDefaults || c.preferredTranslationLanguage != bc.preferredTranslationLanguage { lines.append("configuration.content.preferredTranslationLanguage = \(fmtOptString(c.preferredTranslationLanguage))") }
        if includeDefaults || c.preferredRomanizationLanguage != bc.preferredRomanizationLanguage { lines.append("configuration.content.preferredRomanizationLanguage = \(fmtOptString(c.preferredRomanizationLanguage))") }
        if includeDefaults || c.obscenityFilter != bc.obscenityFilter { lines.append("configuration.content.obscenityFilter = .\(c.obscenityFilter.rawValue)") }
        if includeDefaults || c.obscenityMaskCharacter != bc.obscenityMaskCharacter { lines.append("configuration.content.obscenityMaskCharacter = \(fmtString(c.obscenityMaskCharacter))") }
        if includeDefaults || c.footerText != bc.footerText { lines.append("configuration.content.footerText = \(fmtOptString(c.footerText))") }

        // 7. Behavior
        let bt2 = config.behavior.timing, bbt2 = base.behavior.timing
        if includeDefaults || bt2.isLeadInEnabled != bbt2.isLeadInEnabled { lines.append("configuration.behavior.timing.isLeadInEnabled = \(bt2.isLeadInEnabled)") }
        if includeDefaults || bt2.advanceStrategy != bbt2.advanceStrategy { lines.append("configuration.behavior.timing.advanceStrategy = .\(bt2.advanceStrategy.rawValue)") }
        if includeDefaults || bt2.trackOffset != bbt2.trackOffset { lines.append("configuration.behavior.timing.trackOffset = \(fmtDouble(bt2.trackOffset))") }
        if includeDefaults || bt2.highlightAdvance != bbt2.highlightAdvance { lines.append("configuration.behavior.timing.highlightAdvance = \(fmtDouble(bt2.highlightAdvance))") }
        if includeDefaults || bt2.seekOffset != bbt2.seekOffset { lines.append("configuration.behavior.timing.seekOffset = \(fmtDouble(bt2.seekOffset))") }
        if includeDefaults || bt2.leadIn != bbt2.leadIn { lines.append("configuration.behavior.timing.leadIn = \(fmtDouble(bt2.leadIn))") }
        if includeDefaults || bt2.nearSwitchGap != bbt2.nearSwitchGap { lines.append("configuration.behavior.timing.nearSwitchGap = \(fmtDouble(bt2.nearSwitchGap))") }
        if includeDefaults || bt2.bridgeShortGap != bbt2.bridgeShortGap { lines.append("configuration.behavior.timing.bridgeShortGap = \(fmtDouble(bt2.bridgeShortGap))") }
        if includeDefaults || bt2.backgroundYieldsToNextLine != bbt2.backgroundYieldsToNextLine { lines.append("configuration.behavior.timing.backgroundYieldsToNextLine = \(bt2.backgroundYieldsToNextLine)") }
        if includeDefaults || bt2.preservesCompletedParallelHighlight != bbt2.preservesCompletedParallelHighlight { lines.append("configuration.behavior.timing.preservesCompletedParallelHighlight = \(bt2.preservesCompletedParallelHighlight)") }
        if includeDefaults || bt2.highlightAnticipation != bbt2.highlightAnticipation { lines.append("configuration.behavior.timing.highlightAnticipation = \(fmtDouble(bt2.highlightAnticipation))") }

        let bi = config.behavior.interaction, bbi = base.behavior.interaction
        if includeDefaults || bi.browseResumeDelay != bbi.browseResumeDelay { lines.append("configuration.behavior.interaction.browseResumeDelay = \(fmtOptDouble(bi.browseResumeDelay))") }
        if includeDefaults || bi.pointerExitDelay != bbi.pointerExitDelay { lines.append("configuration.behavior.interaction.pointerExitDelay = \(fmtDouble(bi.pointerExitDelay))") }
        if includeDefaults || bi.showsHoverBackground != bbi.showsHoverBackground { lines.append("configuration.behavior.interaction.showsHoverBackground = \(bi.showsHoverBackground)") }
        if includeDefaults || bi.showsTapHighlight != bbi.showsTapHighlight { lines.append("configuration.behavior.interaction.showsTapHighlight = \(bi.showsTapHighlight.map(String.init) ?? "nil")") }

        let bo = config.behavior.outro, bbo = base.behavior.outro
        if includeDefaults || bo.autoHide != bbo.autoHide { lines.append("configuration.behavior.outro.autoHide = \(bo.autoHide)") }
        if includeDefaults || bo.minimumDuration != bbo.minimumDuration { lines.append("configuration.behavior.outro.minimumDuration = \(fmtDouble(bo.minimumDuration))") }
        if includeDefaults || bo.hideDelay != bbo.hideDelay { lines.append("configuration.behavior.outro.hideDelay = \(fmtDouble(bo.hideDelay))") }
        if includeDefaults || bo.fadeDuration != bbo.fadeDuration { lines.append("configuration.behavior.outro.fadeDuration = \(fmtDouble(bo.fadeDuration))") }

        // 8. Performance
        let p = config.performance, bp = base.performance
        if includeDefaults || p.cacheBudgetBytes != bp.cacheBudgetBytes { lines.append("configuration.performance.cacheBudgetBytes = \(p.cacheBudgetBytes)") }
        if includeDefaults || p.overscan != bp.overscan { lines.append("configuration.performance.overscan = \(fmtDouble(p.overscan))") }
        if includeDefaults || p.renderScale != bp.renderScale { lines.append("configuration.performance.renderScale = \(fmtDouble(p.renderScale))") }
        if includeDefaults || p.fpsCap != bp.fpsCap { lines.append("configuration.performance.fpsCap = \(p.fpsCap)") }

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
        if v.isNaN { return ".nan" }
        if v.isInfinite { return v.sign == .minus ? "-.infinity" : ".infinity" }
        return String(v)
    }

    private static func fmtOptDouble(_ v: Double?) -> String {
        v.map(fmtDouble) ?? "nil"
    }

    private static func fmtString(_ s: String) -> String {
        String(reflecting: s)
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
