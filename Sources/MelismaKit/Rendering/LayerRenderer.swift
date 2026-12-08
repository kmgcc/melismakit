// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

#if os(macOS)
import AppKit
import CoreImage
#elseif os(iOS)
import UIKit
import Accelerate
#endif
import CoreText
import QuartzCore

/// Linear interpolation in the same color space supplied by the host. The
/// interlude marker uses this instead of opacity to express its per-dot walk,
/// keeping inactive and active dots on the exact main-lyric palette.
func interpolateLyricsColor(_ from: LyricsColor, _ to: LyricsColor, _ amount: Double) -> LyricsColor {
    from.blended(toward: to, amount: Curves.clamp(amount))
}

/// Bounded, shared glyph bitmap cache. Text is shaped only on layout/cache misses.
final class GlyphCache {
    struct Entry { let image: CGImage; let size: CGSize; let padding: Double; let bytes: Int; var stamp: UInt64 }
    private var entries: [String:Entry] = [:]
    private var stamp: UInt64 = 0
    private(set) var bytes = 0
    private(set) var misses = 0
    var budget = 6*1024*1024 {
        didSet {
            pruneToBudget()
        }
    }
    func hasGlyph(_ placement: GlyphPlacement, scale: Double) -> Bool {
        let font = placement.font, size = CTFontGetSize(font)
        let key = "\(CTFontCopyPostScriptName(font))|\(size)|\(scale)|\(placement.text)"
        return entries[key] != nil
    }
    func glyph(_ placement: GlyphPlacement, scale: Double) -> Entry? {
        let font = placement.font, size = CTFontGetSize(font)
        let key = "\(CTFontCopyPostScriptName(font))|\(size)|\(scale)|\(placement.text)"
        stamp &+= 1
        if var entry = entries[key] { entry.stamp = stamp; entries[key] = entry; return entry }
        let pad = max(3,size*0.45), height = max(size*1.2,CTFontGetAscent(font)+CTFontGetDescent(font)+CTFontGetLeading(font))
        let logical = CGSize(width:ceil(placement.width+pad*2),height:ceil(height+pad*2))
        let w = max(1,Int(ceil(logical.width*scale))), h = max(1,Int(ceil(logical.height*scale)))
        guard w<32768, h<32768, let context = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x:scale,y:scale)
        context.setFillColor(PlatformColor.white())
        context.textPosition = CGPoint(x:pad,y:logical.height-pad-CTFontGetAscent(font))
        CTLineDraw(TextLayoutEngine.shape(placement.text,font:font),context)
        guard let image = context.makeImage() else { return nil }
        let entry = Entry(image:image,size:logical,padding:pad,bytes:w*h*4,stamp:stamp)
        while bytes+entry.bytes>budget, let oldest = entries.min(by:{$0.value.stamp<$1.value.stamp}) {
            bytes -= oldest.value.bytes; entries.removeValue(forKey:oldest.key)
        }
        if entry.bytes<=budget { entries[key] = entry; bytes += entry.bytes }
        misses += 1; return entry
    }
    func removeAll() { entries.removeAll(keepingCapacity: false); bytes = 0 }
    func prune(targetBytes: Int) {
        while bytes > targetBytes, let oldest = entries.min(by: { $0.value.stamp < $1.value.stamp }) {
            bytes -= oldest.value.bytes
            entries.removeValue(forKey: oldest.key)
        }
    }
    private func pruneToBudget() {
        prune(targetBytes: budget)
    }
}

/// Premultiplied ink composition, independent of the surface backdrop.
func compositeInk(base: LyricsColor, highlight: LyricsColor, baseAlpha: Double, highlightAlpha: Double, mode: LyricsBlendMode) -> LyricsColor {
    let da = Curves.clamp(baseAlpha*base.alpha), sa = Curves.clamp(highlightAlpha*highlight.alpha)
    let alpha = mode == .plusLighter ? min(1,sa+da) : sa+da*(1-sa)
    func blendRGB(_ d: Double, _ s: Double) -> Double {
        switch mode {
        case .normal, .saturation:
            return s
        case .plusLighter:
            return min(1, d + s)
        case .plusDarker:
            return max(0, d + s - 1)
        case .multiply:
            return d * s
        case .screen:
            return d + s - d * s
        case .overlay:
            return d < 0.5 ? (2 * d * s) : (1 - 2 * (1 - d) * (1 - s))
        case .darken:
            return min(d, s)
        case .lighten:
            return max(d, s)
        case .colorDodge:
            if d <= 0 { return 0 }
            if s >= 1 { return 1 }
            return min(1, d / (1 - s))
        }
    }
    func channel(_ d: Double, _ s: Double) -> Double {
        guard alpha > 0 else { return 0 }
        if mode == .plusLighter { return min(alpha,s*sa+d*da)/alpha }
        if mode == .normal || mode == .saturation {
            return (s*sa+d*da*(1-sa))/alpha
        }
        let b = blendRGB(d, s)
        return (b * sa * da + s * sa * (1 - da) + d * da * (1 - sa)) / alpha
    }
    return LyricsColor(channel(base.red,highlight.red),channel(base.green,highlight.green),channel(base.blue,highlight.blue),alpha:alpha,displayP3:base.usesDisplayP3 || highlight.usesDisplayP3)
}

