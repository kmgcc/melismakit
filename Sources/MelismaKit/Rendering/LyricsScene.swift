import CoreGraphics
import CoreText
import Foundation

/// How a glyph resolves its two ink layers.
enum GlyphRenderMode: Float {
    /// Inactive ink only.
    case base = 0
    /// Karaoke sweep: the active ink layer ramps in across `sweepFeather`.
    case sweep = 1
    /// Active ink only.
    case active = 3
}

/// Immutable, resolved appearance of one glyph for the current frame.
///
/// Everything the Metal renderer needs is already computed here: the renderer
/// never touches springs, timing policy or palette resolution.
struct GlyphVisual: Equatable {
    /// Destination rect in the owning line's coordinate space, already scaled.
    var frame: CGRect
    var baseColor: LyricsColor
    var activeColor: LyricsColor
    var baseAlpha: Double
    var activeAlpha: Double
    /// Sweep edge in points relative to the mask's left edge.
    var sweepBoundary: Double
    var sweepFeather: Double
    var mode: GlyphRenderMode
    var glowRadius: Double
    var glowOpacity: Double
    var glowColor: LyricsColor
    /// Fade applied when a glyph appears after a content toggle.
    var appearance: Double = 1
}

/// Every input `GlyphNode` needs from its line for one frame.
struct GlyphUpdateContext {
    var now: Double
    var media: Double
    /// Media clock used for the per-word float; line-timed rows park it far in
    /// the past so the float stays at zero.
    var floatTime: Double
    var cadence: Double = 1
    var logicalX: Double
    var cursor: Double
    var fade: Double
    var darkAlpha: Double
    var brightAlpha: Double
    var config: LyricsConfiguration
    var palette: LyricsPalette
    var reduceMotion: Bool = false
    var float: Double
    var background: Bool = false
    var subline: Bool = false
    var lifetime: Double = 1
    var motionLifetime: Double?
    var baseVisible: Bool = true
    var highlightVisible: Bool = true
    var glowVisible: Bool = true
    var lineTimed: Bool = false
    var discreteOpacity: Double?
    var animateGradient: Bool = true
}

final class GlyphNode {
    let placement: GlyphPlacement
    let padding: Double
    /// Logical size of the mask box (ink plus antialiasing margin).
    let size: CGSize
    var x: SpringTrack
    var y: SpringTrack
    private(set) var visual: GlyphVisual?
    /// Cached atlas slot; reused every frame until the rasterisation scale changes.
    var atlasSlot: GlyphAtlas.Slot?
    var atlasScale: Double = 0
    private var fadeInStart: Double?

