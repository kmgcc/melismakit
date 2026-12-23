import CoreGraphics
import CoreText
import Foundation

/// One instanced glyph quad. Mirrors `GlyphInstance` in `LyricsMetal.metal`.
struct GlyphInstance: Equatable {
    var dest: SIMD4<Float>
    var uv: SIMD4<Float>
    var base: SIMD4<Float>
    var active: SIMD4<Float>
    var sweep: SIMD4<Float>
    var params: SIMD4<Float>

    init(dest: CGRect, uv: SIMD4<Float>, base: SIMD4<Float>, active: SIMD4<Float>, sweep: SIMD4<Float>, mode: GlyphRenderMode, page: Int) {
        self.dest = SIMD4<Float>(Float(dest.minX), Float(dest.minY), Float(dest.width), Float(dest.height))
        self.uv = uv
        self.base = base
        self.active = active
        self.sweep = sweep
        self.params = SIMD4<Float>(mode.rawValue, Float(page), 0, 0)
    }
}

/// Analytic rounded-rect / circle draw (hover pill, interlude dots).
struct ShapeDraw {
    var rect: CGRect
    var color: SIMD4<Float>
    var cornerRadius: Float
    var isCircle: Bool
    var opacity: Float
}

/// One blurred row: its glyph instances are blurred on their own before they
/// are composited over the canvas.
struct BlurRow {
    var rect: CGRect
    var blurRadius: Double
    var opacity: Float
    var additive: Bool
    /// Slice of `LyricsRenderSnapshot.blurGlyphs` owned by this row.
    var glyphRange: Range<Int>
}

/// Immutable, fully resolved frame handed from the main thread to the renderer.
///
/// The main thread owns every spring, palette and layout decision; the render
/// queue only uploaded buffers, blits and encodes passes.
struct LyricsRenderSnapshot {
    var atlasGeneration: UInt64?
    var hasPendingGlyphs = false
    var cacheBlur = true
    var edgeFade: SIMD2<Float> = .zero
    var size: CGSize
    /// In stage points, fixed even while the outro translates the ink.
    var lyricsClip: CGRect?

    mutating func placeLyrics(at origin: CGPoint, in canvas: CGSize) {
        lyricsClip = CGRect(origin: origin, size: size)
        contentOffset.x += origin.x
        contentOffset.y += origin.y
        size = canvas
    }

    /// Host clock for the frame; composite hosts drive time-based content with it.
    var hostTime: Double = 0
    /// Device pixels per point.
    var drawableScale: CGFloat
    var pixelSize: CGSize {
        CGSize(
            width: max(1, (size.width * drawableScale).rounded()),
            height: max(1, (size.height * drawableScale).rounded())
        )
    }
    /// Region of the full pixel grid the drawable covers; `nil` covers it all.
    /// Scene geometry stays in full-view points either way.
    var visiblePixels: PixelRect?
    var drawableSize: CGSize { visiblePixels?.size ?? pixelSize }
    /// Whole-scene offset in points (used by the outro exit travel).
    var contentOffset: CGPoint
    var contentOpacity: Float
    /// Linear premultiplied clear colour, or `nil` for a transparent canvas.
    var backdrop: SIMD4<Float>?

    var glyphs: [GlyphInstance]
    var additiveGlyphs: [GlyphInstance]
    var glowGlyphs: [GlyphInstance]
    var blurGlyphs: [GlyphInstance]
    var footerGlyphs: [GlyphInstance]
    var blurRows: [BlurRow]
    /// Hover/press pills, drawn behind the rows.
    var pills: [ShapeDraw]
    /// Interlude dots, drawn above the rows.
    var overlays: [ShapeDraw]

    var glowColor: SIMD4<Float>
    var glowSourceRadius: Double = LyricsConfiguration.Effects().glowSourceRadius
    var glowReach: Double = LyricsConfiguration.Effects().glowReach
    var glowTransition: Double = LyricsConfiguration.Effects().glowTransition
    var glowFalloff: Double = LyricsConfiguration.Effects().glowFalloff
    var glowExposure: Float = Float(LyricsConfiguration.Effects().glowExposure)
    /// Surface-level blend mode applied when the canvas already holds a
    /// backdrop (the composite stage). `normal` on transparent surfaces.
    var surfaceBlend: LyricsBlendMode = .normal