final class GlyphLayers {
    let root = CALayer(), glow = CALayer()
    private(set) var baseOpacity = 0.0, highlightOpacity = 0.0
    private var inkColors: [LyricsColor] = []
    private var inkKey: InkKey?
    struct InkKey: Equatable {
        var base: LyricsColor; var high: LyricsColor; var baseAlpha: Double; var highAlpha: Double; var mode: LyricsBlendMode
        func matches(_ other: InkKey) -> Bool {
            base == other.base
                && high == other.high
                && mode == other.mode
                && abs(baseAlpha - other.baseAlpha) < 0.00048828125
                && abs(highAlpha - other.highAlpha) < 0.00048828125
        }
    }
    let gradient = CAGradientLayer()
    private let solid = CALayer()
    #if os(macOS)
    let glowBlur = CIFilter(name:"CIGaussianBlur")
    private var glowColorFilter: CIFilter?
    #endif
    let maskImage: CGImage
    let placement: GlyphPlacement
    let padding: Double
    private(set) var inactiveCGColor: CGColor?
    private var usingSolidFastPath = false
    private var lastSolidOpacity: Float = -1
    private var gradientInkStale = true
    private var appliedGlowRadius = -1.0
    private var appliedGlowColor: LyricsColor?
    #if os(macOS)
    private var glowFiltersInstalled = false
    #elseif os(iOS)
    private var glowInstalled = false
    #endif
    private var lastPosition = CGPoint(x: CGFloat.nan, y: CGFloat.nan)
    private var lastScale = Double.nan
    private var lastGradientStart = CGPoint(x: CGFloat.nan, y: CGFloat.nan)
    private var lastGradientEnd = CGPoint(x: CGFloat.nan, y: CGFloat.nan)
    private var lastGlowOpacity = -1.0
    #if os(macOS)
    private var blendKey = ""
    func updateBlend(active: Bool, config: LyricsConfiguration) {
        let channelBlend = config.appearance.compositing.channelBlend
        let base = channelBlend.isExplicit ? (active ? channelBlend.current : channelBlend.inactive) : nil
        let highlight = channelBlend.isExplicit ? channelBlend.highlight : nil
        let key = "\(base?.rawValue ?? "normal")/\(highlight?.rawValue ?? "normal")"
        guard key != blendKey else { return }; blendKey = key
        root.compositingFilter = blendFilter(base)
    }
    #elseif os(iOS)
    /// iOS ignores `compositingFilter`, so explicit channel blends composite
    /// with normal blending. Ink colors still go through `compositeInk`.
    func updateBlend(active: Bool, config: LyricsConfiguration) {}
    /// Glyph outlines in this layer's own (top-left) coordinate space. On iOS
    /// the emphasis glow is a layer shadow cast by this path: the layer itself
    /// has no contents, so only the blurred halo is drawn.
    private var glowPath: CGPath?
    private func makeGlowPath() -> CGPath {
        let font = placement.font
        let baseline = padding + CTFontGetAscent(font)
        let path = CGMutablePath()
        let line = TextLayoutEngine.shape(placement.text, font: font)
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = attributes[kCTFontAttributeName as String].map { $0 as! CTFont } ?? font
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            for i in 0..<count {
                guard let outline = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
                let transform = CGAffineTransform(translationX: padding + positions[i].x, y: baseline - positions[i].y)
                    .scaledBy(x: 1, y: -1)
                path.addPath(outline, transform: transform)
            }
        }
        return path
    }
    #endif
    var x: SpringTrack, y: SpringTrack
    init?(_ placement: GlyphPlacement, cache: GlyphCache, scale: Double, previous: CGPoint?, now: Double, spring: SpringParameters = .init()) {
        guard let bitmap = cache.glyph(placement,scale:scale) else { return nil }
        self.maskImage = bitmap.image
        self.placement = placement; padding = bitmap.padding
        x = SpringTrack(Double(previous?.x ?? placement.origin.x),spring); y = SpringTrack(Double(previous?.y ?? placement.origin.y),spring)
        x.retarget(placement.origin.x,at:now); y.retarget(placement.origin.y,at:now)
        root.bounds = CGRect(origin:.zero,size:bitmap.size); root.anchorPoint = CGPoint(x:0.5,y:0.5)
        glow.frame = root.bounds; root.addSublayer(glow)
        solid.frame = root.bounds
        solid.contents = bitmap.image
        solid.contentsScale = scale
        solid.isHidden = true
        root.addSublayer(solid)
        gradient.frame = root.bounds; root.addSublayer(gradient)
        let mask = CALayer(); mask.frame = root.bounds; mask.contents = bitmap.image; mask.contentsScale = scale
        gradient.mask = mask
        #if os(macOS)
        // Keep the glyph bitmap as the source for the halo. Applying a second
        // mask after the blur would clip the halo back to the glyph silhouette;
        // the bitmap's padding provides the bounded expansion area instead.
        glow.contents = bitmap.image; glow.contentsScale = scale; glow.contentsGravity = .resize
        glow.filters = nil
        glow.compositingFilter = nil
        #endif
        glow.backgroundColor = nil
        appliedGlowColor = nil
        gradient.startPoint = CGPoint(x:0,y:0.5); gradient.endPoint = CGPoint(x:1,y:0.5)
        gradient.colors = [PlatformColor.white(),PlatformColor.white(),PlatformColor.clear,PlatformColor.clear]
    }
    func teardown() {
        #if os(macOS)
        glow.contents = nil
        glow.filters = nil
        glow.compositingFilter = nil
        root.compositingFilter = nil
        #elseif os(iOS)
        glow.shadowPath = nil
        #endif
        solid.contents = nil
        gradient.mask?.contents = nil
        gradient.mask = nil
        root.contents = nil
        glow.removeFromSuperlayer()
        solid.removeFromSuperlayer()
        gradient.removeFromSuperlayer()
        root.removeFromSuperlayer()
    }
    func update(now: Double, media: Double, logicalX: Double, cursor: Double, fade: Double, darkAlpha: Double, brightAlpha: Double, emphasis: EmphasisEnvelope?, fontSize: Double, config: LyricsConfiguration, palette: LyricsPalette, reduceMotion: Bool = false, float: Double, background: Bool = false, subline: Bool = false, lifetime: Double = 1, floatLifetime: Double? = nil, emphasisExitMedia: Double? = nil, emphasisExitElapsed: Double? = nil, baseVisible: Bool = true, highlightVisible: Bool = true, glowVisible: Bool = true, lineTimed: Bool = false, discreteOpacity: Double? = nil, animateGradient: Bool = true, sharedInkKey: UnsafeMutablePointer<InkKey?>? = nil, sharedCGColors: UnsafeMutablePointer<[CGColor]>? = nil) {
        x.resolve(now); y.resolve(now)
        var e = EmphasisSample()
        if !lineTimed, config.effects.isEmphasisEnabled, let emphasis, let character = placement.characterIndex {
            e = emphasis.sample(media, character: character, fontSize: fontSize, radiusScale: config.resolvedGlowRadiusScale, exitMedia: emphasisExitMedia, exitElapsed: emphasisExitElapsed)
        }
        if reduceMotion {
            e.scale = 1
            e.x = 0
            e.y = 0
            e.floatY = 0
        }
        e.scale = 1 + (e.scale - 1) * lifetime
        e.x *= lifetime; e.y *= lifetime; e.glowOpacity *= lifetime
        let w = root.bounds.width
        let motionLifetime = floatLifetime ?? lifetime
        let effectiveFloat = reduceMotion ? 0 : float
        let position = CGPoint(x: x.value(now) - padding + w / 2 + e.x, y: y.value(now) - padding + root.bounds.height / 2 + e.y + e.floatY * motionLifetime + effectiveFloat * motionLifetime)
        if position != lastPosition {
            root.position = position
            lastPosition = position
        }
        if !lastScale.isFinite || abs(lastScale - e.scale) > 0.0001 {
            root.transform = CATransform3DMakeScale(e.scale, e.scale, 1)
            lastScale = e.scale
        }
        let baseColor: LyricsColor, highColor: LyricsColor
        let bgBaseOpacity = palette.sanitizedBackgroundBaseOpacity
        let bgKaraokeOpacity = palette.sanitizedBackgroundKaraokeOpacity
        if let discreteOpacity, !subline, !lineTimed {
            let opacity = min(1, max(0, discreteOpacity.isFinite ? discreteOpacity : 0))
            if config.usesOpaqueCompositing {
                baseColor = background ? palette.backgroundInactive : palette.mainInactive
                highColor = background ? palette.backgroundKaraoke : palette.mainActive
                baseOpacity = baseVisible ? (background ? bgBaseOpacity : 1) : 0
                highlightOpacity = highlightVisible ? opacity * (background ? bgKaraokeOpacity : 1) : 0
            } else {
                let color = background ? palette.backgroundKaraoke : palette.mainActive
                let bgScale = background ? bgKaraokeOpacity : 1
                let scaledOpacity = opacity * bgScale
                baseColor = color
                highColor = color
                if baseVisible {
                    baseOpacity = scaledOpacity
                    highlightOpacity = 0
                } else if highlightVisible {
                    baseOpacity = 0
                    highlightOpacity = scaledOpacity
                } else {
                    baseOpacity = 0
                    highlightOpacity = 0
                }
            }
        } else if config.usesOpaqueCompositing {
            if subline {
                baseColor = lineTimed ? palette.effectiveLineTimingSecondary : palette.secondary
            } else if background {
                baseColor = palette.backgroundInactive
            } else {
                baseColor = lineTimed ? palette.effectiveLineTimingInactive : palette.mainInactive
            }
            highColor = background ? palette.backgroundKaraoke : palette.mainActive
            baseOpacity = baseVisible ? (subline ? 1 : background ? bgBaseOpacity : 1) : 0
            highlightOpacity = highlightVisible && !subline ? lifetime * (background ? bgKaraokeOpacity : 1) : 0
        } else {
            let bgScale = background ? bgKaraokeOpacity : 1
            if lineTimed && !subline {
                baseColor = background ? palette.backgroundInactive : palette.effectiveLineTimingInactive
                highColor = background ? palette.backgroundKaraoke : palette.mainActive
                baseOpacity = baseVisible ? (background ? bgBaseOpacity : 1) : 0
                highlightOpacity = highlightVisible ? lifetime * bgScale : 0
            } else if subline {
                if lineTimed {
                    baseColor = palette.effectiveLineTimingSecondary
                    highColor = palette.effectiveLineTimingSecondary
                    baseOpacity = baseVisible ? bgScale : 0
                } else {
                    let secAlpha = palette.secondary.sanitized.alpha
                    let unifiedAlpha = Curves.clamp(darkAlpha * (secAlpha / 0.42) * bgScale)
                    baseColor = palette.secondary.withAlpha(1)
                    highColor = baseColor
                    baseOpacity = baseVisible ? unifiedAlpha : 0
                }
                highlightOpacity = 0
            } else {
                let baseAlphaScale = palette.mainInactive.sanitized.alpha / 0.42
                let scaledDark = Curves.clamp(darkAlpha * baseAlphaScale * bgScale)
                let highlightFraction = Curves.clamp((brightAlpha - darkAlpha) / max(0.0001, 1 - darkAlpha))
                let scaledBright = Curves.clamp(scaledDark + (bgScale - scaledDark) * highlightFraction)
                baseColor = palette.mainInactive.withAlpha(1)
                highColor = palette.mainActive
                baseOpacity = baseVisible ? scaledDark : 0
                highlightOpacity = highlightVisible
                    ? max(0, (scaledBright - scaledDark) / max(0.0001, 1 - scaledDark))
                    : 0
            }
        }
        // Compose ink before applying the glyph silhouette. Highlight never
        // samples the window backdrop, and glyph edges are masked only once.
        let mode = config.appearance.compositing.channelBlend.highlight ?? .normal
        let key = InkKey(base:baseColor,high:highColor,baseAlpha:baseOpacity,highAlpha:highlightOpacity,mode:mode)
        // Fast path for iOS GPU Render Server: `CAGradientLayer` with a
        // `.mask` triggers a per-glyph offscreen render pass on every frame.
        // For white-ink glyphs that are currently solid (sublines, inactive
        // rows, or glyphs completely behind/ahead of the karaoke sweep edge),
        // render `solid` directly with `contents = maskImage` and `opacity` —
        // bit-for-bit identical with ZERO offscreen GPU mask passes, leaving
        // only the 1-2 glyphs straddling the sweep boundary on `gradient`.
        let pureWhiteInk = !baseColor.usesDisplayP3 && !highColor.usesDisplayP3
            && baseColor.red >= 0.999 && baseColor.green >= 0.999 && baseColor.blue >= 0.999
            && highColor.red >= 0.999 && highColor.green >= 0.999 && highColor.blue >= 0.999
        let boundary = animateGradient
            ? min(root.bounds.width+fade,max(-fade,cursor-logicalX-placement.origin.x+padding))
            : 0
        let solidAlpha: Double? = {
            guard pureWhiteInk else { return nil }
            if highlightOpacity <= 0.0005 {
                return compositeInk(base:baseColor,highlight:highColor,baseAlpha:baseOpacity,highlightAlpha:0,mode:mode).alpha
            }
            if !animateGradient {
                if cursor >= 1e8 {
                    return compositeInk(base:baseColor,highlight:highColor,baseAlpha:baseOpacity,highlightAlpha:highlightOpacity,mode:mode).alpha
                }
                return nil
            }
            if boundary - fade / 2 >= w {
                return compositeInk(base:baseColor,highlight:highColor,baseAlpha:baseOpacity,highlightAlpha:highlightOpacity,mode:mode).alpha
            }
            if boundary + fade / 2 <= 0 {
                return compositeInk(base:baseColor,highlight:highColor,baseAlpha:baseOpacity,highlightAlpha:0,mode:mode).alpha
            }
            return nil
        }()
        if let solidAlpha {
            if !usingSolidFastPath {
                usingSolidFastPath = true
                solid.isHidden = false
                gradient.isHidden = true
            }
            let targetOpacity = Float(Curves.clamp(solidAlpha))
            if abs(lastSolidOpacity - targetOpacity) > 0.0005 {
                solid.opacity = targetOpacity
                lastSolidOpacity = targetOpacity
            }
            // Keep `inactiveCGColor` up to date for off-main-thread blur baking.
            let inkChanged = inkKey.map { !$0.matches(key) } ?? true
            if inkChanged {
                inkKey = key
                gradientInkStale = true
                if let sharedKeyPtr = sharedInkKey, let sharedColorsPtr = sharedCGColors,
                   let cachedKey = sharedKeyPtr.pointee, cachedKey.matches(key),
                   let cachedLast = sharedColorsPtr.pointee.last {
                    inactiveCGColor = cachedLast
                } else {
                    inactiveCGColor = compositeInk(base:baseColor,highlight:highColor,baseAlpha:baseOpacity,highlightAlpha:0,mode:mode).cgColor
                }
            }
        } else {
            if usingSolidFastPath {
                usingSolidFastPath = false
                solid.isHidden = true
                gradient.isHidden = false
            }
            // The smooth highlight solver approaches its target asymptotically.
            // Once the color delta is below half a 1/2048 step, resubmitting the
            // same nine-color gradient only creates another Core Animation layer
            // commit without producing a visible pixel change. Keep the exact
            // value whenever a real change crosses the threshold so the effect
            // remains continuous without introducing a frame-rate cap.
            let inkChanged: Bool = {
                if gradientInkStale { return true }
                guard let previous = inkKey else { return true }
                return !previous.matches(key)
            }()
            if inkChanged {
                inkKey = key
                gradientInkStale = false
                if let sharedKeyPtr = sharedInkKey, let sharedColorsPtr = sharedCGColors,
                   let cachedKey = sharedKeyPtr.pointee, cachedKey.matches(key),
                   !sharedColorsPtr.pointee.isEmpty {
                    gradient.colors = sharedColorsPtr.pointee
                    inactiveCGColor = sharedColorsPtr.pointee.last
                } else {
                    let colors = (0...8).map { i in
                        compositeInk(base:baseColor,highlight:highColor,baseAlpha:baseOpacity,highlightAlpha:highlightOpacity*Double(8-i)/8,mode:mode)
                    }
                    if colors != inkColors || sharedCGColors != nil || gradient.colors == nil {
                        inkColors = colors
                        let cgColors = colors.map(\.cgColor)
                        gradient.colors = cgColors
                        inactiveCGColor = cgColors.last
                        if let sharedKeyPtr = sharedInkKey, let sharedColorsPtr = sharedCGColors {
                            sharedKeyPtr.pointee = key
                            sharedColorsPtr.pointee = cgColors
                        }
                    }
                }
            }
            // Inactive rows keep their existing mask state. Rewriting gradient
            // endpoints on every display tick makes Core Animation re-encode the
            // whole gradient layer tree, which is disproportionately expensive on
            // high-resolution displays.
            if animateGradient {
                let gradientStart = CGPoint(x:(boundary-fade/2)/max(1,w),y:0.5)
                let gradientEnd = CGPoint(x:(boundary+fade/2)/max(1,w),y:0.5)
                if gradientStart != lastGradientStart {
                    gradient.startPoint = gradientStart
                    lastGradientStart = gradientStart
                }
                if gradientEnd != lastGradientEnd {
                    gradient.endPoint = gradientEnd
                    lastGradientEnd = gradientEnd
                }
            }
        }
        let wantsGlow = config.effectiveGlowEnabled
            && glowVisible
            && e.glowOpacity > 0.0001
        let glowOpacity = wantsGlow ? e.glowOpacity : 0
        if abs(lastGlowOpacity - glowOpacity) > 0.0001 {
            glow.opacity = Float(glowOpacity)
            lastGlowOpacity = glowOpacity
        }
        #if os(macOS)
        if wantsGlow {
            if !glowFiltersInstalled {
                glowFiltersInstalled = true
                appliedGlowRadius = -1
                appliedGlowColor = nil
                glow.compositingFilter = CIFilter(name: "CIAdditionCompositing")
            }
            // Quantize glow radius to 0.25pt steps so Core Animation does not
            // re-archive `CIFilter` via `NSKeyedArchiver` at 120 Hz for sub-pixel
            // deltas; smooth breathing is carried by `glow.opacity`.
            let quantizedRadius = (max(0, e.glowRadius) * 4).rounded() / 4
            let glowColorChanged = appliedGlowColor != palette.emphasisGlow
            let glowRadiusChanged = abs(appliedGlowRadius - quantizedRadius) > 0.001
            if glowColorChanged || glowRadiusChanged {
                if glowColorChanged {
                    appliedGlowColor = palette.emphasisGlow
                    if glowColorFilter == nil {
                        glowColorFilter = CIFilter(name: "CIColorMonochrome")
                    }
                    glowColorFilter?.setValue(CIColor(cgColor: palette.emphasisGlow.cgColor), forKey: kCIInputColorKey)
                    glowColorFilter?.setValue(1, forKey: kCIInputIntensityKey)
                }
                if glowRadiusChanged {
                    appliedGlowRadius = quantizedRadius
                    glowBlur?.setValue(appliedGlowRadius, forKey: kCIInputRadiusKey)
                }
                glow.filters = [glowColorFilter, glowBlur].compactMap { $0?.copy() as? CIFilter }
            }
        } else if glowFiltersInstalled {
            glowFiltersInstalled = false
            glow.filters = nil
            glow.compositingFilter = nil
            appliedGlowRadius = -1
            appliedGlowColor = nil
        }
        #elseif os(iOS)
        if wantsGlow {
            if !glowInstalled {
                glowInstalled = true
                if glowPath == nil { glowPath = makeGlowPath() }
                glow.shadowPath = glowPath
                glow.shadowOffset = .zero
                glow.shadowOpacity = 1
                appliedGlowRadius = -1
                appliedGlowColor = nil
            }
            if appliedGlowColor != palette.emphasisGlow {
                appliedGlowColor = palette.emphasisGlow
                glow.shadowColor = palette.emphasisGlow.cgColor
            }
            // Quantize shadowRadius to 0.5pt steps so Core Animation avoids
            // re-rasterizing and re-blurring every emphasized glyph's CGPath
            // shadow on GPU at 120 Hz for sub-pixel radius deltas; smooth glow
            // breathing is carried by `glow.opacity`.
            let quantizedRadius = (max(0, e.glowRadius) * 2).rounded() / 2
            if abs(appliedGlowRadius - quantizedRadius) > 0.001 {
                appliedGlowRadius = quantizedRadius
                glow.shadowRadius = CGFloat(quantizedRadius)
            }
        } else if glowInstalled {
            glowInstalled = false
            glow.shadowOpacity = 0
            glow.shadowPath = nil
            appliedGlowRadius = -1
            appliedGlowColor = nil
        }
        #endif
    }
    func settled(_ time: Double) -> Bool { x.settled(time) && y.settled(time) }
}