    init?(_ placement: GlyphPlacement, previous: CGPoint?, now: Double, spring: SpringParameters = .init(), fadeIn: Bool = false, fadeInNow: Double = 0) {
        guard placement.fontSizeIsSane else { return nil }
        let font = placement.font
        let fontSize = CTFontGetSize(font)
        let padding = max(2, fontSize * 0.12)
        let height = max(fontSize * 1.2, CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font))
        self.placement = placement
        self.padding = padding
        size = CGSize(width: max(1, ceil(placement.width + padding * 2)), height: max(1, ceil(height + padding * 2)))
        x = SpringTrack(Double(previous?.x ?? placement.origin.x), spring)
        y = SpringTrack(Double(previous?.y ?? placement.origin.y), spring)
        x.retarget(placement.origin.x, at: now)
        y.retarget(placement.origin.y, at: now)
        if fadeIn { fadeInStart = fadeInNow }
    }

    var settledCursor: CGPoint {
        CGPoint(x: x.value(0), y: y.value(0))
    }

    /// `origin` is the current position of the owning word inside the line.
    /// Glyph springs stay word-local (that is how the layout authors them), so
    /// the word offset is folded in here to keep `visual.frame` line-local.
    func update(_ context: GlyphUpdateContext, emphasis: EmphasisEnvelope?, origin: CGPoint = .zero) {
        x.resolve(context.now)
        y.resolve(context.now)

        var sample = EmphasisSample()
        if !context.lineTimed, context.config.effects.isEmphasisEnabled, let emphasis, let character = placement.characterIndex {
            sample = emphasis.sample(
                context.media,
                character: character,
                fontSize: CTFontGetSize(placement.font),
                radiusScale: context.config.resolvedGlowRadiusScale,
                floatTime: context.floatTime,
                cadence: context.cadence
            )
        }
        if context.reduceMotion {
            sample.scale = 1
            sample.x = 0
            sample.y = 0
            sample.floatY = 0
        }
        let motionLifetime = context.motionLifetime ?? context.lifetime
        sample.scale = 1 + (sample.scale - 1) * motionLifetime
        sample.x *= motionLifetime
        sample.glowOpacity *= context.lifetime * (context.background ? 0.5 : 1)

        let width = size.width
        let height = size.height
        let effectiveFloat = context.reduceMotion ? 0 : context.float
        let center = CGPoint(
            x: origin.x + x.value(context.now) - padding + width / 2 + sample.x,
            y: origin.y + y.value(context.now) - padding + height / 2
                + (sample.y + sample.floatY + effectiveFloat) * motionLifetime
        )

        let ink = resolveInk(context)
        let boundary = context.animateGradient
            ? min(width + context.fade, max(-context.fade, context.cursor - context.logicalX - placement.origin.x + padding))
            : 0
        let mode: GlyphRenderMode
        if ink.highlightAlpha <= 0.0005 {
            mode = .base
        } else if !context.animateGradient {
            mode = context.cursor >= 1e8 ? .active : .base
        } else {
            mode = .sweep
        }

        let wantsGlow = context.glowVisible && sample.glowOpacity > 0.0001
        let appearance: Double = {
            guard let fadeInStart else { return 1 }
            let progress = Curves.clamp((context.now - fadeInStart) / contentToggleFadeDuration)
            return Curves.easeOut.value(at: progress)
        }()

        visual = GlyphVisual(
            frame: CGRect(
                x: center.x - width * sample.scale / 2,
                y: center.y - height * sample.scale / 2,
                width: width * sample.scale,
                height: height * sample.scale
            ),
            baseColor: ink.base,
            activeColor: ink.highlight,
            baseAlpha: ink.baseAlpha,
            activeAlpha: ink.highlightAlpha,
            sweepBoundary: boundary,
            sweepFeather: context.fade,
            mode: mode,
            glowRadius: wantsGlow ? max(0, sample.glowRadius) : 0,
            glowOpacity: wantsGlow ? sample.glowOpacity : 0,
            glowColor: context.palette.emphasisGlow,
            appearance: appearance
        )
    }

    private struct Ink {
        var base: LyricsColor
        var highlight: LyricsColor
        var baseAlpha: Double
        var highlightAlpha: Double
    }

    /// Ported verbatim from the CoreAnimation renderer: the ink pairs and their
    /// opacities are what makes the original look correct, so they are kept
    /// exactly and only the presentation mechanism changed.
    private func resolveInk(_ c: GlyphUpdateContext) -> Ink {
        let palette = c.palette
        let config = c.config
        let bgBaseOpacity = palette.sanitizedBackgroundBaseOpacity
        let bgKaraokeOpacity = palette.sanitizedBackgroundKaraokeOpacity
        var ink = Ink(base: palette.mainInactive, highlight: palette.mainActive, baseAlpha: 0, highlightAlpha: 0)

        if let discreteOpacity = c.discreteOpacity, !c.subline, !c.lineTimed {
            let opacity = min(1, max(0, discreteOpacity.isFinite ? discreteOpacity : 0))
            if config.usesOpaqueCompositing {
                ink.base = c.background ? palette.backgroundInactive : palette.mainInactive
                ink.highlight = c.background ? palette.backgroundKaraoke : palette.mainActive
                ink.baseAlpha = c.baseVisible ? (c.background ? bgBaseOpacity : 1) : 0
                ink.highlightAlpha = c.highlightVisible ? opacity * (c.background ? bgKaraokeOpacity : 1) : 0
            } else {
                let color = c.background ? palette.backgroundKaraoke : palette.mainActive
                let bgScale = c.background ? bgKaraokeOpacity : 1
                let scaled = opacity * bgScale
                ink.base = color
                ink.highlight = color
                if c.baseVisible {
                    ink.baseAlpha = scaled
                    ink.highlightAlpha = 0
                } else if c.highlightVisible {
                    ink.baseAlpha = 0
                    ink.highlightAlpha = scaled
                }
            }
        } else if config.usesOpaqueCompositing {
            if c.subline {
                ink.base = c.lineTimed ? palette.effectiveLineTimingSecondary : palette.secondary
            } else if c.background {
                ink.base = palette.backgroundInactive
            } else {
                ink.base = c.lineTimed ? palette.effectiveLineTimingInactive : palette.mainInactive
            }
            ink.highlight = c.background ? palette.backgroundKaraoke : palette.mainActive
            ink.baseAlpha = c.baseVisible ? (c.subline ? 1 : c.background ? bgBaseOpacity : 1) : 0
            ink.highlightAlpha = c.highlightVisible && !c.subline ? c.lifetime * (c.background ? bgKaraokeOpacity : 1) : 0
        } else {
            let bgScale = c.background ? bgKaraokeOpacity : 1
            if c.lineTimed && !c.subline {
                ink.base = c.background ? palette.backgroundInactive : palette.effectiveLineTimingInactive
                ink.highlight = c.background ? palette.backgroundKaraoke : palette.mainActive
                ink.baseAlpha = c.baseVisible ? (c.background ? bgBaseOpacity : 1) : 0
                ink.highlightAlpha = c.highlightVisible ? c.lifetime * bgScale : 0
            } else if c.subline {
                if c.lineTimed {
                    ink.base = palette.effectiveLineTimingSecondary
                    ink.highlight = palette.effectiveLineTimingSecondary
                    ink.baseAlpha = c.baseVisible ? bgScale : 0
                } else {
                    let secondaryAlpha = palette.secondary.sanitized.alpha
                    let unified = Curves.clamp(c.darkAlpha * (secondaryAlpha / 0.42) * bgScale)
                    ink.base = palette.secondary.withAlpha(1)
                    ink.highlight = ink.base
                    ink.baseAlpha = c.baseVisible ? unified : 0
                }
                ink.highlightAlpha = 0
            } else {
                let baseAlphaScale = palette.mainInactive.sanitized.alpha / 0.42
                let scaledDark = Curves.clamp(c.darkAlpha * baseAlphaScale * bgScale)
                let highlightFraction = Curves.clamp((c.brightAlpha - c.darkAlpha) / max(0.0001, 1 - c.darkAlpha))
                let scaledBright = Curves.clamp(scaledDark + (bgScale - scaledDark) * highlightFraction)
                ink.base = palette.mainInactive.withAlpha(1)
                ink.highlight = palette.mainActive
                ink.baseAlpha = c.baseVisible ? scaledDark : 0
                ink.highlightAlpha = c.highlightVisible
                    ? max(0, (scaledBright - scaledDark) / max(0.0001, 1 - scaledDark))
                    : 0
            }
        }
        return ink
    }
}