    /// Milliseconds spent on the main thread building this snapshot.
    var mainThreadMilliseconds: Double = 0
    var glyphCount: Int { glyphs.count + additiveGlyphs.count + blurGlyphs.count }
}

/// What the view knows about the scene for one frame.
struct LyricsSceneDescription {
    var cacheBlur = true
    var edgeFade: SIMD2<Float> = .zero
    var size: CGSize
    var drawableScale: CGFloat
    var contentOffset: CGPoint
    var contentOpacity: Double
    var backdrop: LyricsColor?
    /// Backing scale × lyrics render scale; also the glyph rasterisation scale.
    var glyphScale: Double
    var footer: FooterDescription?
    var dots: [ShapeDraw]
    var glowColor: LyricsColor
    var glowSourceRadius: Double = LyricsConfiguration.Effects().glowSourceRadius
    var glowReach: Double = LyricsConfiguration.Effects().glowReach
    var glowTransition: Double = LyricsConfiguration.Effects().glowTransition
    var glowFalloff: Double = LyricsConfiguration.Effects().glowFalloff
    var glowExposure: Float = Float(LyricsConfiguration.Effects().glowExposure)
    /// Host time used for content-toggle fades of detached glyphs.
    var hostTime: Double
    /// Corner radius of the hover/press pill in points.
    var hoverCornerRadius: Float
    /// Whether the row surface composites additively (`plusLighter`).
    var additiveSurfaceBlend: Bool
    /// Surface-level blend mode used by composite canvases.
    var surfaceBlend: LyricsBlendMode = .normal

    struct FooterDescription {
        var placement: GlyphPlacement
        var frame: CGRect
        var color: LyricsColor
    }
}