final class WordLayers {
    let root = CALayer()
    let placement: WordPlacement
    private(set) var glyphs: [GlyphLayers]
    var x: SpringTrack, y: SpringTrack
    let logicalX: Double
    private var lastRootPosition = CGPoint(x: CGFloat.nan, y: CGFloat.nan)
    /// `fadeInNewGlyphs` marks a content change inside a settled row (for
    /// example a pronunciation line switched on): glyphs with no previous
    /// counterpart fade in while the rest move from where they were.
    init(_ placement: WordPlacement, logicalX: Double, cache: GlyphCache, scale: Double, previous: WordLayers?, now: Double, spring: SpringParameters = .init(), fadeInNewGlyphs: Bool = false) {
        self.placement = placement; self.logicalX = logicalX
        x = SpringTrack(previous.map { $0.x.value(now) } ?? placement.rect.minX,spring)
        y = SpringTrack(previous.map { $0.y.value(now) } ?? placement.rect.minY,spring)
        x.retarget(placement.rect.minX,at:now); y.retarget(placement.rect.minY,at:now)
        glyphs = placement.pieces.enumerated().compactMap { i,piece in
            let old = previous.flatMap { i<$0.glyphs.count && $0.glyphs[i].placement.text == piece.text ? $0.glyphs[i] : nil }
            let glyph = GlyphLayers(piece,cache:cache,scale:scale,previous:old.map { CGPoint(x:$0.x.value(now),y:$0.y.value(now)) },now:now,spring:spring)
            if old == nil && fadeInNewGlyphs, let glyph { fadeInLayer(glyph.root) }
            return glyph
        }
        root.anchorPoint = .zero
        for glyph in glyphs { root.addSublayer(glyph.root) }
    }
    func update(now: Double, media: Double, cursor: Double, fade: Double, dark: Double, bright: Double, config: LyricsConfiguration, palette: LyricsPalette, reduceMotion: Bool = false, floatTime: Double, lineFallStartMedia: Double? = nil, lineFallMultiplier: Double? = nil, background: Bool, lifetime: Double, floatLifetime: Double? = nil, emphasisExitMedia: Double? = nil, emphasisExitElapsed: Double? = nil, baseVisible: Bool = true, highlightVisible: Bool = true, glowVisible: Bool = true, lineTimed: Bool = false, discreteOpacity: Double? = nil, animateGradient: Bool = true, sharedInkKey: inout GlyphLayers.InkKey?, sharedCGColors: inout [CGColor]) {
        x.resolve(now); y.resolve(now)
        let rootPosition = CGPoint(x:x.value(now),y:y.value(now))
        if rootPosition != lastRootPosition {
            root.position = rootPosition
            lastRootPosition = rootPosition
        }
        let duration = max(1,placement.atom.word.range.resolvedDuration)
        let baseRise = -Curves.easeOut.value(at:Curves.clamp((floatTime-placement.atom.word.range.start)/duration))*placement.fontSize*0.05*(background ? 2 : 1)
        let baseRiseAtFall = lineFallStartMedia.map {
            -Curves.easeOut.value(at:Curves.clamp(($0-placement.atom.word.range.start)/duration))*placement.fontSize*0.05*(background ? 2 : 1)
        }
        let float = reduceMotion ? 0 : (lineFallMultiplier.flatMap { multiplier in
            baseRiseAtFall.map { $0 * multiplier }
        } ?? baseRise)
        withUnsafeMutablePointer(to: &sharedInkKey) { keyPtr in
            withUnsafeMutablePointer(to: &sharedCGColors) { colorsPtr in
                for glyph in glyphs {
                    glyph.update(now:now,media:media,logicalX:logicalX,cursor:cursor,fade:fade,darkAlpha:dark,brightAlpha:bright,emphasis:placement.atom.emphasis,fontSize:placement.fontSize,config:config,palette:palette,reduceMotion:reduceMotion,float:float,background:background,lifetime:lifetime,floatLifetime:floatLifetime,emphasisExitMedia:emphasisExitMedia,emphasisExitElapsed:emphasisExitElapsed,baseVisible:baseVisible,highlightVisible:highlightVisible,glowVisible:glowVisible,lineTimed:lineTimed,discreteOpacity:discreteOpacity,animateGradient:animateGradient,sharedInkKey:keyPtr,sharedCGColors:colorsPtr)
                }
            }
        }
    }
    func settled(_ time: Double) -> Bool { x.settled(time) && y.settled(time) && glyphs.allSatisfy { $0.settled(time) } }
    /// Hands over the glyphs that `successor` does not continue, so they can
    /// fade out instead of being torn down with this word.
    func detachGlyphs(notContinuedBy successor: WordLayers?) -> [GlyphLayers] {
        var kept: [GlyphLayers] = [], detached: [GlyphLayers] = []
        for (i,glyph) in glyphs.enumerated() {
            let pieces = successor?.placement.pieces ?? []
            if i < pieces.count && pieces[i].text == glyph.placement.text { kept.append(glyph) } else { detached.append(glyph) }
        }
        glyphs = kept
        return detached
    }
    func teardown() {
        for glyph in glyphs {
            glyph.teardown()
        }
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        root.removeFromSuperlayer()
    }
}

/// Fade duration for glyphs that appear or leave when a row's sub-lines are
/// switched on or off.
let contentToggleFadeDuration = 0.28

func fadeInLayer(_ layer: CALayer) {
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 0; fade.toValue = 1
    fade.duration = contentToggleFadeDuration
    fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
    layer.add(fade, forKey: "contentToggleFade")
}