extension GlyphPlacement {
    /// Guards against degenerate fonts produced by malformed documents.
    var fontSizeIsSane: Bool {
        let size = CTFontGetSize(font)
        return size.isFinite && size > 0.5 && size < 400
    }
}

final class WordNode {
    let placement: WordPlacement
    let logicalX: Double
    var x: SpringTrack
    var y: SpringTrack
    private(set) var glyphs: [GlyphNode]

    init(_ placement: WordPlacement, logicalX: Double, previous: WordNode?, now: Double, spring: SpringParameters = .init(), fadeInNewGlyphs: Bool = false) {
        self.placement = placement
        self.logicalX = logicalX
        x = SpringTrack(previous.map { $0.x.value(now) } ?? placement.rect.minX, spring)
        y = SpringTrack(previous.map { $0.y.value(now) } ?? placement.rect.minY, spring)
        x.retarget(placement.rect.minX, at: now)
        y.retarget(placement.rect.minY, at: now)
        glyphs = placement.pieces.enumerated().compactMap { index, piece in
            let old = previous.flatMap { index < $0.glyphs.count && $0.glyphs[index].placement.text == piece.text ? $0.glyphs[index] : nil }
            return GlyphNode(
                piece,
                previous: old.map { CGPoint(x: $0.x.value(now), y: $0.y.value(now)) },
                now: now,
                spring: spring,
                fadeIn: old == nil && fadeInNewGlyphs,
                fadeInNow: now
            )
        }
    }