/// Resolves the scene graph into GPU instances.
///
/// Rows are emitted in document order. Rows with a live blur radius are routed
/// to the blur pass instead of the sharp pass: the row's own glyphs are drawn
/// into an offscreen texture, filtered there, and the row rect becomes the
/// composite quad that samples the result.
enum LyricsSceneComposer {
    static func snapshot(
        groups: [GroupNode],
        description: LyricsSceneDescription,
        atlas: GlyphAtlas?
    ) -> LyricsRenderSnapshot {
        let started = CFAbsoluteTimeGetCurrent()
        var snapshot = LyricsRenderSnapshot(
            atlasGeneration: atlas?.generation,
            cacheBlur: description.cacheBlur,
            edgeFade: description.edgeFade,
            size: description.size,
            hostTime: description.hostTime,
            drawableScale: description.drawableScale,
            contentOffset: description.contentOffset,
            contentOpacity: Float(Curves.clamp(description.contentOpacity)),
            backdrop: description.backdrop.map { LyricsColorMath.premultiplied($0) },
            glyphs: [],
            additiveGlyphs: [],
            glowGlyphs: [],
            blurGlyphs: [],
            footerGlyphs: [],
            blurRows: [],
            pills: [],
            overlays: [],
            glowColor: LyricsColorMath.linear(description.glowColor),
            glowSourceRadius: description.glowSourceRadius,
            glowReach: description.glowReach,
            glowTransition: description.glowTransition,
            glowFalloff: description.glowFalloff,
            glowExposure: description.glowExposure,
            surfaceBlend: description.surfaceBlend
        )
        snapshot.glyphs.reserveCapacity(320)
        snapshot.blurGlyphs.reserveCapacity(160)
        snapshot.blurRows.reserveCapacity(12)

        let additive = description.additiveSurfaceBlend

        for group in groups where group.isVisible {
            guard group.presentationOpacity > 0.001 else { continue }
            let isBlurred = group.blurRadius > 0.01
            let rowAlpha = isBlurred ? 1.0 : group.presentationOpacity

            if let pill = group.hoverPill, group.hoverOpacity > 0.001 {
                snapshot.pills.append(ShapeDraw(
                    rect: pill.offsetBy(dx: 0, dy: group.presentationPosition.y),
                    color: SIMD4<Float>(1, 1, 1, 1),
                    cornerRadius: description.hoverCornerRadius,
                    isCircle: false,
                    opacity: Float(Curves.clamp(group.hoverOpacity)) * Float(description.contentOpacity)
                ))
            }

            let blurStart = snapshot.blurGlyphs.count
            if let background = group.background {
                appendLine(
                    background,
                    group: group,
                    rowAlpha: rowAlpha * group.backgroundOpacity,
                    lineOrigin: group.backgroundPosition,
                    atlas: atlas,
                    description: description,
                    additive: additive,
                    into: &snapshot
                )
            }
            appendLine(
                group.main,
                group: group,
                rowAlpha: rowAlpha,
                lineOrigin: CGPoint(x: 0, y: 0),
                atlas: atlas,
                description: description,
                additive: additive,
                into: &snapshot
            )

            // A glyph that lost its line keeps drawing where the line drew it,
            // so the sub-line does not jump sideways while it fades out.
            let mainLine = group.main
            let orphanTransform = LineTransform(
                anchor: CGPoint(
                    x: mainLine.presentationAnchor.x * mainLine.layout.width,
                    y: mainLine.presentationAnchor.y * mainLine.layout.height
                ),
                position: mainLine.presentationPosition,
                scale: mainLine.presentationScale
            )
            for orphan in group.fadingVisuals {
                guard let atlas else { continue }
                let progress = Curves.clamp((description.hostTime - orphan.start) / contentToggleFadeDuration)
                let fade = 1 - Curves.ease.value(at: progress)
                guard fade > 0.001 else { continue }
                appendGlyph(
                    orphan.visual,
                    node: orphan.node,
                    alphaScale: rowAlpha * fade,
                    transform: orphanTransform,
                    groupY: group.presentationPosition.y,
                    blush: isBlurred,
                    atlas: atlas,
                    description: description,
                    additive: additive,
                    into: &snapshot
                )
            }

            if isBlurred {
                // The halo reaches past the line box; clipping the composite to
                // the text bounds cut a hard rectangle out of every blurred row.
                let pad = CGFloat(min(240, max(6, group.blurRadius * 3 + 8)))
                let bounds = CGRect(origin: .zero, size: description.size)
                let rect = CGRect(
                    x: group.presentationBounds.minX,
                    y: group.presentationPosition.y,
                    width: group.presentationBounds.width,
                    height: group.presentationBounds.height
                )
                .insetBy(dx: -pad, dy: -pad)
                .intersection(bounds)
                guard rect.minX.isFinite, rect.minY.isFinite, rect.width.isFinite, rect.height.isFinite,
                      rect.width > 0, rect.height > 0
                else { continue }
                snapshot.blurRows.append(BlurRow(
                    rect: rect,
                    blurRadius: group.blurRadius,
                    opacity: Float(Curves.clamp(group.presentationOpacity)),
                    additive: additive,
                    glyphRange: blurStart..<snapshot.blurGlyphs.count
                ))
            }

        }

        if let footer = description.footer {
            appendFooter(footer, atlas: atlas, into: &snapshot)
        }
        snapshot.overlays.append(contentsOf: description.dots)
        snapshot.mainThreadMilliseconds = (CFAbsoluteTimeGetCurrent() - started) * 1000
        return snapshot
    }

    // MARK: - Lines

    private struct LineTransform {
        var anchor: CGPoint
        var position: CGPoint
        var scale: Double
    }