final class LineLayers {
    let root = CALayer()
    private(set) var words: [WordLayers] = []
    private(set) var sublines: [GlyphLayers] = []
    let layout: LineTextLayout
    let mask: MaskPath
    let fade: Double
    private var highlight = Tween(0)
    private var wasActive = false
    private var highlightWasHeld = false
    private var brightAlpha = 1.0, darkAlpha = 0.4, lastTargetDark = 0.4
    private var hasUpdated = false
    private var previousTime: Double?
    private var cursor = HighlightSmoother()
    private(set) var renderedCursor = 0.0
    private var emphasisExitMedia: Double?
    private var emphasisExitHost: Double?
    private var lastRootAnchor: CGPoint?
    private var lastRootPosition: CGPoint?
    private var lastRootScale: Double?
    private var lastRootOpacity: Float?
    private var lastSharedInkKey: GlyphLayers.InkKey?
    private var lastSharedCGColors: [CGColor] = []
    init(_ layout: LineTextLayout, cache: GlyphCache, scale: Double, config: LyricsConfiguration, previous: LineLayers?, now: Double, buildContent: Bool = true, preserveWordMotion: Bool = true) {
        self.layout = layout; fade = max(0.01,(layout.words.first?.fadeHeight ?? layout.fontSize*1.2)*config.resolvedWordFadeWidth)
        mask = MaskPath(layout.words,fadeWidth:fade)
        root.anchorPoint = .zero; root.bounds = CGRect(x:0,y:0,width:layout.width,height:layout.height)
        if let previous {
            brightAlpha = previous.brightAlpha; darkAlpha = previous.darkAlpha
            lastTargetDark = previous.lastTargetDark; hasUpdated = previous.hasUpdated
            highlight = previous.highlight; wasActive = previous.wasActive
            highlightWasHeld = previous.highlightWasHeld
            previousTime = previous.previousTime; cursor = previous.cursor
            emphasisExitMedia = previous.emphasisExitMedia
            emphasisExitHost = previous.emphasisExitHost
        }
        if buildContent {
            // A width/font reflow is a layout correction, not a lyric event.
            // Keep the line-level state (highlight, alpha and cursor) but let
            // the newly measured glyphs start at their final positions instead
            // of animating every word/character from its old wrapping.
            build(cache:cache,scale:scale,config:config,previous:preserveWordMotion ? previous : nil,now:now)
        }
    }
    func ensureContent(cache: GlyphCache, scale: Double, config: LyricsConfiguration, now: Double) {
        if words.isEmpty && !layout.words.isEmpty { build(cache:cache,scale:scale,config:config,previous:nil,now:now) }
    }
    func discardContent() {
        words.forEach { $0.teardown() }
        sublines.forEach { $0.teardown() }
        words.removeAll()
        sublines.removeAll()
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
    }
    deinit {
        discardContent()
        root.removeFromSuperlayer()
    }
    func setPresentation(anchor: CGPoint, position: CGPoint, scale: Double) {
        if lastRootAnchor != anchor {
            root.anchorPoint = anchor
            lastRootAnchor = anchor
        }
        if lastRootPosition != position {
            root.position = position
            lastRootPosition = position
        }
        if lastRootScale.map({ abs($0-scale) > 0.0001 }) ?? true {
            root.transform = CATransform3DMakeScale(scale,scale,1)
            lastRootScale = scale
        }
    }
    func setOpacity(_ opacity: Float) {
        if lastRootOpacity != opacity {
            root.opacity = opacity
            lastRootOpacity = opacity
        }
    }
    private func build(cache: GlyphCache, scale: Double, config: LyricsConfiguration, previous: LineLayers?, now: Double) {
        var logical = 0.0
        // A content change keeps every word on screen and moves it from where
        // it was, on the same gentle spring as the row reflow.
        let spring = previous == nil ? SpringParameters() : config.motion.resizeSpring
        let fadeIn = previous != nil
        words = layout.words.map { word in
            defer { logical += word.width }
            return WordLayers(word,logicalX:logical,cache:cache,scale:scale,previous:previous?.words.first { $0.placement.atom.word.sourceID == word.atom.word.sourceID && word.atom.word.sourceID != nil },now:now,spring:spring,fadeInNewGlyphs:fadeIn)
        }
        sublines = layout.sublines.compactMap { piece in
            let old = previous?.sublines.first { $0.placement.text == piece.text }
            let glyph = GlyphLayers(piece,cache:cache,scale:scale,previous:old.map { CGPoint(x:$0.x.value(now),y:$0.y.value(now)) },now:now,spring:spring)
            if fadeIn && old == nil, let glyph { fadeInLayer(glyph.root) }
            return glyph
        }
        for word in words { root.addSublayer(word.root) }
        for subline in sublines { root.addSublayer(subline.root) }
    }
    /// Detaches the glyphs of this (outgoing) line that `successor` does not
    /// continue. The caller fades them out; everything else is torn down.
    func detachOrphans(continuedBy successor: LineLayers?) -> [GlyphLayers] {
        var orphans: [GlyphLayers] = []
        for word in words {
            let next = successor?.words.first { $0.placement.atom.word.sourceID == word.placement.atom.word.sourceID && word.placement.atom.word.sourceID != nil }
            orphans += word.detachGlyphs(notContinuedBy: next)
        }
        let continuedSublines = Set(successor?.sublines.map(\.placement.text) ?? [])
        orphans += sublines.filter { !continuedSublines.contains($0.placement.text) }
        sublines.removeAll { !continuedSublines.contains($0.placement.text) }
        return orphans
    }
    func update(now: Double, media: Double, floatTime: Double, active: Bool, alpha: Double, background: Bool, config: LyricsConfiguration, palette: LyricsPalette? = nil, reduceMotion: Bool = false, playing: Bool = true, seek: Bool = false, highlightHold: Bool = false, highlightCatchUpProgress: Double? = nil, highlightFadeDuration: Double? = nil, preserveHighlight: Bool = false) {
        let palette = palette ?? config.appearance.palette ?? .dark
        let keepHighlight = active || preserveHighlight
        let exitFadeDuration = config.resolvedExitFade
        if seek {
            highlight.snap(keepHighlight ? 1 : 0)
            wasActive = keepHighlight
            emphasisExitMedia = nil; emphasisExitHost = nil
            brightAlpha = keepHighlight ? 1 : 0.26+0.14*alpha
            darkAlpha = 0.26+0.14*alpha
            lastTargetDark = darkAlpha
            hasUpdated = true
            cursor.reset(mask.position(at:media))
        } else if keepHighlight != wasActive {
            if keepHighlight {
                emphasisExitMedia = nil; emphasisExitHost = nil
            } else {
                emphasisExitMedia = media; emphasisExitHost = now
            }
            let fadeDuration = max(exitFadeDuration, highlightFadeDuration ?? exitFadeDuration)
            highlight.set(keepHighlight ? 1 : 0, at: now, duration: keepHighlight ? 0.2 : fadeDuration)
            if keepHighlight && config.effects.forcesLineTiming { highlight.start += 0.05 }
            wasActive = keepHighlight
        }
        let exitCatchUpFloor = 0.55
        if !highlightHold && highlightWasHeld && !keepHighlight {
            highlight.snap(exitCatchUpFloor)
            highlight.set(0, at: now, duration: exitFadeDuration)
        }
        let lifetime = highlight.value(now)
        let visualActive = keepHighlight || highlightHold
        let catchUpLifetime = highlightCatchUpProgress.map {
            let progress = pow(Curves.clamp($0), 1.65)
            return 1 - (1 - exitCatchUpFloor) * progress
        }
        let highlightLifetime = preserveHighlight
            ? 1
            : catchUpLifetime.map { max(exitCatchUpFloor, $0) }
                ?? (highlightHold && !keepHighlight ? max(exitCatchUpFloor, lifetime) : lifetime)
        highlightWasHeld = highlightHold
        let isLineTimed = !layout.isDynamic || config.effects.forcesLineTiming
        let animateGradient = visualActive || highlightLifetime > 0.001
        let smooth = !isLineTimed && config.effects.highlightMode == .smooth
        let discrete = config.usesDiscreteHighlight && !isLineTimed
        let renderPass = config.effectiveRenderPass
        let highlightOnly = renderPass == .highlight
        let baseOnly = renderPass == .base
        let exitElapsed = emphasisExitHost.map { max(0, now - $0) }
        let floatLifetime: Double? = exitElapsed == nil ? nil : 1
        let lineEnd = layout.words.map { $0.atom.word.range.resolvedEnd }
            .filter { $0.isFinite }
            .max()
        let lineFallStartMedia = lyricLineFallStartMedia(
            lineEnd: lineEnd ?? .infinity,
            exitMedia: emphasisExitMedia
        )
        let lineFallMultiplier = lyricLineFallMultiplier(
            time: media,
            lineEnd: lineEnd ?? .infinity,
            exitMedia: emphasisExitMedia,
            exitElapsed: exitElapsed
        )
        let hasHighlightLifetime = visualActive || highlightLifetime > 0.001
        let hideActiveMain = !background && config.appearance.compositing.hidesActiveMainLine && active
        let baseVisible = !highlightOnly && !hideActiveMain
        let highlightVisible = !baseOnly && (!highlightOnly || hasHighlightLifetime) && !hideActiveMain
        let glowVisible = renderPass != .base && config.effectiveGlowEnabled
        let firstUpdate = !hasUpdated || previousTime == nil
        let delta = max(0, now - (previousTime ?? now)); previousTime = now
        let targetDark = 0.26 + 0.14 * alpha, targetBright = active || preserveHighlight ? 1 : targetDark + (1 - targetDark) * highlightLifetime
        lastTargetDark = targetDark
        hasUpdated = true
        if firstUpdate {
            darkAlpha = targetDark
            brightAlpha = targetBright
        } else {
            brightAlpha = active || preserveHighlight ? brightAlpha + (targetBright - brightAlpha) * (1 - exp(-50 * delta)) : targetBright
            darkAlpha += (targetDark - darkAlpha) * (1 - exp(-(targetDark > darkAlpha ? 50 : 14) * delta))
        }
        let bright = smooth ? (active || preserveHighlight ? brightAlpha : darkAlpha + (1 - darkAlpha) * highlightLifetime) : ((background ? 0.4 : 0.28) + (background ? 0.6 : 0.72) * highlightLifetime)
        let dark = smooth ? darkAlpha : bright
        let target = playing && visualActive ? mask.anticipatedPosition(at: media, amount: config.resolvedHighlightAnticipation) : mask.position(at: media)
        let maskCursor = isLineTimed
            ? 1e9
            : (smooth
                ? cursor.sample(target: target, now: now, playing: playing && visualActive, reset: seek, fadeWidth: fade)
                : mask.position(at: media))
        renderedCursor = maskCursor
        for word in words {
            var wordDark = dark, wordBright = bright
            let wordLifetime = highlightLifetime
            var discreteOpacity: Double?
            if discrete {
                let range = word.placement.atom.word.range
                let duration = max(0.3, min(2, range.resolvedDuration))
                let litMedia = keepHighlight ? media : min(media, emphasisExitMedia ?? media)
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
            word.update(now: now, media: media, cursor: wordCursor, fade: fade, dark: wordDark, bright: wordBright, config: config, palette: palette, reduceMotion: reduceMotion, floatTime: isLineTimed ? -1e9 : floatTime, lineFallStartMedia: lineFallStartMedia, lineFallMultiplier: lineFallMultiplier, background: background, lifetime: wordLifetime, floatLifetime: floatLifetime, emphasisExitMedia: emphasisExitMedia, emphasisExitElapsed: exitElapsed, baseVisible: baseVisible, highlightVisible: highlightVisible, glowVisible: glowVisible, lineTimed: isLineTimed, discreteOpacity: discreteOpacity, animateGradient: animateGradient, sharedInkKey: &lastSharedInkKey, sharedCGColors: &lastSharedCGColors)
            for glyph in word.glyphs { glyph.updateBlend(active: keepHighlight || highlightHold, config: config) }
        }
        for subline in sublines {
            subline.update(now: now, media: media, logicalX: 0, cursor: 1e9, fade: 1, darkAlpha: dark, brightAlpha: bright, emphasis: nil, fontSize: layout.fontSize, config: config, palette: palette, reduceMotion: reduceMotion, float: 0, background: background, subline: true, lifetime: highlightLifetime, baseVisible: baseVisible, highlightVisible: highlightVisible, glowVisible: false, lineTimed: isLineTimed, animateGradient: false)
            subline.updateBlend(active: keepHighlight || highlightHold, config: config)
        }
    }
    func settled(_ time: Double) -> Bool {
        hasUpdated
            && abs(darkAlpha - lastTargetDark) < 0.005
            && highlight.settled(time)
            && words.allSatisfy { $0.settled(time) }
    }
}

#if os(macOS)
private func blendFilter(_ mode: LyricsBlendMode?) -> CIFilter? {
    switch mode {
    case .plusLighter: return CIFilter(name: "CIAdditionCompositing")
    case .plusDarker: return CIFilter(name: "CILinearBurnBlendMode")
    case .screen: return CIFilter(name: "CIScreenBlendMode")
    case .overlay: return CIFilter(name: "CIOverlayBlendMode")
    case .lighten: return CIFilter(name: "CILightenBlendMode")
    case .darken: return CIFilter(name: "CIDarkenBlendMode")
    case .multiply: return CIFilter(name: "CIMultiplyBlendMode")
    case .colorDodge: return CIFilter(name: "CIColorDodgeBlendMode")
    case .saturation: return CIFilter(name: "CISaturationBlendMode")
    case .normal, .none: return nil
    }
}
#endif

final class GroupLayers {
    #if os(macOS)
    let root = CALayer(), hover = CALayer(), backgroundWrapper = CALayer()
    #elseif os(iOS)
    let root = CALayer(), hover = CALayer(), liveContent = CALayer(), blurBack = CALayer(), blurOverlay = CALayer(), backgroundWrapper = CALayer()
    #endif
    var main: LineLayers
    var background: LineLayers?
    var layout: GroupTextLayout
    var y: SpringTrack
    var scale = SpringTrack(0.97,.scale)
    var reveal = Tween(0)
    /// Absolute host time through which the current entry delay is owned by
    /// the entry animation. It is not recomputed from moving lyric targets.
    var entryDelayUntil = 0.0
    var cascadeStart = 0.0
    var opacity = Tween(1), blur = Tween(0)
    var alpha = 0.0
    var active = false
    var exitTime: Double?
    var exitMedia = 0.0
    var lastMedia = 0.0
    /// Set for an existing group after width/font reflow. LyricsView keeps the
    /// resize spring until this track settles instead of switching back to
    /// the more lively focus spring on the very next display tick.
    var isReflowing = false
    /// First target produced for the current reflow. A lyric event can change
    /// the stack target while a resize is still settling; that event must use
    /// the normal playback spring instead of inheriting the resize track.
    var reflowTarget: Double?
    var isHovered = false
    var isVisible = true
    let index: Int
    #if os(macOS)
    var blurFilter: CIFilter?
    var appliedBlur = 0.0
    private var compositorKey = ""
    private var hasCompositingFilter = false
    #endif
    private var lastRootPosition: CGPoint?
    private var lastRootOpacity: Float?
    private var lastRootBounds: CGRect?
    private var lastRootHidden: Bool?
    private var lastHoverFrame: CGRect?
    private var lastHoverHidden: Bool?
    private var lastHoverOpacity: Float?
    private var lastBackgroundPosition: CGPoint?
    private var lastBackgroundOpacity: Float?
    #if os(iOS)
    private var currentMainAnchorPoint = CGPoint.zero
    private var currentMainScale = 1.0
    private var hasExplicitMainAnchor = false
    private var lastBlurLayerBounds: CGRect?
    private var lastBlurLayerAnchor: CGPoint?
    private var lastBlurLayerPosition: CGPoint?
    private var lastBlurLayerScale = Double.nan
    private var lastRootContentsID: ObjectIdentifier?
    private var lastBackContentsID: ObjectIdentifier?
    private var lastOverlayContentsID: ObjectIdentifier?
    private var lastLiveHidden: Bool?
    private var lastLiveOpacity: Float?
    private var lastBackHidden: Bool?
    private var lastBackOpacity: Float?
    private var lastOverlayHidden: Bool?
    private var lastOverlayOpacity: Float?
    #endif
    private var rasterizationEnabled = false
    private var lastRasterizationScale = CGFloat.nan
    init(index: Int, layout: GroupTextLayout, initialY: Double, cache: GlyphCache, scale: Double, config: LyricsConfiguration, now: Double) {
        self.index = index; self.layout = layout; y = SpringTrack(initialY,.position)
        main = LineLayers(layout.main,cache:cache,scale:scale,config:config,previous:nil,now:now,buildContent:false)
        background = layout.background.map { LineLayers($0,cache:cache,scale:scale,config:config,previous:nil,now:now,buildContent:false) }
        root.anchorPoint = .zero
        #if os(macOS)
        hover.cornerRadius = 12
        hover.backgroundColor = PlatformColor.white(alpha: 1)
        hover.opacity = 0.07
        hover.isHidden = true
        root.addSublayer(hover)
        root.addSublayer(main.root)
        root.addSublayer(backgroundWrapper)
        #elseif os(iOS)
        liveContent.anchorPoint = .zero
        liveContent.allowsGroupOpacity = false
        blurBack.anchorPoint = .zero
        blurBack.contentsGravity = .resize
        blurBack.isHidden = true
        blurOverlay.anchorPoint = .zero
        blurOverlay.contentsGravity = .resize
        blurOverlay.isHidden = true
        hover.cornerRadius = 18
        hover.cornerCurve = .continuous
        hover.backgroundColor = PlatformColor.white(alpha: 1)
        hover.opacity = 0
        hover.isHidden = true
        liveContent.addSublayer(main.root)
        liveContent.addSublayer(backgroundWrapper)
        root.addSublayer(liveContent)
        root.addSublayer(blurBack)
        root.addSublayer(blurOverlay)
        root.addSublayer(hover)
        #endif
        if let background { backgroundWrapper.addSublayer(background.root) }
        backgroundWrapper.anchorPoint = .zero
    }
    func setHiddenOnly(_ hidden: Bool) {
        if lastRootHidden != hidden {
            root.isHidden = hidden
            lastRootHidden = hidden
        }
    }