    func update(_ context: GlyphUpdateContext, riseTime: Double, lineFallMultiplier: Double) {
        x.resolve(context.now)
        y.resolve(context.now)
        let duration = max(1, placement.atom.word.range.resolvedDuration) * emphasisRiseScale(context.cadence)
        let progress = Curves.clamp((riseTime - placement.atom.word.range.start) / duration)
        let float = -Curves.easeOut.value(at: progress) * placement.fontSize
            * 0.05 * (context.background ? 2 : 1) * lineFallMultiplier

        var local = context
        local.logicalX = logicalX
        local.float = float
        let wordOrigin = CGPoint(x: x.value(context.now), y: y.value(context.now))
        for glyph in glyphs {
            glyph.update(local, emphasis: placement.atom.emphasis, origin: wordOrigin)
        }
    }

    /// Hands over the glyphs that `successor` does not continue, so they can
    /// fade out instead of disappearing with this word.
    func detachGlyphs(notContinuedBy successor: WordNode?) -> [GlyphNode] {
        var kept: [GlyphNode] = []
        var detached: [GlyphNode] = []
        for (index, glyph) in glyphs.enumerated() {
            let pieces = successor?.placement.pieces ?? []
            if index < pieces.count && pieces[index].text == glyph.placement.text { kept.append(glyph) } else { detached.append(glyph) }
        }
        glyphs = kept
        return detached
    }
}

/// Fade duration for glyphs that appear or leave when sub-lines are toggled.
let contentToggleFadeDuration = 0.28

final class LineNode {
    private(set) var words: [WordNode] = []
    private(set) var sublines: [GlyphNode] = []
    let layout: LineTextLayout
    let mask: MaskPath
    let fade: Double
    private var highlight = Tween(0)
    private var wasActive = false
    private var brightAlpha = 1.0
    private var darkAlpha = 0.4
    private var hasUpdated = false
    private var previousTime: Double?
    private var cursorSmoother = HighlightSmoother()
    private(set) var renderedCursor = 0.0
    private var highlightExitMedia: Double?
    private let floatEnd: Double

    /// Placement of this line inside its row, resolved each frame by `GroupNode`.
    var presentationAnchor = CGPoint.zero
    var presentationPosition = CGPoint.zero
    var presentationScale = 1.0
    var opacity = 1.0

    init(_ layout: LineTextLayout, config: LyricsConfiguration, previous: LineNode?, now: Double, buildContent: Bool = true, preserveWordMotion: Bool = true) {
        self.layout = layout
        fade = max(0.01, (layout.words.first?.fadeHeight ?? layout.fontSize * 1.2) * config.resolvedWordFadeWidth)
        mask = MaskPath(layout.words, fadeWidth: fade)
        floatEnd = layout.words.lazy.map { $0.atom.word.range.resolvedEnd }.filter { $0.isFinite }.max() ?? .infinity
        if let previous {
            brightAlpha = previous.brightAlpha
            darkAlpha = previous.darkAlpha
            hasUpdated = previous.hasUpdated
            highlight = previous.highlight
            wasActive = previous.wasActive
            previousTime = previous.previousTime
            cursorSmoother = previous.cursorSmoother
            highlightExitMedia = previous.highlightExitMedia
            presentationAnchor = previous.presentationAnchor
            presentationPosition = previous.presentationPosition
            presentationScale = previous.presentationScale
            opacity = previous.opacity
        }
        if buildContent {
            build(config: config, previous: preserveWordMotion ? previous : nil, now: now)
        }
    }