    private static func appendLine(
        _ line: LineNode,
        group: GroupNode,
        rowAlpha: Double,
        lineOrigin: CGPoint,
        atlas: GlyphAtlas?,
        description: LyricsSceneDescription,
        additive: Bool,
        into snapshot: inout LyricsRenderSnapshot
    ) {
        guard rowAlpha > 0.001 else { return }
        let transform = LineTransform(
            // `presentationAnchor` is normalised; convert it into line points.
            anchor: CGPoint(
                x: line.presentationAnchor.x * line.layout.width,
                y: line.presentationAnchor.y * line.layout.height
            ),
            position: CGPoint(
                x: lineOrigin.x + line.presentationPosition.x,
                y: lineOrigin.y + line.presentationPosition.y
            ),
            scale: line.presentationScale
        )
        let alphaScale = rowAlpha * line.opacity
        let blush = group.blurRadius > 0.01

        do {
            for word in line.words {
                for glyph in word.glyphs {
                    guard let visual = glyph.visual else { continue }
                    appendGlyph(
                        visual,
                        node: glyph,
                        alphaScale: alphaScale,
                        transform: transform,
                        groupY: group.presentationPosition.y,
                        blush: blush,
                        atlas: atlas,
                        description: description,
                        additive: additive,
                        into: &snapshot
                    )
                    if visual.glowOpacity > 0.0001 {
                        if !blush, let atlas, let slot = resolveSlot(glyph, atlas: atlas, scale: description.glyphScale) {
                            var emitter = instance(
                                for: visual,
                                uv: slot.uv,
                                page: slot.page,
                                alphaScale: rowAlpha,
                                transform: transform,
                                groupY: group.presentationPosition.y,
                                mode: .active,
                                colorOverride: visual.glowColor,
                                opacityOverride: visual.glowOpacity
                            )
                            // Emission has one coverage term. Compositing the same tint as
                            // both base and active ink would make emitter strength nonlinear.
                            emitter.sweep.z = 0
                            snapshot.glowGlyphs.append(emitter)
                        }
                    }
                }
            }
            for glyph in line.sublines {
                guard let visual = glyph.visual else { continue }
                appendGlyph(
                    visual,
                    node: glyph,
                    alphaScale: alphaScale,
                    transform: transform,
                    groupY: group.presentationPosition.y,
                    blush: blush,
                    atlas: atlas,
                    description: description,
                    additive: additive,
                    into: &snapshot
                )
            }
        }
    }

    private static func appendGlyph(
        _ visual: GlyphVisual,
        node: GlyphNode,
        alphaScale: Double,
        transform: LineTransform,
        groupY: Double,
        blush: Bool,
        atlas: GlyphAtlas?,
        description: LyricsSceneDescription,
        additive: Bool,
        into snapshot: inout LyricsRenderSnapshot
    ) {
        guard let atlas else { return }
        guard let slot = resolveSlot(node, atlas: atlas, scale: description.glyphScale,
                                     hasPendingGlyphs: &snapshot.hasPendingGlyphs) else { return }
        let instance = instance(
            for: visual,
            uv: slot.uv,
            page: slot.page,
            alphaScale: alphaScale * visual.appearance,
            transform: transform,
            groupY: groupY,
            mode: visual.mode,
            colorOverride: nil,
            opacityOverride: nil
        )
        if blush {
            snapshot.blurGlyphs.append(instance)
        } else if additive {
            snapshot.additiveGlyphs.append(instance)
        } else {
            snapshot.glyphs.append(instance)
        }
    }

    /// Returns the node's cached atlas slot, reserving one when the glyph is new
    /// or the rasterisation scale changed.
    static func resolveSlot(_ node: GlyphNode, atlas: GlyphAtlas, scale: Double) -> GlyphAtlas.Slot? {
        var pending = false
        return resolveSlot(node, atlas: atlas, scale: scale, hasPendingGlyphs: &pending)
    }

    private static func resolveSlot(_ node: GlyphNode, atlas: GlyphAtlas, scale: Double,
                                    hasPendingGlyphs: inout Bool) -> GlyphAtlas.Slot? {
        if let slot = node.atlasSlot, node.atlasScale == scale, slot.generation == atlas.generation { return slot }
        guard let slot = atlas.reserve(node.placement, scale: scale, hasPendingGlyphs: &hasPendingGlyphs) else { return nil }
        node.atlasSlot = slot
        node.atlasScale = scale
        return slot
    }