    func setPresentation(position: CGPoint, opacity: Float, bounds: CGRect, hidden: Bool, hoverFrame: CGRect, hoverHidden: Bool, hoverOpacity: Float = 0.07) {
        if lastRootPosition != position {
            root.position = position
            lastRootPosition = position
        }
        if lastRootOpacity != opacity {
            root.opacity = opacity
            lastRootOpacity = opacity
        }
        if lastRootBounds != bounds {
            root.bounds = bounds
            lastRootBounds = bounds
            #if os(macOS)
            if isBlurBaked && (abs(bakedBlurBounds.width - bounds.width) > 0.5 || abs(bakedBlurBounds.height - bounds.height) > 0.5) {
                unbakeBlur()
            }
            #elseif os(iOS)
            liveContent.frame = bounds
            if hasBlurLadder && (abs(bakedBlurBounds.width - bounds.width) > 0.5 || abs(bakedBlurBounds.height - bounds.height) > 0.5) {
                unbakeBlur()
            } else {
                syncBlurLayerGeometry()
            }
            #endif
        }
        if lastRootHidden != hidden {
            root.isHidden = hidden
            lastRootHidden = hidden
        }
        if lastHoverFrame != hoverFrame {
            hover.frame = hoverFrame
            lastHoverFrame = hoverFrame
        }
        if lastHoverHidden != hoverHidden {
            hover.isHidden = hoverHidden
            lastHoverHidden = hoverHidden
        }
        if !hoverHidden, lastHoverOpacity != hoverOpacity {
            hover.opacity = hoverOpacity
            lastHoverOpacity = hoverOpacity
        }
    }
    func setBackgroundPresentation(position: CGPoint, opacity: Float) {
        if lastBackgroundPosition != position {
            backgroundWrapper.position = position
            lastBackgroundPosition = position
        }
        if lastBackgroundOpacity != opacity {
            backgroundWrapper.opacity = opacity
            lastBackgroundOpacity = opacity
        }
    }

    #if os(iOS)
    /// Synchronize the baked blur layers' anchor and scale with `main.root`.
    /// Blur ladders are always snapshotted at canonical scale `1.0` so a row
    /// baked while paused (`1.0`) or playing (`0.97`) renders at the exact
    /// same size and position as `liveContent` throughout every `0.97 ↔ 1.0`
    /// transition without re-baking.
    func setBlurScalePresentation(anchorInRoot: CGPoint, scale: Double) {
        let resolvedScale = scale.isFinite ? scale : 1.0
        currentMainAnchorPoint = anchorInRoot
        currentMainScale = resolvedScale
        hasExplicitMainAnchor = true
        syncBlurLayerGeometry()
    }

    private func syncBlurLayerGeometry() {
        let bounds = root.bounds
        guard bounds.width > 0.5, bounds.height > 0.5 else { return }
        let normAnchor: CGPoint
        let pos: CGPoint
        if hasExplicitMainAnchor {
            let ax = max(0, min(1, currentMainAnchorPoint.x / bounds.width))
            let ay = max(0, min(1, currentMainAnchorPoint.y / bounds.height))
            normAnchor = CGPoint(x: ax, y: ay)
            pos = CGPoint(x: ax * bounds.width, y: ay * bounds.height)
        } else {
            normAnchor = .zero
            pos = .zero
        }
        let s = currentMainScale
        if lastBlurLayerBounds != bounds || lastBlurLayerAnchor != normAnchor || lastBlurLayerPosition != pos {
            blurBack.anchorPoint = normAnchor
            blurBack.bounds = bounds
            blurBack.position = pos
            blurOverlay.anchorPoint = normAnchor
            blurOverlay.bounds = bounds
            blurOverlay.position = pos
            lastBlurLayerBounds = bounds
            lastBlurLayerAnchor = normAnchor
            lastBlurLayerPosition = pos
        }
        if !lastBlurLayerScale.isFinite || abs(lastBlurLayerScale - s) > 0.0001 {
            let transform = abs(s - 1.0) <= 0.0001 ? CATransform3DIdentity : CATransform3DMakeScale(s, s, 1)
            blurBack.transform = transform
            blurOverlay.transform = transform
            lastBlurLayerScale = s
        }
    }
    #endif
    /// Cache a settled, inactive lyric group at the exact backing scale. The
    /// active row remains a live layer tree, while static rows can move with
    /// the window without forcing Core Animation to walk every glyph/filter
    /// layer on each display-cycle commit.
    func setRasterized(_ enabled: Bool, scale: Double) {
        let resolvedScale = max(0.5, CGFloat(scale.isFinite ? scale : 1))
        if rasterizationEnabled != enabled {
            root.shouldRasterize = enabled
            rasterizationEnabled = enabled
        }
        guard enabled, !lastRasterizationScale.isFinite || abs(lastRasterizationScale - resolvedScale) > 0.0001 else { return }
        root.rasterizationScale = resolvedScale
        lastRasterizationScale = resolvedScale
    }

    var isRasterized: Bool { rasterizationEnabled }

    func disableRasterization() {
        setRasterized(false, scale: 1)
        unbakeBlur()
    }

    func teardown() {
        unbakeBlur()
        disableRasterization()
        #if os(macOS)
        root.filters = nil
        root.compositingFilter = nil
        blurFilter = nil
        #endif
        main.discardContent()
        background?.discardContent()
        hover.removeFromSuperlayer()
        #if os(iOS)
        blurBack.removeFromSuperlayer()
        blurOverlay.removeFromSuperlayer()
        #endif
        main.root.removeFromSuperlayer()
        backgroundWrapper.removeFromSuperlayer()
        #if os(iOS)
        liveContent.removeFromSuperlayer()
        #endif
        root.sublayers?.forEach { $0.removeFromSuperlayer() }
        root.removeFromSuperlayer()
        root.contents = nil
    }

    deinit {
        teardown()
    }

    // MARK: - Baked row blur

    #if os(macOS)
    private struct BlurBakeKey: Equatable {
        let radius: Double
        let scale: Double
        let mainScale: Double
        let bounds: CGRect
        let effectiveRadius: Double
        let colorSpaceHash: UInt
    }

    private struct BakedGlyphDraw {
        let image: CGImage
        let frameInRoot: CGRect
        let color: CGColor
    }

    private static let blurBakeQueue = DispatchQueue(label: "MelismaKit.BlurBake", qos: .userInitiated)
    private var blurBakeGeneration: UInt64 = 0
    private var blurBakeWorkItem: DispatchWorkItem?
    private var pendingBlurBakeKey: BlurBakeKey?
    var isBlurBakePending: Bool { pendingBlurBakeKey != nil }

    private var bakedBlurRadius = Double.nan
    private var bakedBlurScale = Double.nan
    private var bakedBlurMainScale = Double.nan
    private var bakedBlurBounds = CGRect.zero
    private var bakedBlurHidden: [CALayer] = []
    var isBlurBaked: Bool { !bakedBlurHidden.isEmpty }