    func ensureContent(config: LyricsConfiguration, now: Double) {
        if words.isEmpty && !layout.words.isEmpty {
            build(config: config, previous: nil, now: now)
        }
    }

    func discardContent() {
        words.removeAll()
        sublines.removeAll()
    }

    var hasContent: Bool { !words.isEmpty || !sublines.isEmpty }

    private func build(config: LyricsConfiguration, previous: LineNode?, now: Double) {
        var logical = 0.0
        let spring = previous == nil ? SpringParameters() : config.motion.resizeSpring
        let fadeIn = previous != nil
        words = layout.words.map { word in
            defer { logical += word.width }
            return WordNode(
                word,
                logicalX: logical,
                previous: previous?.words.first { $0.placement.atom.word.sourceID == word.atom.word.sourceID && word.atom.word.sourceID != nil },
                now: now,
                spring: spring,
                fadeInNewGlyphs: fadeIn
            )
        }
        sublines = layout.sublines.compactMap { piece in
            let old = previous?.sublines.first { $0.placement.text == piece.text }
            return GlyphNode(
                piece,
                previous: old.map { CGPoint(x: $0.x.value(now), y: $0.y.value(now)) },
                now: now,
                spring: spring,
                fadeIn: fadeIn && old == nil,
                fadeInNow: now
            )
        }
    }

    /// Detaches the glyphs of this outgoing line that `successor` does not continue.
    func detachOrphans(continuedBy successor: LineNode?) -> [GlyphNode] {
        var orphans: [GlyphNode] = []
        for word in words {
            let next = successor?.words.first { $0.placement.atom.word.sourceID == word.placement.atom.word.sourceID && word.placement.atom.word.sourceID != nil }
            orphans += word.detachGlyphs(notContinuedBy: next)
        }
        let continuedSublines = Set(successor?.sublines.map(\.placement.text) ?? [])
        orphans += sublines.filter { !continuedSublines.contains($0.placement.text) }
        sublines.removeAll { !continuedSublines.contains($0.placement.text) }
        return orphans
    }