    private static func instance(
        for visual: GlyphVisual,
        uv: SIMD4<Float>,
        page: Int,
        alphaScale: Double,
        transform: LineTransform,
        groupY: Double,
        mode: GlyphRenderMode,
        colorOverride: LyricsColor?,
        opacityOverride: Double?
    ) -> GlyphInstance {
        // The mask box is placed by its line: canvas = position + (p - anchor) * scale.
        let originX = transform.position.x + (visual.frame.minX - transform.anchor.x) * transform.scale
        let originY = groupY + transform.position.y + (visual.frame.minY - transform.anchor.y) * transform.scale
        let width = visual.frame.width * transform.scale
        let height = visual.frame.height * transform.scale
        let dest = CGRect(x: originX, y: originY, width: width, height: height)

        let baseColor = colorOverride ?? visual.baseColor
        let activeColor = colorOverride ?? visual.activeColor
        let baseAlpha = opacityOverride.map { $0 * alphaScale } ?? visual.baseAlpha * alphaScale
        let activeAlpha = opacityOverride.map { $0 * alphaScale } ?? visual.activeAlpha * alphaScale
        let boundary = visual.sweepBoundary * transform.scale
        let feather = max(0.0005, visual.sweepFeather * transform.scale)

        return GlyphInstance(
            dest: dest,
            uv: uv,
            base: LyricsColorMath.straight(baseColor),
            active: LyricsColorMath.straight(activeColor),
            sweep: SIMD4<Float>(
                Float(boundary),
                Float(feather),
                Float(Curves.clamp(baseAlpha)),
                Float(Curves.clamp(activeAlpha))
            ),
            mode: mode,
            page: page
        )
    }

    // MARK: - Footer

    private static func appendFooter(
        _ footer: LyricsSceneDescription.FooterDescription,
        atlas: GlyphAtlas?,
        into snapshot: inout LyricsRenderSnapshot
    ) {
        guard let atlas, let slot = atlas.reserve(footer.placement, scale: snapshot.drawableScale) else { return }
        let padding = max(2, CTFontGetSize(footer.placement.font) * 0.12)
        let width = footer.placement.width + padding * 2
        let font = footer.placement.font
        let height = max(CTFontGetSize(font) * 1.2, CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)) + padding * 2
        // `frame` describes where the footer string's ink box starts.
        let dest = CGRect(
            x: footer.frame.minX - padding,
            y: footer.frame.minY - padding,
            width: width,
            height: height
        )
        snapshot.footerGlyphs.append(GlyphInstance(
            dest: dest,
            uv: slot.uv,
            base: LyricsColorMath.straight(footer.color),
            active: LyricsColorMath.straight(footer.color),
            sweep: SIMD4<Float>(0, 1, 1, 0),
            mode: .base,
            page: slot.page
        ))
    }
}

/// Palette colour → linear extended-sRGB conversion.
///
/// Metal render targets are linear; palette colours arrive gamma encoded in the
/// space the host authored (sRGB or Display P3). Converting here keeps glyph
/// edges, translucent rows and `plusLighter` accumulation at the same luminance
/// the CoreAnimation renderer produced.
enum LyricsColorMath {
    static func linear(_ color: LyricsColor) -> SIMD4<Float> {
        var r = color.red
        var g = color.green
        var b = color.blue
        if color.usesDisplayP3 {
            // Linear Display P3 → linear sRGB (D65).
            let pr = r, pg = g, pb = b
            r = 1.2249401 * pr - 0.2249404 * pg
            g = -0.0420569 * pr + 1.0420571 * pg
            b = -0.0196376 * pr - 0.0786361 * pg + 1.0982735 * pb
        }
        return SIMD4<Float>(transfer(r), transfer(g), transfer(b), Float(Curves.clamp(color.alpha)))
    }

    /// Straight (un-premultiplied) linear colour.
    static func straight(_ color: LyricsColor) -> SIMD4<Float> {
        var result = linear(color)
        result.w = Float(Curves.clamp(color.alpha))
        return result
    }

    /// Linear premultiplied colour (used for clear colours and additive output).
    static func premultiplied(_ color: LyricsColor) -> SIMD4<Float> {
        let linear = linear(color)
        let alpha = linear.w
        return SIMD4<Float>(linear.x * alpha, linear.y * alpha, linear.z * alpha, alpha)
    }

    private static func transfer(_ value: Double) -> Float {
        let clamped = min(1, max(0, value))
        let result = clamped <= 0.04045
            ? clamped / 12.92
            : pow((clamped + 0.055) / 1.055, 2.4)
        return Float(result)
    }
}