    @discardableResult
    func bakeBlur(
        radius: Double,
        scale: Double,
        renderScale: Double = 1,
        context: CIContext,
        colorSpace: CGColorSpace? = nil,
        tolerance: Double = 0.02,
        allowSynchronousSnapshot: Bool = true,
        allowOffscreenGlyphDraw: Bool = true
    ) -> Bool {
        guard radius > 0.01, scale > 0.01 else { unbakeBlur(); return false }
        let bounds = root.bounds
        guard bounds.width > 0.5, bounds.height > 0.5 else { return false }
        let mainScale = Double(main.root.transform.m11)
        let resolvedMainScale = (mainScale.isFinite && mainScale > 0.01) ? mainScale : 1.0
        if isBlurBaked,
           abs(bakedBlurRadius - radius) <= tolerance,
           abs(bakedBlurScale - scale) <= 0.0001,
           abs(bakedBlurMainScale - resolvedMainScale) <= 0.0005,
           abs(bakedBlurBounds.width - bounds.width) <= 0.5,
           abs(bakedBlurBounds.height - bounds.height) <= 0.5 {
            return false
        }
        let effectiveRadius = radius * scale
        // Size the padded canvas from exact integer pixel dimensions so the
        // Core Image crop rect is strictly integral and `contentsGravity = .resize`
        // maps every glyph back to its live coordinate with zero sub-pixel drift.
        let padPx = Int(ceil((radius * 3 + 2) * scale))
        let cropWidth = max(1, Int((bounds.width * scale).rounded()))
        let cropHeight = max(1, Int((bounds.height * scale).rounded()))
        let pixelWidth = cropWidth + padPx * 2
        let pixelHeight = cropHeight + padPx * 2
        guard pixelWidth > 0, pixelHeight > 0, pixelWidth <= 8192, pixelHeight <= 8192 else { return false }
        let scaleX = Double(cropWidth) / Double(bounds.width)
        let scaleY = Double(cropHeight) / Double(bounds.height)
        let key = BlurBakeKey(
            radius: radius,
            scale: scale,
            mainScale: resolvedMainScale,
            bounds: bounds,
            effectiveRadius: effectiveRadius,
            colorSpaceHash: colorSpace.map { CFHash($0) } ?? 0
        )
        if pendingBlurBakeKey == key { return false }
        cancelPendingBlurBake()
        // Fast path: collect immutable glyph masks + scaled frames on the main
        // thread (< 0.02 ms) so both rasterization and Core Image Gaussian blur
        // execute completely off the main thread without hitching 120 Hz frames.
        let backgroundVisible = background != nil && backgroundWrapper.opacity > 0.01
        let offscreenGlyphDraws: [BakedGlyphDraw]? = (allowOffscreenGlyphDraw && root.backgroundColor == nil && !backgroundVisible)
            ? collectScaledMainGlyphDraws(scale: resolvedMainScale)
            : nil
        let mainThreadSnapshot: CGImage?
        if offscreenGlyphDraws == nil {
            guard allowSynchronousSnapshot else { return false }
            guard let snapshotCtx = CGContext(
                data: nil,
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { return false }
            let previousHidden = bakedBlurHidden
            let previousContents = root.contents
            let previousFilters = root.filters
            let previousOpacity = root.opacity
            let previousHoverHidden = hover.isHidden
            CATransaction.begin(); CATransaction.setDisableActions(true)
            previousHidden.forEach { $0.isHidden = false }
            root.contents = nil
            root.filters = nil
            // Snapshot at full layer opacity so `root.opacity` is applied once
            // by the compositor rather than baked in and multiplied a second time.
            root.opacity = 1
            hover.isHidden = true
            snapshotCtx.translateBy(x: CGFloat(padPx), y: CGFloat(pixelHeight - padPx))
            snapshotCtx.scaleBy(x: CGFloat(scaleX), y: CGFloat(-scaleY))
            root.render(in: snapshotCtx)
            hover.isHidden = previousHoverHidden
            root.opacity = previousOpacity
            root.filters = previousFilters
            root.contents = previousContents
            previousHidden.forEach { $0.isHidden = true }
            CATransaction.commit()
            guard let image = snapshotCtx.makeImage() else { return false }
            mainThreadSnapshot = image
        } else {
            mainThreadSnapshot = nil
        }
        blurBakeGeneration &+= 1
        let generation = blurBakeGeneration
        pendingBlurBakeKey = key
        final class WeakWorkItem { weak var item: DispatchWorkItem? }
        let workItemBox = WeakWorkItem()
        let workItem = DispatchWorkItem { [weak self] in
            let cancelled = { [weak self] in
                self == nil || (workItemBox.item?.isCancelled ?? true)
            }
            if cancelled() { return }
            let snapshot: CGImage?
            if let mainThreadSnapshot {
                snapshot = mainThreadSnapshot
            } else if let draws = offscreenGlyphDraws {
                snapshot = Self.renderMacGlyphDrawsSnapshot(
                    draws: draws,
                    pixelWidth: pixelWidth,
                    pixelHeight: pixelHeight,
                    padPx: padPx,
                    scaleX: scaleX,
                    scaleY: scaleY,
                    colorSpace: colorSpace
                )
            } else {
                snapshot = nil
            }
            if cancelled() { return }
            let image: CGImage? = snapshot.flatMap {
                Self.makeBakedBlurImage(
                    snapshot: $0,
                    padPx: padPx,
                    cropWidth: cropWidth,
                    cropHeight: cropHeight,
                    effectiveRadius: effectiveRadius,
                    context: context,
                    colorSpace: colorSpace
                )
            }
            if cancelled() { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      self.blurBakeGeneration == generation,
                      self.pendingBlurBakeKey == key else { return }
                self.blurBakeWorkItem = nil
                self.pendingBlurBakeKey = nil
                guard self.root.bounds == bounds, let image else { return }
                // Atomic swap with implicit actions disabled so `main.root` never
                // cross-fades on top of the freshly installed blurred bitmap.
                CATransaction.begin(); CATransaction.setDisableActions(true)
                defer { CATransaction.commit() }
                self.root.filters = nil
                self.appliedBlur = 0
                self.bakedBlurHidden = [self.main.root, self.backgroundWrapper]
                self.bakedBlurHidden.forEach { $0.isHidden = true }
                self.root.contents = image
                self.root.contentsScale = CGFloat(scale)
                self.root.contentsGravity = .resize
                self.bakedBlurRadius = radius
                self.bakedBlurScale = scale
                self.bakedBlurMainScale = resolvedMainScale
                self.bakedBlurBounds = bounds
            }
        }
        workItemBox.item = workItem
        blurBakeWorkItem = workItem
        Self.blurBakeQueue.async(execute: workItem)
        return true
    }

    private func collectScaledMainGlyphDraws(scale s: Double) -> [BakedGlyphDraw]? {
        guard !main.words.isEmpty || !main.sublines.isEmpty else { return nil }
        let mainBounds = main.root.bounds
        let mainAnchor = main.root.anchorPoint
        let mainPos = main.root.position
        let anchorX = mainAnchor.x * mainBounds.width
        let anchorY = mainAnchor.y * mainBounds.height
        let scaleCG = CGFloat(s)
        var draws: [BakedGlyphDraw] = []
        draws.reserveCapacity(main.words.count * 2 + main.sublines.count)
        for word in main.words {
            let wordPos = word.root.position
            for glyph in word.glyphs {
                guard let color = glyph.inactiveCGColor else { return nil }
                let gw = glyph.root.bounds.width
                let gh = glyph.root.bounds.height
                let gp = glyph.root.position
                let localMinX = wordPos.x + gp.x - gw / 2
                let localMinY = wordPos.y + gp.y - gh / 2
                let rect = CGRect(
                    x: mainPos.x + (localMinX - anchorX) * scaleCG,
                    y: mainPos.y + (localMinY - anchorY) * scaleCG,
                    width: gw * scaleCG,
                    height: gh * scaleCG
                )
                draws.append(BakedGlyphDraw(image: glyph.maskImage, frameInRoot: rect, color: color))
            }
        }
        for subline in main.sublines {
            guard let color = subline.inactiveCGColor else { return nil }
            let gw = subline.root.bounds.width
            let gh = subline.root.bounds.height
            let gp = subline.root.position
            let localMinX = gp.x - gw / 2
            let localMinY = gp.y - gh / 2
            let rect = CGRect(
                x: mainPos.x + (localMinX - anchorX) * scaleCG,
                y: mainPos.y + (localMinY - anchorY) * scaleCG,
                width: gw * scaleCG,
                height: gh * scaleCG
            )
            draws.append(BakedGlyphDraw(image: subline.maskImage, frameInRoot: rect, color: color))
        }
        return draws
    }

    private static func renderMacGlyphDrawsSnapshot(
        draws: [BakedGlyphDraw],
        pixelWidth: Int,
        pixelHeight: Int,
        padPx: Int,
        scaleX: Double,
        scaleY: Double,
        colorSpace: CGColorSpace?
    ) -> CGImage? {
        guard let ctx = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        let padX = CGFloat(padPx)
        let topY = CGFloat(pixelHeight - padPx)
        let sx = CGFloat(scaleX)
        let sy = CGFloat(scaleY)
        for draw in draws {
            let r = draw.frameInRoot
            let cgRect = CGRect(
                x: padX + r.minX * sx,
                y: topY - r.maxY * sy,
                width: r.width * sx,
                height: r.height * sy
            )
            ctx.saveGState()
            ctx.clip(to: cgRect, mask: draw.image)
            ctx.setFillColor(draw.color)
            ctx.fill(cgRect)
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    private static func makeBakedBlurImage(
        snapshot: CGImage,
        padPx: Int,
        cropWidth: Int,
        cropHeight: Int,
        effectiveRadius: Double,
        context: CIContext,
        colorSpace: CGColorSpace?
    ) -> CGImage? {
        let contentBounds = CGRect(
            x: padPx,
            y: padPx,
            width: cropWidth,
            height: cropHeight
        )
        let blurred = CIImage(cgImage: snapshot)
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: effectiveRadius])
            .cropped(to: contentBounds)
        return context.createCGImage(
            blurred,
            from: contentBounds,
            format: .BGRA8,
            colorSpace: colorSpace ?? CGColorSpaceCreateDeviceRGB()
        )
    }

    private func cancelPendingBlurBake() {
        guard pendingBlurBakeKey != nil else { return }
        blurBakeGeneration &+= 1
        blurBakeWorkItem?.cancel()
        blurBakeWorkItem = nil
        pendingBlurBakeKey = nil
    }

    func unbakeBlur() {
        cancelPendingBlurBake()
        guard isBlurBaked else { return }
        bakedBlurHidden.forEach { $0.isHidden = false }
        bakedBlurHidden.removeAll(keepingCapacity: false)
        root.contents = nil
        bakedBlurRadius = .nan
        bakedBlurScale = .nan
        bakedBlurMainScale = .nan
        bakedBlurBounds = .zero
        appliedBlur = 0
    }

    func updateCompositor(_ config: LyricsConfiguration, deferSurfaceBlend: Bool = false) {
        if deferSurfaceBlend || config.appearance.compositing.channelBlend.isExplicit {
            if hasCompositingFilter || !compositorKey.isEmpty {
                root.compositingFilter = nil
                compositorKey = ""
                hasCompositingFilter = false
            }
            return
        }
        let mode = config.appearance.compositing.surfaceBlendMode
        guard mode.rawValue != compositorKey else { return }
        compositorKey = mode.rawValue
        let filter = blendFilter(mode)
        root.compositingFilter = filter
        hasCompositingFilter = filter != nil
    }
    #elseif os(iOS)
    private struct BlurBakeKey: Equatable {
        let radius: Double
        let scale: Double
        let bounds: CGRect
        let effectiveRadius: Double
        let snapshotScale: Double
        let colorSpaceHash: UInt
        let contentVariant: Int
    }

    private static let blurBakeQueue = DispatchQueue(label: "MelismaKit.BlurBake", qos: .userInitiated)
    private var blurBakeGeneration: UInt64 = 0
    private var blurBakeWorkItem: DispatchWorkItem?
    private var pendingBlurBakeKey: BlurBakeKey?
    var isBlurBakePending: Bool { pendingBlurBakeKey != nil }

    /// A settled, inactive row keeps a constant blur radius, so its blurred
    /// appearance is a fixed image. `CALayer.filters` cannot exploit that: the
    /// render server evaluates a filter chain on every composite of the layer,
    /// and `shouldRasterize` only caches the layer content *before* filters are
    /// applied. A static blurred row therefore costs a Gaussian pass on every
    /// display refresh even while the host is idle and nothing on screen
    /// changes. Rendering the row once, blurring that bitmap and installing it
    /// as the row contents yields the same pixels with no per-frame filter work.
    private static let blurLadderFractions: [Double] = [0.25, 0.56, 0.82, 1.0]
    private var bakedBlurRadius = Double.nan
    private var bakedBlurScale = Double.nan
    private var bakedBlurBounds = CGRect.zero
    private var bakedBlurContentVariant = -1
    private var bakedBlurLevels: [CGImage] = []
    private var isShowingBakedBlur = false
    private var presentedBlurRadius: Double?
    private var blurRevealStart = -Double.infinity
    private var blurRevealDuration = 0.0
    var hasBlurLadder: Bool { !bakedBlurLevels.isEmpty && bakedBlurRadius.isFinite && bakedBlurRadius > 0.01 }
    var isBlurBaked: Bool { isShowingBakedBlur && hasBlurLadder }
    func matchesBlurContentVariant(_ variant: Int) -> Bool { !hasBlurLadder || bakedBlurContentVariant == variant }
    func hasValidBlurLadder(radius: Double, scale: Double, tolerance: Double, contentVariant: Int) -> Bool {
        let bounds = root.bounds
        return hasBlurLadder
            && bakedBlurContentVariant == contentVariant
            && abs(bakedBlurRadius - radius) <= tolerance
            && abs(bakedBlurScale - scale) <= 0.0001
            && abs(bakedBlurBounds.width - bounds.width) <= 0.5
            && abs(bakedBlurBounds.height - bounds.height) <= 0.5
    }
    /// True when the baked bitmap completely replaces live glyphs on screen.
    var isLiveContentHiddenByBlur: Bool { isBlurBaked && liveContent.isHidden }
    var isBlurRevealAnimating: Bool {
        hasBlurLadder && blurRevealDuration > 0.001 && blurRevealStart.isFinite
    }

    /// `radius` is a live `CIGaussianBlur` radius, and a layer filter is measured
    /// in the backing pixels the compositor works in — not in the row's own
    /// render scale. `scale` must therefore be the display backing scale, so the
    /// snapshot reproduces "upscale to the display, then blur" exactly. Rendering
    /// at the (lower) lyrics render scale and blurring there produced a blur of
    /// `radius * backingScale / renderScale` once the bitmap was stretched to the
    /// display, and the row visibly changed sharpness every time it switched
    /// between the baked and the live path.
    /// Captures the layer tree on the main thread, then filters and materializes
    /// the bitmap on a shared utility queue. Returns true when a new bake starts.
    @discardableResult
    func bakeBlur(radius: Double, scale: Double, renderScale: Double = 1, colorSpace: CGColorSpace? = nil, tolerance: Double = 0.02, animateRevealDuration: Double = 0, now: Double? = nil, contentVariant: Int = 0) -> Bool {
        guard radius > 0.01, scale > 0.01 else { unbakeBlur(); return false }
        let bounds = root.bounds
        guard bounds.width > 0.5, bounds.height > 0.5 else { return false }
        if hasValidBlurLadder(radius: radius, scale: scale, tolerance: tolerance, contentVariant: contentVariant) {
            return false
        }
        let effectiveRadius = radius * scale
        let pad = ceil(radius * 3 + 2)
        let pixelWidth = Int(ceil((bounds.width + pad * 2) * scale))
        let pixelHeight = Int(ceil((bounds.height + pad * 2) * scale))
        guard pixelWidth > 0, pixelHeight > 0, pixelWidth <= 8192, pixelHeight <= 8192 else { return false }
        let snapshotScale = scale
        let snapshotPixelWidth = Int(ceil((bounds.width + pad * 2) * snapshotScale))
        let snapshotPixelHeight = Int(ceil((bounds.height + pad * 2) * snapshotScale))
        guard snapshotPixelWidth > 0, snapshotPixelHeight > 0 else { return false }
        let key = BlurBakeKey(
            radius: radius,
            scale: scale,
            bounds: bounds,
            effectiveRadius: effectiveRadius,
            snapshotScale: snapshotScale,
            colorSpaceHash: colorSpace.map { CFHash($0) } ?? 0,
            contentVariant: contentVariant
        )
        if pendingBlurBakeKey == key { return false }
        cancelPendingBlurBake()
        let ctxPointHeight = Double(snapshotPixelHeight) / snapshotScale
        // Fast path: collect the immutable glyph mask images + frames on the
        // main thread (< 0.02 ms) and rasterize the snapshot off the main
        // thread, eliminating the 8-18 ms CPU `CALayer.render(in:)` hitch on
        // 120 Hz frames whenever a new row enters the viewport.
        // Fall back to `root.render(in:)` only when a custom background color
        // (unit tests) or visible background chorus vocal is present.
        let backgroundVisible = background != nil && backgroundWrapper.opacity > 0.01
        let offscreenGlyphDraws = (root.backgroundColor == nil && !backgroundVisible)
            ? collectCanonicalMainGlyphDraws()
            : nil
        let mainThreadSnapshot: CGImage?
        if offscreenGlyphDraws == nil {
            guard let snapshotCtx = CGContext(
                data: nil,
                width: snapshotPixelWidth,
                height: snapshotPixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { return false }
            let previousContents = root.contents
            let previousLiveHidden = liveContent.isHidden
            let previousLiveOpacity = liveContent.opacity
            let previousBackHidden = blurBack.isHidden
            let previousOverlayHidden = blurOverlay.isHidden
            let previousHoverHidden = hover.isHidden
            let previousMainTransform = main.root.transform
            root.contents = nil
            liveContent.isHidden = false
            liveContent.opacity = 1
            blurBack.isHidden = true
            blurOverlay.isHidden = true
            hover.isHidden = true
            main.root.transform = CATransform3DIdentity
            snapshotCtx.scaleBy(x: CGFloat(snapshotScale), y: CGFloat(snapshotScale))
            snapshotCtx.translateBy(x: 0, y: CGFloat(ctxPointHeight))
            snapshotCtx.scaleBy(x: 1, y: -1)
            snapshotCtx.translateBy(x: CGFloat(pad), y: CGFloat(pad))
            root.render(in: snapshotCtx)
            main.root.transform = previousMainTransform
            root.contents = previousContents
            liveContent.isHidden = previousLiveHidden
            liveContent.opacity = previousLiveOpacity
            blurBack.isHidden = previousBackHidden
            blurOverlay.isHidden = previousOverlayHidden
            hover.isHidden = previousHoverHidden
            guard let image = snapshotCtx.makeImage() else { return false }
            mainThreadSnapshot = image
        } else {
            mainThreadSnapshot = nil
        }
        blurBakeGeneration &+= 1
        let generation = blurBakeGeneration
        pendingBlurBakeKey = key
        final class WeakWorkItem { weak var item: DispatchWorkItem? }
        let workItemBox = WeakWorkItem()
        let workItem = DispatchWorkItem { [weak self] in
            let cancelled = { [weak self] in
                self == nil || (workItemBox.item?.isCancelled ?? true)
            }
            if cancelled() { return }
            let snapshot: CGImage?
            if let mainThreadSnapshot {
                snapshot = mainThreadSnapshot
            } else if let draws = offscreenGlyphDraws {
                snapshot = Self.renderGlyphDrawsSnapshot(
                    draws: draws,
                    pixelWidth: snapshotPixelWidth,
                    pixelHeight: snapshotPixelHeight,
                    ctxPointHeight: ctxPointHeight,
                    pad: pad,
                    snapshotScale: snapshotScale,
                    colorSpace: colorSpace
                )
            } else {
                snapshot = nil
            }
            if cancelled() { return }
            let levels: [CGImage]
            if let snapshot {
                levels = Self.makeBakedBlurLadder(
                    snapshot: snapshot,
                    pixelWidth: pixelWidth,
                    pixelHeight: pixelHeight,
                    bounds: bounds,
                    pad: pad,
                    scale: scale,
                    snapshotScale: snapshotScale,
                    effectiveRadius: effectiveRadius,
                    colorSpace: colorSpace,
                    isCancelled: cancelled
                )
            } else {
                levels = []
            }
            if cancelled() { return }
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      self.blurBakeGeneration == generation,
                      self.pendingBlurBakeKey == key else { return }
                self.blurBakeWorkItem = nil
                self.pendingBlurBakeKey = nil
                guard self.root.bounds == bounds, !levels.isEmpty else { return }
                let hadPreviousBake = self.isShowingBakedBlur
                CATransaction.begin(); CATransaction.setDisableActions(true)
                defer { CATransaction.commit() }
                self.bakedBlurLevels = levels
                self.bakedBlurRadius = radius
                self.bakedBlurScale = scale
                self.bakedBlurBounds = bounds
                self.bakedBlurContentVariant = contentVariant
                self.root.contentsScale = CGFloat(scale)
                self.root.contentsGravity = .resize
                self.blurBack.contentsScale = CGFloat(scale)
                self.blurOverlay.contentsScale = CGFloat(scale)
                self.syncBlurLayerGeometry()
                let activeRadius = self.presentedBlurRadius ?? radius
                if !hadPreviousBake, animateRevealDuration > 0.01, let revealStart = now {
                    // Start a smooth visual reveal across the 4-stage ladder so
                    // rows that waited for exitFade do not pop straight to full blur.
                    self.blurRevealStart = revealStart
                    self.blurRevealDuration = animateRevealDuration
                    self.applyBlurPresentation(radius: activeRadius, now: revealStart)
                } else {
                    self.blurRevealStart = -Double.infinity
                    self.blurRevealDuration = 0
                    self.applyBlurPresentation(radius: activeRadius, now: now)
                }
            }
        }
        workItemBox.item = workItem
        blurBakeWorkItem = workItem
        Self.blurBakeQueue.async(execute: workItem)
        return true
    }

    private func setRootContents(_ image: CGImage?) {
        let id = image.map(ObjectIdentifier.init)
        guard lastRootContentsID != id else { return }
        root.contents = image
        lastRootContentsID = id
    }

    private func setLivePresentation(hidden: Bool, opacity: Float) {
        if lastLiveHidden != hidden {
            liveContent.isHidden = hidden
            lastLiveHidden = hidden
        }
        if !hidden, lastLiveOpacity.map({ abs($0 - opacity) > 0.0005 }) ?? true {
            liveContent.opacity = opacity
            lastLiveOpacity = opacity
        } else if hidden, lastLiveOpacity != 0 {
            liveContent.opacity = 0
            lastLiveOpacity = 0
        }
    }

    private func setBlurBackPresentation(hidden: Bool, contents: CGImage?, opacity: Float) {
        if lastBackHidden != hidden {
            blurBack.isHidden = hidden
            lastBackHidden = hidden
        }
        let id = contents.map(ObjectIdentifier.init)
        if lastBackContentsID != id {
            blurBack.contents = contents
            lastBackContentsID = id
        }
        let resolvedOpacity: Float = hidden ? 0 : opacity
        if lastBackOpacity.map({ abs($0 - resolvedOpacity) > 0.0005 }) ?? true {
            blurBack.opacity = resolvedOpacity
            lastBackOpacity = resolvedOpacity
        }
    }

    private func setBlurOverlayPresentation(hidden: Bool, contents: CGImage?, opacity: Float) {
        if lastOverlayHidden != hidden {
            blurOverlay.isHidden = hidden
            lastOverlayHidden = hidden
        }
        let id = contents.map(ObjectIdentifier.init)
        if lastOverlayContentsID != id {
            blurOverlay.contents = contents
            lastOverlayContentsID = id
        }
        let resolvedOpacity: Float = hidden ? 0 : opacity
        if lastOverlayOpacity.map({ abs($0 - resolvedOpacity) > 0.0005 }) ?? true {
            blurOverlay.opacity = resolvedOpacity
            lastOverlayOpacity = resolvedOpacity
        }
    }

    /// Drive the 4-stage progressive blur ladder at the current animated radius,
    /// producing real intermediate optical blur levels on iOS without private
    /// `CAFilter` APIs.
    func updateBlurPresentation(radius: Double, now: Double) {
        let clamped = radius.isFinite ? max(0, radius) : 0
        presentedBlurRadius = clamped
        guard hasBlurLadder else { return }
        applyBlurPresentation(radius: clamped, now: now)
    }

    private func applyBlurPresentation(radius: Double, now: Double?) {
        guard hasBlurLadder else { return }
        let levels = bakedBlurLevels
        let fractions = Self.blurLadderFractions
        let count = min(levels.count, fractions.count)
        guard count > 0 else { return }
        var progress = Curves.clamp(radius / max(0.01, bakedBlurRadius))
        if blurRevealDuration > 0.001, let now, blurRevealStart.isFinite {
            let elapsed = max(0, now - blurRevealStart)
            let revealFraction = Curves.easeOut.value(at: Curves.clamp(elapsed / blurRevealDuration))
            if elapsed >= blurRevealDuration {
                blurRevealStart = -Double.infinity
                blurRevealDuration = 0
            } else {
                progress = min(progress, max(0.02, revealFraction))
            }
        }
        if progress <= 0.001 {
            isShowingBakedBlur = false
            setLivePresentation(hidden: false, opacity: 1)
            setRootContents(nil)
            setBlurBackPresentation(hidden: true, contents: nil, opacity: 0)
            setBlurOverlayPresentation(hidden: true, contents: nil, opacity: 0)
            return
        }
        isShowingBakedBlur = true
        syncBlurLayerGeometry()
        let isIdentityScale = abs(currentMainScale - 1.0) <= 0.0005
        func applySettledTier(_ image: CGImage) {
            setLivePresentation(hidden: true, opacity: 0)
            if isIdentityScale {
                setRootContents(image)
                setBlurBackPresentation(hidden: true, contents: nil, opacity: 0)
            } else {
                // Keep scaled single-tier rows on `blurBack`, which shares the
                // exact anchor and scale transform of `main.root`.
                setRootContents(nil)
                setBlurBackPresentation(hidden: false, contents: image, opacity: 1)
            }
            setBlurOverlayPresentation(hidden: true, contents: nil, opacity: 0)
        }
        // Snap cleanly to a single settled bitmap whenever we sit on one of the
        // authored blur tier stops (+1, +2/-1, +3+) so all rows share identical
        // brightness and pay zero multi-layer compositing cost.
        for k in 0..<count where abs(progress - fractions[k]) <= 0.008 {
            applySettledTier(levels[k])
            return
        }
        if progress >= fractions[count - 1] {
            applySettledTier(levels[count - 1])
            return
        }
        var segment = 0
        while segment < count - 1 && progress >= fractions[segment] {
            segment += 1
        }
        let lowFraction = segment == 0 ? 0.0 : fractions[segment - 1]
        let highFraction = fractions[segment]
        let t = Curves.clamp((progress - lowFraction) / max(0.0001, highFraction - lowFraction))
        // Compensate Porter-Duff source-over compositing of two translucent
        // layers (alpha ~0.30) so combined brightness stays constant across
        // every cross-fade segment instead of pulsing bright at t -> 1.
        let backOpacity = Float(Curves.clamp((1 - t) / (1 - 0.30 * t)))
        let frontOpacity = Float(t)
        setRootContents(nil)
        if segment == 0 {
            setLivePresentation(hidden: false, opacity: backOpacity)
            setBlurBackPresentation(hidden: true, contents: nil, opacity: 0)
            setBlurOverlayPresentation(hidden: false, contents: levels[0], opacity: frontOpacity)
        } else {
            setLivePresentation(hidden: true, opacity: 0)
            setBlurBackPresentation(hidden: false, contents: levels[segment - 1], opacity: backOpacity)
            setBlurOverlayPresentation(hidden: false, contents: levels[segment], opacity: frontOpacity)
        }
    }

    private struct BakedGlyphDraw {
        let image: CGImage
        let frameInRoot: CGRect
        let color: CGColor
    }

    /// Collect each glyph's cached mask image, canonical (scale 1.0) frame in
    /// `root`, and settled inactive ink color on the main thread so the entire
    /// bitmap draw + vImage blur ladder can run off the main thread.
    private func collectCanonicalMainGlyphDraws() -> [BakedGlyphDraw]? {
        guard !main.words.isEmpty || !main.sublines.isEmpty else { return nil }
        let mainBounds = main.root.bounds
        let mainAnchor = main.root.anchorPoint
        let mainPos = main.root.position
        let mainOrigin = CGPoint(
            x: mainPos.x - mainAnchor.x * mainBounds.width,
            y: mainPos.y - mainAnchor.y * mainBounds.height
        )
        var draws: [BakedGlyphDraw] = []
        draws.reserveCapacity(main.words.count * 2 + main.sublines.count)
        for word in main.words {
            let wordPos = word.root.position
            for glyph in word.glyphs {
                guard let color = glyph.inactiveCGColor else { return nil }
                let gw = glyph.root.bounds.width
                let gh = glyph.root.bounds.height
                let gp = glyph.root.position
                let rect = CGRect(
                    x: mainOrigin.x + wordPos.x + gp.x - gw / 2,
                    y: mainOrigin.y + wordPos.y + gp.y - gh / 2,
                    width: gw,
                    height: gh
                )
                draws.append(BakedGlyphDraw(image: glyph.maskImage, frameInRoot: rect, color: color))
            }
        }
        for subline in main.sublines {
            guard let color = subline.inactiveCGColor else { return nil }
            let gw = subline.root.bounds.width
            let gh = subline.root.bounds.height
            let gp = subline.root.position
            let rect = CGRect(
                x: mainOrigin.x + gp.x - gw / 2,
                y: mainOrigin.y + gp.y - gh / 2,
                width: gw,
                height: gh
            )
            draws.append(BakedGlyphDraw(image: subline.maskImage, frameInRoot: rect, color: color))
        }
        return draws
    }

    private static func renderGlyphDrawsSnapshot(
        draws: [BakedGlyphDraw],
        pixelWidth: Int,
        pixelHeight: Int,
        ctxPointHeight: Double,
        pad: Double,
        snapshotScale: Double,
        colorSpace: CGColorSpace?
    ) -> CGImage? {
        guard let ctx = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        ctx.scaleBy(x: CGFloat(snapshotScale), y: CGFloat(snapshotScale))
        // `CGContext.clip(to:mask:)` expects standard bottom-up coordinates so
        // top-down `maskImage` renders right-side up.
        for draw in draws {
            let r = draw.frameInRoot
            let cgRect = CGRect(
                x: CGFloat(pad) + r.minX,
                y: CGFloat(ctxPointHeight) - (CGFloat(pad) + r.maxY),
                width: r.width,
                height: r.height
            )
            ctx.saveGState()
            ctx.clip(to: cgRect, mask: draw.image)
            ctx.setFillColor(draw.color)
            ctx.fill(cgRect)
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    private static func makeBakedBlurLadder(
        snapshot: CGImage,
        pixelWidth: Int,
        pixelHeight: Int,
        bounds: CGRect,
        pad: Double,
        scale: Double,
        snapshotScale: Double,
        effectiveRadius: Double,
        colorSpace: CGColorSpace?,
        isCancelled: () -> Bool = { false }
    ) -> [CGImage] {
        // Keep the compositor's magnification: content rasterized at the
        // lyrics render scale is upscaled to the display with bilinear
        // interpolation before the blur is applied.
        var current = snapshot
        if abs(snapshotScale - scale) > 0.001 {
            guard let upscaleCtx = CGContext(
                data: nil,
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ) else { return [] }
            upscaleCtx.interpolationQuality = .medium
            upscaleCtx.draw(snapshot, in: CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight)))
            guard let upscaled = upscaleCtx.makeImage() else { return [] }
            current = upscaled
        }
        // `inputRadius` is measured in backing pixels. Blur with padding in
        // place, then crop each progressive stage onto the exact top-down row
        // bounds (`CGImage.cropping(to:)` uses top-left origin).
        let padPixels = pad * scale
        let pixelBounds = CGRect(
            x: padPixels,
            y: padPixels,
            width: bounds.width * scale,
            height: bounds.height * scale
        ).integral
        var levels: [CGImage] = []
        levels.reserveCapacity(blurLadderFractions.count)
        var previousSigma = 0.0
        for fraction in blurLadderFractions {
            if isCancelled() { return [] }
            let targetSigma = effectiveRadius * fraction
            let deltaSigma = sqrt(max(0, targetSigma * targetSigma - previousSigma * previousSigma))
            if deltaSigma > 0.01, let blurred = gaussianApproximation(current, sigma: deltaSigma) {
                current = blurred
            }
            previousSigma = targetSigma
            if let cropped = current.cropping(to: pixelBounds) {
                levels.append(cropped)
            }
        }
        return levels
    }

    /// A Gaussian blur of standard deviation `sigma` pixels, built from three
    /// box blurs. `sigma` matches `CIGaussianBlur`'s `inputRadius`, so the
    /// softness equals the macOS MelismaKit live filter at the same radius.
    static func gaussianApproximation(_ image: CGImage, sigma: Double) -> CGImage? {
        guard sigma > 0.01 else { return image }
        guard let format = vImage_CGImageFormat(
            bitsPerComponent: 8, bitsPerPixel: 32,
            colorSpace: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        ), var source = try? vImage_Buffer(cgImage: image, format: format) else { return nil }
        defer { source.free() }
        guard var target = try? vImage_Buffer(width: Int(source.width), height: Int(source.height), bitsPerPixel: 32) else { return nil }
        defer { target.free() }
        // Box widths whose three passes have variance sigma² (Kutskir).
        let passes = 3.0
        let ideal = (12 * sigma * sigma / passes + 1).squareRoot()
        var lower = Int(ideal.rounded(.down)); if lower % 2 == 0 { lower -= 1 }
        lower = max(1, lower)
        let upper = lower + 2
        let lowerCount = ((12 * sigma * sigma - passes * Double(lower * lower) - 4 * passes * Double(lower) - 3 * passes)
            / Double(-4 * lower - 4)).rounded()
        for pass in 0..<3 {
            let size = UInt32(Double(pass) < lowerCount ? lower : upper)
            let error: vImage_Error = pass % 2 == 0
                ? vImageBoxConvolve_ARGB8888(&source, &target, nil, 0, 0, size, size, nil, vImage_Flags(kvImageEdgeExtend))
                : vImageBoxConvolve_ARGB8888(&target, &source, nil, 0, 0, size, size, nil, vImage_Flags(kvImageEdgeExtend))
            guard error == kvImageNoError else { return nil }
        }
        // Three passes end in `target`.
        return try? target.createCGImage(format: format)
    }

    private func cancelPendingBlurBake() {
        guard pendingBlurBakeKey != nil else { return }
        blurBakeGeneration &+= 1
        blurBakeWorkItem?.cancel()
        blurBakeWorkItem = nil
        pendingBlurBakeKey = nil
    }

    /// The cross-fade between blur states, standing in for the live filter
    /// ramp the macOS MelismaKit animates over `blurTransition`.
    private static func bakeTransition() -> CATransition {
        let transition = CATransition()
        transition.type = .fade
        transition.duration = 0.2
        transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
        return transition
    }

    /// Hide the baked blur layers while keeping the canonical-scale blur ladder
    /// warm for visible rows (for example while a row is actively singing or
    /// during manual scroll browsing). When that row exits focus, it can begin
    /// blurring immediately on frame 0 without waiting for a fresh bake.
    func hideBlurPresentation() {
        cancelPendingBlurBake()
        let wasShowing = isShowingBakedBlur
        isShowingBakedBlur = false
        presentedBlurRadius = nil
        blurRevealStart = -Double.infinity
        blurRevealDuration = 0
        guard wasShowing || root.contents != nil || !blurBack.isHidden || !blurOverlay.isHidden || liveContent.isHidden else { return }
        root.removeAnimation(forKey: "melismakit.blurBake")
        setLivePresentation(hidden: false, opacity: 1)
        setBlurBackPresentation(hidden: true, contents: nil, opacity: 0)
        setBlurOverlayPresentation(hidden: true, contents: nil, opacity: 0)
        setRootContents(nil)
    }

    func unbakeBlur() {
        cancelPendingBlurBake()
        let wasShowing = isShowingBakedBlur
        isShowingBakedBlur = false
        presentedBlurRadius = nil
        blurRevealStart = -Double.infinity
        blurRevealDuration = 0
        bakedBlurLevels.removeAll(keepingCapacity: false)
        bakedBlurRadius = .nan
        bakedBlurScale = .nan
        bakedBlurBounds = .zero
        bakedBlurContentVariant = -1
        guard wasShowing || root.contents != nil || !blurBack.isHidden || !blurOverlay.isHidden || liveContent.isHidden else { return }
        root.removeAnimation(forKey: "melismakit.blurBake")
        setLivePresentation(hidden: false, opacity: 1)
        setBlurBackPresentation(hidden: true, contents: nil, opacity: 0)
        setBlurOverlayPresentation(hidden: true, contents: nil, opacity: 0)
        setRootContents(nil)
    }
    /// iOS ignores `compositingFilter`; rows composite with normal blending.
    func updateCompositor(_ config: LyricsConfiguration, deferSurfaceBlend: Bool = false) {}
    #endif
    /// `preserveWordMotion` is for a content change at the same width (a
    /// sub-line switched on or off): words glide to their new places, new
    /// glyphs fade in and dropped ones fade out. A width change keeps the
    /// plain reflow, where glyphs start at their final positions.
    func reflow(_ layout: GroupTextLayout, cache: GlyphCache, scale: Double, config: LyricsConfiguration, now: Double, preserveWordMotion: Bool = false) {
        disableRasterization()
        let oldMain = main, oldBG = background
        main = LineLayers(layout.main,cache:cache,scale:scale,config:config,previous:oldMain,now:now,buildContent:!oldMain.words.isEmpty,preserveWordMotion:preserveWordMotion)
        background = layout.background.map { LineLayers($0,cache:cache,scale:scale,config:config,previous:oldBG,now:now,buildContent:!(oldBG?.words.isEmpty ?? true),preserveWordMotion:preserveWordMotion) }
        #if os(macOS)
        let mainContainer = root
        #elseif os(iOS)
        let mainContainer = liveContent
        #endif
        if preserveWordMotion {
            fadeOut(oldMain.detachOrphans(continuedBy: main), into: mainContainer)
            if let oldBG { fadeOut(oldBG.detachOrphans(continuedBy: background), into: backgroundWrapper) }
        }
        oldMain.discardContent()
        oldBG?.discardContent()
        oldMain.root.removeFromSuperlayer(); oldBG?.root.removeFromSuperlayer()
        mainContainer.addSublayer(main.root); if let background { backgroundWrapper.addSublayer(background.root) }
        self.layout = layout; isReflowing = true; reflowTarget = nil
    }
    /// Re-parents outgoing glyphs at their current place and fades them out.
    private func fadeOut(_ glyphs: [GlyphLayers], into container: CALayer) {
        guard !glyphs.isEmpty else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for glyph in glyphs {
            let layer = glyph.root
            let position = layer.superlayer.map { $0.convert(layer.position, to: container) } ?? layer.position
            layer.removeFromSuperlayer()
            layer.position = position
            container.addSublayer(layer)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1; fade.toValue = 0
            fade.duration = contentToggleFadeDuration
            fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
            layer.opacity = 0
            layer.add(fade, forKey: "contentToggleFade")
        }
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + contentToggleFadeDuration + 0.05) {
            glyphs.forEach { $0.teardown() }
        }
    }
    func settled(_ time: Double) -> Bool {
        bakedContentIsStatic(time) && y.settled(time) && opacity.settled(time) && blur.settled(time)
    }

    /// Everything a baked bitmap actually freezes: the line's own position and
    /// scale inside the row box, its glyph positions and masks, and the exit
    /// fall. The row box itself (`root.position`/`root.bounds`) and
    /// `root.opacity` stay live, so scrolling the stack and fading the row do
    /// not require a new snapshot — only a change inside the box does.
    ///
    /// The blur radius is excluded on purpose. A blurred row is always rendered
    /// from its bitmap and gets its radius from a re-bake, so the blur ramp must
    /// not disqualify a row from being snapshotted; otherwise every focus change
    /// would hand the row back to a live filter.
    func bakedContentIsStatic(_ time: Double) -> Bool {
        #if os(macOS)
        return scale.settled(time) && reveal.settled(time) && main.settled(time)
            && (background?.settled(time) ?? true)
            && (exitTime.map { time-$0>lyricLineFallDuration } ?? true)
        #elseif os(iOS)
        // Blur ladders are snapshotted at canonical scale 1.0 and scaled live on
        // GPU via `setBlurScalePresentation`, so baking no longer needs to stall
        // waiting for the 0.97 <-> 1.0 scale spring to settle.
        return reveal.settled(time) && main.settled(time)
            && (background?.settled(time) ?? true)
        #endif
    }
}