    func update(
        now: Double,
        media: Double,
        sweepTime: Double? = nil,
        floatTime: Double,
        cadence: Double = 1,
        active: Bool,
        alpha: Double,
        background: Bool,
        config: LyricsConfiguration,
        palette: LyricsPalette? = nil,
        reduceMotion: Bool = false,
        playing: Bool = true,
        seek: Bool = false,
        highlightHold: Bool = false,
        preserveHighlight: Bool = false,
        presentationExitTime: Double? = nil,
        glowEnabled: Bool? = nil
    ) {
        let palette = palette ?? config.appearance.palette ?? .dark
        let sweepMedia = sweepTime ?? (media + config.effectiveSweepAdvance)
        let keepHighlight = active || preserveHighlight
        let exitFadeDuration = config.resolvedExitFade
        if seek {
            highlight.snap(keepHighlight ? 1 : 0)
            wasActive = keepHighlight
            highlightExitMedia = nil
            brightAlpha = keepHighlight ? 1 : 0.26 + 0.14 * alpha
            darkAlpha = 0.26 + 0.14 * alpha
            hasUpdated = true
            cursorSmoother.reset(mask.position(at: sweepMedia))
        } else if keepHighlight != wasActive {
            highlightExitMedia = keepHighlight ? nil : media
            highlight.set(
                keepHighlight ? 1 : 0,
                at: keepHighlight ? now : (presentationExitTime ?? now),
                duration: keepHighlight ? 0.2 : exitFadeDuration,
                delay: keepHighlight ? 0 : config.resolvedExitFadeDelay
            )
            if keepHighlight && config.effects.forcesLineTiming { highlight.start += 0.05 }
            wasActive = keepHighlight
        }
        let highlightLifetime = preserveHighlight ? 1 : highlight.value(now)
        let visualActive = keepHighlight || highlightHold
        let isLineTimed = !layout.isDynamic || config.effects.forcesLineTiming
        let animateGradient = visualActive || highlightLifetime > 0.001
        let smooth = !isLineTimed && config.effects.highlightMode == .smooth
        let discrete = config.usesDiscreteHighlight && !isLineTimed
        let renderPass = config.effectiveRenderPass
        let highlightOnly = renderPass == .highlight
        let baseOnly = renderPass == .base
        // A departing line keeps its full glyph motion after the ink fades.
        let motionLifetime: Double? = highlightExitMedia == nil ? nil : 1
        let riseTime = isLineTimed ? -1e9 : min(floatTime, floatEnd)
        let lineFallMultiplier = lyricLineFallMultiplier(time: floatTime, lineEnd: floatEnd, cadence: cadence)
        let hasHighlightLifetime = visualActive || highlightLifetime > 0.001
        let baseVisible = !highlightOnly
        let highlightVisible = !baseOnly && (!highlightOnly || hasHighlightLifetime)
        let glowVisible = renderPass != .base && (glowEnabled ?? config.effectiveGlowEnabled)
        let firstUpdate = !hasUpdated || previousTime == nil
        let delta = max(0, now - (previousTime ?? now))
        previousTime = now
        let targetDark = 0.26 + 0.14 * alpha
        let targetBright = active || preserveHighlight ? 1 : targetDark + (1 - targetDark) * highlightLifetime
        hasUpdated = true
        if firstUpdate {
            darkAlpha = targetDark
            brightAlpha = targetBright
        } else {
            brightAlpha = active || preserveHighlight
                ? brightAlpha + (targetBright - brightAlpha) * (1 - exp(-50 * delta))
                : targetBright
            darkAlpha += (targetDark - darkAlpha) * (1 - exp(-(targetDark > darkAlpha ? 50 : 14) * delta))
        }
        let bright = smooth ? (active || preserveHighlight ? brightAlpha : darkAlpha + (1 - darkAlpha) * highlightLifetime) : ((background ? 0.4 : 0.28) + (background ? 0.6 : 0.72) * highlightLifetime)
        let dark = smooth ? darkAlpha : bright
        let target = playing && visualActive
            ? mask.anticipatedPosition(at: sweepMedia, amount: config.resolvedHighlightAnticipation)
            : mask.position(at: sweepMedia)
        let maskCursor = isLineTimed
            ? 1e9
            : (smooth
                ? cursorSmoother.sample(target: target, now: now, playing: playing && visualActive, reset: seek, fadeWidth: fade)
                : mask.position(at: media))
        renderedCursor = maskCursor

        for word in words {
            var wordDark = dark
            var wordBright = bright
            let wordLifetime = highlightLifetime
            var discreteOpacity: Double?
            if discrete {
                let range = word.placement.atom.word.range
                let duration = max(0.3, min(2, range.resolvedDuration))
                let litMedia = keepHighlight ? media : min(media, highlightExitMedia ?? media)
                let progress = layout.isDynamic
                    ? Curves.sampled((litMedia - range.start) / duration, count: 18) { log1p($0 * 2.2) / log1p(2.2) }
                    : 1
                let lit = preserveHighlight ? 1 : progress
                let litAmount = lit * highlightLifetime
                let inactive = background ? 0.4 : 0.28
                discreteOpacity = config.usesOpaqueCompositing ? litAmount : inactive + (1 - inactive) * litAmount
                wordDark = discreteOpacity ?? inactive
                wordBright = wordDark
            }
            let wordCursor = (discrete || isLineTimed) ? 1e9 : maskCursor
            let context = GlyphUpdateContext(
                now: now,
                media: media,
                floatTime: isLineTimed ? -1e9 : floatTime,
                cadence: cadence,
                logicalX: 0,
                cursor: wordCursor,
                fade: fade,
                darkAlpha: wordDark,
                brightAlpha: wordBright,
                config: config,
                palette: palette,
                reduceMotion: reduceMotion,
                float: 0,
                background: background,
                lifetime: wordLifetime,
                motionLifetime: motionLifetime,
                baseVisible: baseVisible,
                highlightVisible: highlightVisible,
                glowVisible: glowVisible,
                lineTimed: isLineTimed,
                discreteOpacity: discreteOpacity,
                animateGradient: animateGradient
            )
            word.update(context, riseTime: riseTime, lineFallMultiplier: lineFallMultiplier)
        }
        for subline in sublines {
            var context = GlyphUpdateContext(
                now: now,
                media: media,
                floatTime: floatTime,
                logicalX: 0,
                cursor: 1e9,
                fade: 1,
                darkAlpha: dark,
                brightAlpha: bright,
                config: config,
                palette: palette,
                reduceMotion: reduceMotion,
                float: 0,
                background: background,
                subline: true,
                lifetime: highlightLifetime,
                baseVisible: baseVisible,
                highlightVisible: highlightVisible,
                glowVisible: false,
                lineTimed: isLineTimed,
                animateGradient: false
            )
            context.float = 0
            subline.update(context, emphasis: nil)
        }
    }
}

final class GroupNode {
    var main: LineNode
    var background: LineNode?
    var layout: GroupTextLayout
    var y: SpringTrack
    var scale = SpringTrack(0.98, .scale)
    /// Focus brightness factor. Independent of `scale` so the shrink switch
    /// never changes how dim the inactive rows are.
    var focus = SpringTrack(1, .scale)
    var reveal = Tween(0, curve: .easeInOut)
    private var backingFade = Tween(0, curve: .easeInOut)

    func updateBacking(expanded: Bool, at time: Double, duration: Double, animated: Bool) {
        guard layout.background != nil else { return }
        let target = expanded ? 1.0 : 0.0
        if animated {
            // Let the ink fade ahead of the slower collapse, including on reversal.
            reveal.set(target, at: time, duration: duration * (expanded ? 1.1 : 0.85))
            backingFade.set(target, at: time, duration: duration * (expanded ? 1.1 : 0.60))
        } else {
            reveal.snap(target)
            backingFade.snap(target)
        }
        let alpha = backingFade.value(time)
        backgroundOpacity = alpha * alpha
    }

    /// Absolute host time through which the current entry delay is owned by the
    /// entry animation. It is not recomputed from moving lyric targets.
    var entryDelayUntil = 0.0
    var cascadeStart = 0.0
    var opacity = Tween(1)
    var blur = Tween(0)
    var alpha = 0.0
    var active = false
    var presentationActive = false
    var presentationExitTime: Double?
    var exitTime: Double?
    var exitMedia = 0.0
    var lastMedia = 0.0
    var isReflowing = false
    var reflowTarget: Double?
    var isHovered = false
    var isVisible = true
    let index: Int

    /// The column, scaled line and interlude marker share one pivot during a live alignment change.
    private(set) var horizontalAnchor: SpringTrack

    /// Per-frame presentation resolved by `LyricsView`.
    var presentationPosition = CGPoint.zero
    var presentationOpacity = 1.0
    var presentationBounds = CGRect.zero
    var hoverPill: CGRect?
    var pillFade = LyricsPillFade()
    var hoverOpacity = 0.0
    var backgroundPosition = CGPoint.zero
    var backgroundOpacity = 0.0
    var blurRadius = 0.0

    /// Glyphs that lost their counterpart during a content toggle.
    private(set) var fadingVisuals: [(node: GlyphNode, visual: GlyphVisual, start: Double)] = []

    init(index: Int, layout: GroupTextLayout, initialY: Double, config: LyricsConfiguration, now: Double) {
        self.index = index
        self.layout = layout
        horizontalAnchor = SpringTrack(layout.main.horizontalAlignment.unitAnchor, config.motion.resizeSpring)
        y = SpringTrack(initialY, .position)
        main = LineNode(layout.main, config: config, previous: nil, now: now, buildContent: false)
        background = layout.background.map { LineNode($0, config: config, previous: nil, now: now, buildContent: false) }
    }

    /// Position, scale and focus brightness share one launch and solver.
    /// Independent targets keep brightness working when scaling is disabled.
    func setMotion(y target: Double, scale size: Double, focused: Bool, at time: Double,
                   delay: Double, spring: SpringParameters, preserveVelocity: Bool, animated: Bool) {
        let brightness = focused ? 1.0 : 0.0
        if animated {
            y.retarget(target, at: time, delay: delay, parameters: spring, preserveVelocity: preserveVelocity)
            scale.retarget(size, at: time, delay: delay, parameters: spring, preserveVelocity: preserveVelocity)
            focus.retarget(brightness, at: time, delay: delay, parameters: spring, preserveVelocity: preserveVelocity)
        } else {
            y.snap(target, at: time)
            scale.snap(size, at: time)
            focus.snap(brightness, at: time)
        }
    }

    func freezeMotion(at time: Double) {
        y.snap(y.value(time), at: time)
        scale.snap(scale.value(time), at: time)
        focus.snap(focus.value(time), at: time)
    }

    func teardown() {
        main.discardContent()
        background?.discardContent()
        fadingVisuals.removeAll()
    }

    /// Re-parents outgoing glyphs so they can fade instead of vanishing.
    func adoptOrphans(_ glyphs: [GlyphNode], now: Double) {
        guard !glyphs.isEmpty else { return }
        for glyph in glyphs {
            guard let visual = glyph.visual else { continue }
            fadingVisuals.append((glyph, visual, now))
        }
    }

    func pruneFading(now: Double) {
        guard !fadingVisuals.isEmpty else { return }
        fadingVisuals.removeAll { now - $0.start >= contentToggleFadeDuration }
    }

    func reflow(_ layout: GroupTextLayout, config: LyricsConfiguration, now: Double, preserveWordMotion: Bool = false) {
        let oldMain = main
        let oldBackground = background
        let anchor = layout.main.horizontalAlignment.unitAnchor
        if preserveWordMotion && oldMain.hasContent {
            horizontalAnchor.retarget(anchor, at: now, parameters: config.motion.resizeSpring)
        } else {
            horizontalAnchor.snap(anchor, at: now)
        }
        main = LineNode(layout.main, config: config, previous: oldMain, now: now, buildContent: !oldMain.words.isEmpty, preserveWordMotion: preserveWordMotion)
        background = layout.background.map {
            LineNode($0, config: config, previous: oldBackground, now: now, buildContent: !(oldBackground?.words.isEmpty ?? true), preserveWordMotion: preserveWordMotion)
        }
        if preserveWordMotion {
            adoptOrphans(oldMain.detachOrphans(continuedBy: main), now: now)
            if let oldBackground {
                adoptOrphans(oldBackground.detachOrphans(continuedBy: background), now: now)
            }
        }
        oldMain.discardContent()
        oldBackground?.discardContent()
        self.layout = layout
        isReflowing = true
        reflowTarget = nil
    }

    func settled(_ time: Double) -> Bool {
        // The normalized pivot can travel hundreds of points. Do not let a paused
        // display link settle when the pivot is “close” in units but visibly off.
        let dx = abs(horizontalAnchor.value(time) - horizontalAnchor.target) * layout.main.width
        let vx = abs(horizontalAnchor.velocity(time)) * layout.main.width
        return dx < 0.1 && vx < 0.1 && y.settled(time) && scale.settled(time)
            && focus.settled(time) && opacity.settled(time) && blur.settled(time) && !pillFade.animating
    }
}
