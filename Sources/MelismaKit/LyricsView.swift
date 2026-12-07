// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

#if os(macOS)
import AppKit
import CoreImage
#elseif os(iOS)
import UIKit
#endif
import QuartzCore

public struct LyricsGroupFrame: Codable, Sendable {
    public var index: Int
    public var y: Double
    public var height: Double
    public var scale: Double
    public var backgroundScale: Double
    public var backgroundSlide: Double
    public var opacity: Double
    public var blur: Double
    public var active: Bool
    public var maskPosition: Double
}

/// Deterministic presentation state for the three-dot interlude marker.
/// Keeping the geometry in the frame lets the native surface be verified
/// without reaching into its private CALayer tree.
public struct LyricsInterludeFrame: Codable, Sendable, Equatable {
    public var anchor: Int
    public var range: LyricRange
    /// Unscaled layer leading edge. The renderer compensates for the centered
    /// transform so this edge meets the lyric leading edge at peak breathing.
    public var x: Double
    /// Unscaled layer center y, halfway between adjacent lyric rows.
    public var y: Double
    public var width: Double
    public var height: Double
    public var scale: Double
    public var opacity: Double
    public var walk: [Double]
}

public struct LyricsFrame: Codable, Sendable {
    public var timeline: LyricsTimelineSnapshot
    public var groups: [LyricsGroupFrame]
    public var interlude: LyricsInterludeFrame?
    public var following: Bool
    public var glyphCacheBytes: Int
    public var glyphCacheMisses: Int
    public var layoutCount: Int
    public var renderMilliseconds: Double
}

@MainActor private final class DisplayTarget: NSObject {
    weak var view: LyricsView?
    @objc func tick(_ link: CADisplayLink) { view?.displayTick() }
}

#if os(iOS)
/// Long-press menu for a lyric row. A separate object keeps the UIKit delegate
/// conformance out of `LyricsView`'s public interface.
@MainActor private final class LyricsContextMenuDelegate: NSObject, UIContextMenuInteractionDelegate {
    weak var view: LyricsView?
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard view?.onLongPress == nil,
              let elements = view?.contextMenuElements(at: location), !elements.isEmpty else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            UIMenu(children: elements)
        }
    }
}
#endif

private enum LyricsEntryAnimation: Equatable {
    case load
    case wake
}

/// Some Apple/AMLL exports declare word timing but wrap an entire lyric line
/// in one timed span. There is no authored word boundary to render, but
/// keeping the line in the line-timed layout makes its vertical float move as
/// one block. In that narrow case the layout engine may distribute the single
/// span across its visible tokens for presentation only. The document's source
/// ranges and seek semantics remain untouched.
func usesVisualWordTiming(_ line: LyricLine, document: LyricsDocument) -> Bool {
    if line.hasEffectiveWordTiming { return true }
    guard document.timingMode == .word,
          line.isWordTimed,
          line.words.count == 1,
          let text = line.words.first?.text else { return false }
    return text.lazy.filter { !$0.isWhitespace }.count > 1
}

/// A reusable TTML-only, layer-backed native surface. The host owns playback and seek.
@MainActor public final class LyricsView: MelismaPlatformView {
    public var configuration = LyricsConfiguration() {
        didSet {
            guard configuration != oldValue else { return }
            cache.budget = configuration.cacheBudgetBytes
            groups.forEach { $0.disableRasterization() }
            if configuration.timing != oldValue.timing || configuration.profile != oldValue.profile || configuration.preserveCompletedHighlight != oldValue.preserveCompletedHighlight { rebuildTimeline() }
            let c = configuration, o = oldValue
            if c.fontName != o.fontName || c.fontNameCJK != o.fontNameCJK || c.fontSize != o.fontSize || c.fontWeight != o.fontWeight
                || c.translationFontName != o.translationFontName || c.translationFontSize != o.translationFontSize
                || c.translationFontWeight != o.translationFontWeight || c.showTranslation != o.showTranslation
                || c.showRuby != o.showRuby || c.showRomanization != o.showRomanization
                || c.translationLanguage != o.translationLanguage || c.romanizationLanguage != o.romanizationLanguage
                || c.surface != o.surface || c.emphasis != o.emphasis || c.obscenity != o.obscenity
                || c.maskCharacter != o.maskCharacter || c.wordFadeWidth != o.wordFadeWidth
                || c.horizontalPadding != o.horizontalPadding || c.lineWrapping != o.lineWrapping {
                layoutDirty = true
                // Switching a sub-line on or off changes content, not geometry:
                // the next reflow animates words to their new places.
                contentToggleReflowPending = c.showTranslation != o.showTranslation
                    || c.showRomanization != o.showRomanization || c.showRuby != o.showRuby
            }
            wake()
        }
    }
    public var onSeek: ((Double)->Void)?
    public var onFrame: ((LyricsFrame)->Void)?
    /// Reports user-initiated manual scroll gestures (phase, signed delta, and
    /// offset) so hosts can hide/reveal overlays in sync with scroll direction.
    public var onUserScroll: ((LyricsScrollEvent) -> Void)?
    /// Handles a long press on a lyric row directly (for example to open a
    /// host lyric-sharing sheet). When set on iOS, suppresses the built-in copy
    /// context menu.
    public var onLongPress: ((LyricsLongPressEvent) -> Void)? {
        didSet {
            #if os(iOS)
            longPressRecognizer?.isEnabled = onLongPress != nil
            #endif
        }
    }
    public private(set) var document: LyricsDocument?
    public private(set) var lastFrame: LyricsFrame?
    public var automaticDisplayUpdates = true { didSet { wake() } }
    /// True while a host overlay owns the pointer above the lyric surface.
    /// The gate is persistent; clearing hover once is not enough because the
    /// next mouse-moved event can otherwise re-enable it.
    public private(set) var isPointerInteractionSuppressed = false
    /// Whether a window-backed display loop is currently installed.
    /// Hosts can use this to verify that a visible surface actually advances
    /// between sparse playback snapshots without exposing the display link.
    public var isDisplayUpdateRunning: Bool { displayLink != nil }
    #if os(macOS)
    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }
    #endif
    /// Title of the built-in item that copies the clicked or pressed row.
    public var copyLyricsMenuTitle = "Copy lyrics"
    /// Host items appended to the context menu anywhere in the lyric
    /// column, including whitespace between rows. Called each time the menu
    /// opens.
    public var contextMenuItems: (() -> [MelismaPlatformMenuItem])?
    public var isFollowing: Bool { !interaction.suspended }
    public var diagnosticTimings: [LyricGroup] { prepared.map { LyricGroup(main:$0.main,background:$0.background) } }
    /// Internal rendering probe used by regression tests. The public frame
    /// intentionally exposes only timing/geometry, while this verifies that
    /// a cleared interlude marker is actually made visible after a reload.
    var areInterludeDotLayersVisible: Bool {
        !dots.isHidden && dotLayers.count == 3 && dotLayers.allSatisfy { !$0.isHidden }
    }
    var glyphContentGroupIndices: [Int] {
        groups.filter { !$0.main.words.isEmpty }.map(\.index)
    }
    /// Rendering probes for the iOS bake and shadow-glow paths.
    var blurBakedGroupIndices: [Int] {
        groups.filter { $0.isBlurBaked && !$0.active }.map(\.index)
    }
    var hasPendingBlurBake: Bool {
        groups.contains(where: \.isBlurBakePending)
    }
    #if os(iOS)
    var shadowGlowGlyphCount: Int {
        groups.reduce(0) { count, group in
            count + group.main.words.reduce(0) { $0 + $1.glyphs.filter { $0.glow.shadowPath != nil && $0.glow.opacity > 0 }.count }
        }
    }
    #endif

    private var prepared: [PreparedGroup] = []
    private var preparedIsDuet: [Bool] = []
    private var preparedBackgroundFirst: [Bool] = []
    private var timeline = LyricsTimeline(bounds:[],profile:.currentPlayer)
    private var clock = LyricsClock()
    private var interaction = LyricsInteraction()
    private let layoutEngine = TextLayoutEngine(), cache = GlyphCache()
    #if os(macOS)
    // A context keeps its compiled GPU programs, and the driver keeps them for the
    // process; surfaces are rebuilt often, so all views share one context.
    private static let sharedImageContext = CIContext(options:[.cacheIntermediates:false])
    private let imageContext = LyricsView.sharedImageContext
    #endif
    private var groups: [GroupLayers] = []
    private let content = CALayer(), dots = CALayer(), bottom = CATextLayer()
    private var dotLayers: [CALayer] = []
    private var displayLink: CADisplayLink?
    private let displayTarget = DisplayTarget()
    private var observations: [NSObjectProtocol] = []
    private var layoutDirty = true
    private var lastSize = CGSize.zero
    private var lastScale = 0.0
    /// Drain expensive text shaping in small display-frame batches during a
    /// live resize. Existing group layouts remain valid until their queued
    /// replacement is ready, so the main actor never stalls on a whole song.
    private var pendingReflowIndices: [Int] = []
    private var pendingReflowCursor = 0
    private var reflowInProgress = false
    private var contentToggleReflowPending = false
    /// The current reflow generation glides words instead of placing them.
    private var reflowAnimatesContent = false
    private let reflowBatchLimit = 4
    private let reflowFrameBudget: Double = 0.004
    private var previousHost: Double?
    private var seekPending = true
    private var pendingSeekMotion: LyricsSeekMotion = .immediate
    private var cascadeUntil = 0.0
    private var followPending = false
    private var hoverInside = false
    #if os(iOS)
    private var panTranslation = 0.0
    private var flingVelocity = 0.0
    private var flingLastHost: Double?
    private let contextMenuDelegate = LyricsContextMenuDelegate()
    private var longPressRecognizer: UILongPressGestureRecognizer?
    #endif
    private var clearUntil = -Double.infinity
    private var hoveredIndex: Int?
    private var pressedIndex: Int?
    private var tapFlashIndex: Int?
    private var tapFlashStart = -Double.infinity
    private static let tapFlashHoldDuration = 0.14
    private static let tapFlashFadeDuration = 0.28
    private static let tapHighlightMaxOpacity: Float = 0.14
    private var gapIdentity: LyricInterlude?
    private var gapEntrance = 0.0
    /// Highest media position rendered for the current interlude.  Playback
    /// snapshots can arrive out of order (especially while switching tracks
    /// or completing a seek); keeping the marker's own clock monotonic mirrors
    /// AMLL's delta-driven InterludeDots and prevents a second scale-in.
    private var gapLastMedia = -Double.infinity
    private var lastFocus = -1
    private var lastFocusedInterlude = false
    private var postInterludeFocusIndex: Int?
    private var lastFocusTime: Double?
    /// A document load starts rows below the viewport. A surface that was
    /// hidden and becomes visible again uses the separate gather animation so
    /// the current row stays anchored while its neighbours close in around it.
    private var pendingEntryAnimation: LyricsEntryAnimation?
    private var runningEntryAnimation: LyricsEntryAnimation?
    /// Keep the entry solver as the owner for a short handoff after it
    /// settles. Replacing it immediately with the normal focus solver can
    /// expose a one-frame jump when the entry spring returns from overshoot.
    private var entryAnimationHandoffUntil = 0.0
    private var rendering = false
    private var scrollBoundary = (min: 0.0, max: 0.0)
    // Debug-only: halt the display link on the exact frame a row flips between
    // the baked and the live blur path, so the switch-instant state can be
    // screenshotted. `KMGCCC_LYRICS_HALT=unbake` halts when a row stops being
    // baked (live path takes over); `KMGCCC_LYRICS_HALT=bake` halts when a row
    // becomes baked. Remove together with this comment once the parity work is
    // done.
    private static let parityDebugEnabled = ProcessInfo.processInfo.environment["KMGCCC_PARITY_DEBUG"] == "1"
    private static let haltSwitch = ProcessInfo.processInfo.environment["KMGCCC_LYRICS_HALT"] ?? ""
    private static let haltAfterSec = Double(ProcessInfo.processInfo.environment["KMGCCC_LYRICS_HALT_AFTER"] ?? "") ?? 0
    private var haltBakedState: [Int: Bool] = [:]
    private var haltPlayStart: Double = .infinity
    // These layers are touched from the display link, but most of their
    // presentation values are static between a resize/configuration change.
    // Avoid re-submitting identical values to Core Animation: the lyric tree
    // shares the window's transaction and redundant setters can invalidate
    // unrelated surfaces while the window is being dragged or scrolled.
    private var lastContentFrame: CGRect?
    private var lastBackdropColor: LyricsColor?
    private var hasAppliedBackdropColor = false
    private var lastContentOpacity: Double?
    private var lastBottomText: String?
    private var lastBottomFontSize: CGFloat?
    private var lastBottomContentsScale: CGFloat?
    private var lastBottomFrame: CGRect?
    private var dotsHidden: Bool?

    private var entryPositionSpring: SpringParameters {
        // Entry motion must retain a real under-damped position solver. A
        // critically damped fallback makes the load animation look like a
        // linear translation and removes the requested settle-back motion.
        configuration.effectivePositionSpring
    }

    /// The interlude marker occupies a real layout slot, rather than being
    /// placed at the midpoint between two already-laid-out rows. Keeping the
    /// marker's box and its edge margin in one place prevents the dot layer
    /// from overlapping the first lyric when font metrics or alignment change.
    private var interludeMarkerHeight: Double {
        let size = configuration.fontSize.isFinite ? configuration.fontSize : 38
        return max(10, size)
    }

    private var interludeMarkerMargin: Double {
        interludeMarkerHeight * 0.4
    }

    private var interludeSlotHeight: Double {
        interludeMarkerHeight + interludeMarkerMargin * 2
    }

    private var entryScaleSpring: SpringParameters {
        SpringParameters(mass: 1, damping: 24, stiffness: 150, soft: true)
    }

    public override init(frame frameRect: CGRect) { super.init(frame:frameRect); setUp() }
    public required init?(coder: NSCoder) { super.init(coder:coder); setUp() }
    private func setUp() {
        cache.budget = configuration.cacheBudgetBytes
        #if os(macOS)
        wantsLayer = true
        layerUsesCoreImageFilters = true
        #endif
        hostLayer.masksToBounds = true; hostLayer.addSublayer(content)
        content.anchorPoint = .zero
        #if os(iOS)
        content.allowsGroupOpacity = false
        #endif
        content.addSublayer(dots); content.addSublayer(bottom)
        // Keep the interlude indicator's transform centered so its entrance,
        // breathing and exit scaling never pull it toward the leading edge.
        dots.anchorPoint = CGPoint(x:0.5,y:0.5)
        for _ in 0..<3 { let dot = CALayer(); dot.backgroundColor = PlatformColor.white(); dots.addSublayer(dot); dotLayers.append(dot) }
        setDotsHidden(true)
        bottom.alignmentMode = .center; bottom.foregroundColor = PlatformColor.white(alpha:0.3)
        displayTarget.view = self
        #if os(macOS)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Lyrics")
        #elseif os(iOS)
        isAccessibilityElement = true; accessibilityLabel = "Lyrics"
        isOpaque = false; backgroundColor = .clear
        installTouchInteraction()
        #endif
    }
    /// The view's backing layer, which always exists once `setUp` has run.
    private var hostLayer: CALayer {
        #if os(macOS)
        if let layer { return layer }
        wantsLayer = true
        return layer!
        #elseif os(iOS)
        return layer
        #endif
    }
    deinit {
        displayLink?.invalidate()
        observations.forEach(NotificationCenter.default.removeObserver)
        groups.forEach { $0.teardown() }
        groups.removeAll()
        cache.removeAll()
        layoutEngine.clear()
    }

    /// Parsing succeeds before the previous document/surface is changed.
    public func load(ttml data: Data, time: Double = 0, playing: Bool = false, hostTime: Double = CACurrentMediaTime()) throws {
        let decoded = try TTMLDecoder().decode(data)
        install(document: decoded, time: time, playing: playing, hostTime: hostTime)
    }

    /// Install a document that was decoded separately, usually with
    /// `TTMLDecoder.decodeAsync(_:)`. The install remains main-actor isolated
    /// with the view, so parsing and renderer mutation cannot race each other.
    /// The state transition is intentionally identical to `load(ttml:)` after
    /// parsing succeeds.
    public func install(document: LyricsDocument, time: Double = 0, playing: Bool = false, hostTime: Double = CACurrentMediaTime()) {
        cache.budget = configuration.cacheBudgetBytes
        cache.removeAll()
        // 新文档装载前清空文本级布局缓存（key 随歌词内容变化）；
        // 字体级缓存跨歌保留复用。
        layoutEngine.beginInstall()
        self.document = document
        groups.forEach { $0.teardown() }; groups.removeAll()
        rebuildTimeline(); interaction.resume(); gapIdentity = nil; gapLastMedia = -Double.infinity; lastFocus = -1; lastFocusedInterlude = false; postInterludeFocusIndex = nil
        pendingEntryAnimation = .load
        runningEntryAnimation = nil
        entryAnimationHandoffUntil = 0
        pressedIndex = nil; tapFlashIndex = nil
        clock.synchronize(time:time,playing:playing,host:hostTime,force:true)
        previousHost = nil; layoutDirty = true; seekPending = true
        // A view can be loaded before Auto Layout has assigned its final
        // bounds. Do not commit a zero-sized presentation; the first valid
        // window layout below will perform the initial render.
        if bounds.width > 0 && bounds.height > 0 { render(at:hostTime) }
        wake()
    }
    /// Clear the current document without treating the absence of lyrics as a
    /// parser failure. Playback state is retained so a later valid document can
    /// be installed atomically at the current media position.
    public func clear(time: Double = 0, playing: Bool = false, hostTime: Double = CACurrentMediaTime()) {
        document = nil
        prepared.removeAll()
        preparedIsDuet.removeAll()
        preparedBackgroundFirst.removeAll()
        timeline = LyricsTimeline(bounds:[],profile:configuration.profile,preserveParallelHighlight:configuration.preserveCompletedHighlight)
        groups.forEach { $0.teardown() }; groups.removeAll()
        cache.removeAll()
        layoutEngine.clear()
        setDotsHidden(true)
        bottom.string = nil
        clock.synchronize(time:time,playing:playing,host:hostTime,force:true)
        interaction.resume(); gapIdentity = nil; gapLastMedia = -Double.infinity; lastFocus = -1; lastFocusedInterlude = false; postInterludeFocusIndex = nil
        pendingEntryAnimation = nil
        runningEntryAnimation = nil
        entryAnimationHandoffUntil = 0
        previousHost = nil; layoutDirty = true; seekPending = true; lastFrame = nil
        pendingReflowIndices.removeAll(); pendingReflowCursor = 0; reflowInProgress = false
        stopDisplayLink()
    }
    @discardableResult
    public func synchronize(time: Double, playing: Bool, seek: Bool = false, motion: LyricsSeekMotion = .immediate, hostTime: Double = CACurrentMediaTime()) -> Double {
        guard time.isFinite else { return clock.time(at: hostTime) }
        let predicted = clock.time(at: hostTime)
        let playbackTransition = clock.isPlaying != playing
        let discontinuity = !playbackTransition && (
            abs(time-predicted)>0.5
                || (clock.isPlaying && playing && time < predicted - LyricsClock.backwardsJitterTolerance)
        )
        clock.synchronize(
            time: time,
            playing: playing,
            host: hostTime,
            force: seek || discontinuity
        )
        if seek {
            gapIdentity = nil
            gapLastMedia = -Double.infinity
        }
        // Preserve an in-flight tap-seek cascade when the audio engine finishes
        // seeking asynchronously and publishes a small playback discontinuity.
        let activeSeekCascade = !seek && discontinuity && hostTime < cascadeUntil
        if seek || (discontinuity && !activeSeekCascade) {
            seekPending = true; pendingSeekMotion = motion; interaction.resume()
            // A real seek supersedes a wake animation. A loaded document owns
            // its entrance until the position spring settles: transport
            // reconciliation can arrive out of order during a track handoff,
            // and cancelling the load spring here turns the whole entrance
            // into the hard jump seen after a reload. An explicit seek still
            // retargets the active entry spring through the normal render
            // path; it does not need to replace it with a snap.
            let isLoadEntryActive = pendingEntryAnimation == .load
                || runningEntryAnimation == .load
            if !isLoadEntryActive {
                if pendingEntryAnimation == .wake { pendingEntryAnimation = nil }
                runningEntryAnimation = nil
                entryAnimationHandoffUntil = 0
            }
        }
        wake()
        return clock.time(at: hostTime)
    }
    public func followCurrentLyrics() { followPending = interaction.suspended; interaction.resume(); wake() }

    /// Request the reappearance animation used when a lyric surface is shown
    /// again after being hidden or moved between the window and fullscreen
    /// hosts. The request is ignored while a newly loaded document is still
    /// performing its one-time entrance, so that lifecycle transitions cannot
    /// restart that animation halfway through.
    public func prepareWakeEntryAnimation() {
        guard document != nil, !groups.isEmpty, lastFrame != nil,
              pendingEntryAnimation == nil, runningEntryAnimation == nil,
              CACurrentMediaTime() >= entryAnimationHandoffUntil
        else { return }
        interaction.resume()
        pendingEntryAnimation = .wake
        wake()
    }
    public func releaseRenderingResources() {
        displayLink?.invalidate(); displayLink = nil
        groups.forEach { $0.teardown() }; groups.removeAll(); cache.removeAll(); layoutDirty = true
        pendingEntryAnimation = nil
        runningEntryAnimation = nil
        entryAnimationHandoffUntil = 0
        pendingReflowIndices.removeAll(); pendingReflowCursor = 0; reflowInProgress = false
        layoutEngine.clear()
    }
    /// Prune transient text metrics and reduce glyph cache to half budget during background/routine maintenance.
    public func pruneTransientCaches() {
        cache.prune(targetBytes: configuration.cacheBudgetBytes / 2)
        layoutEngine.clear()
        for group in groups where !group.isVisible {
            group.unbakeBlur()
            group.main.discardContent()
            group.background?.discardContent()
        }
    }
    private func rebuildTimeline() {
        guard let document else { return }
        prepared = TimingPolicy.prepare(document,configuration)
        preparedIsDuet = prepared.map(\.main.isDuet)
        preparedBackgroundFirst = prepared.map(\.backgroundFirst)
        timeline = LyricsTimeline(bounds:prepared.map(\.range),profile:configuration.profile,preserveParallelHighlight:configuration.preserveCompletedHighlight)
        seekPending = true; layoutDirty = true
    }
    #if os(macOS)
    public override func layout() {
        super.layout()
        guard bounds.size != lastSize else { return }
        if abs(bounds.width - lastSize.width) > 0.5 || groups.isEmpty {
            layoutDirty = true
        }
        wake()
    }
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // AppKit may retain the old tracking-area state while a lyric surface
        // moves between the windowed and fullscreen hosts. Clear that
        // transient hover state so inactive rows regain blur after re-entry.
        setPointerInside(false, hostTime: CACurrentMediaTime())
        displayLink?.invalidate(); displayLink = nil
        observations.forEach(NotificationCenter.default.removeObserver); observations.removeAll()
        if let window {
            window.acceptsMouseMovedEvents = true
            for name in [NSWindow.didChangeOcclusionStateNotification,NSWindow.didMiniaturizeNotification,NSWindow.didDeminiaturizeNotification,NSWindow.didChangeBackingPropertiesNotification] {
                observations.append(NotificationCenter.default.addObserver(forName:name,object:window,queue:.main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.wake() }
                })
            }
            prepareWakeEntryAnimation()
            layoutSubtreeIfNeeded()
            if bounds.width > 0 && bounds.height > 0 && document != nil {
                render(at:CACurrentMediaTime())
            }
            wake()
        }
    }
    public override func viewDidHide() {
        super.viewDidHide()
        setPointerInside(false, hostTime: CACurrentMediaTime())
        stopDisplayLink()
    }
    public override func viewDidUnhide() {
        super.viewDidUnhide()
        prepareWakeEntryAnimation()
        wake()
    }
    private func stopDisplayLink() { displayLink?.invalidate(); displayLink = nil }
    private func wake() {
        guard automaticDisplayUpdates, document != nil, let window, !isHiddenOrHasHiddenAncestor, !window.isMiniaturized, window.occlusionState.contains(.visible) else { stopDisplayLink(); return }
        if let link = displayLink {
            configureDisplayLink(link)
            return
        }
        let link = displayLink(target:displayTarget,selector:#selector(DisplayTarget.tick(_:)))
        configureDisplayLink(link)
        link.add(to:.main,forMode:.common); displayLink = link
    }
    private func configureDisplayLink(_ link: CADisplayLink) {
        let cap = configuration.fpsCap
        if cap > 0 {
            let rate = Float(min(120,max(1,cap)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum:1,maximum:rate,preferred:rate)
        } else {
            let rate = Float(window?.screen?.maximumFramesPerSecond ?? 60)
            link.preferredFrameRateRange = CAFrameRateRange(minimum:min(60,rate),maximum:rate,preferred:rate)
        }
    }
    fileprivate func displayTick() {
        let now = CACurrentMediaTime()
        let wasSeeking = seekPending
        render(at:now)
        if !clock.isPlaying
            && !interaction.suspended
            && !layoutDirty
            && !reflowInProgress
            && runningEntryAnimation == nil
            && now >= entryAnimationHandoffUntil
            && now >= clearUntil
            && !wasSeeking && !hasPendingBlurBake
            && pressedIndex == nil && tapFlashIndex == nil
            && groups.allSatisfy({ $0.settled(now) })
        {
            stopDisplayLink()
        }
    }

    private var platformBackingScale: Double {
        Double(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
    }
    private var platformDisplayColorSpace: CGColorSpace {
        (window?.screen ?? NSScreen.main)?.colorSpace?.cgColorSpace ?? CGColorSpaceCreateDeviceRGB()
    }
    private var platformInLiveResize: Bool {
        window?.inLiveResize == true
    }
    #elseif os(iOS)
    public override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastSize else { return }
        if abs(bounds.width - lastSize.width) > 0.5 || groups.isEmpty {
            layoutDirty = true
        }
        if document != nil, groups.isEmpty, !bounds.isEmpty {
            render(at: CACurrentMediaTime())
        }
        wake()
    }
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        setPointerInside(false, hostTime: CACurrentMediaTime())
        displayLink?.invalidate(); displayLink = nil
        observations.forEach(NotificationCenter.default.removeObserver); observations.removeAll()
        if let window {
            // Rendering stops in the background and resumes in the foreground;
            // playback state continues independently in the host.
            for name in [UIScene.didEnterBackgroundNotification, UIScene.willEnterForegroundNotification, UIScene.didActivateNotification] {
                observations.append(NotificationCenter.default.addObserver(forName:name,object:window.windowScene,queue:.main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.wake() }
                })
            }
            prepareWakeEntryAnimation()
            layoutIfNeeded()
            if bounds.width > 0 && bounds.height > 0 && document != nil {
                render(at:CACurrentMediaTime())
            }
            wake()
        }
    }
    public override var isHidden: Bool {
        didSet {
            guard isHidden != oldValue else { return }
            if isHidden {
                setPointerInside(false, hostTime: CACurrentMediaTime())
                stopDisplayLink()
            } else {
                prepareWakeEntryAnimation()
                wake()
            }
        }
    }
    private var isHiddenOrHasHiddenAncestor: Bool {
        var view: UIView? = self
        while let current = view {
            // Hosts control page visibility with `automaticDisplayUpdates`;
            // a fade-in can start at zero alpha without another clock sample.
            if current.isHidden { return true }
            view = current.superview
        }
        return false
    }
    private func stopDisplayLink() { displayLink?.invalidate(); displayLink = nil }
    private func wake() {
        guard automaticDisplayUpdates, document != nil, !bounds.isEmpty, let window, !isHiddenOrHasHiddenAncestor,
              window.windowScene?.activationState != .background else { stopDisplayLink(); return }
        if let link = displayLink {
            configureDisplayLink(link)
            return
        }
        let link = CADisplayLink(target:displayTarget,selector:#selector(DisplayTarget.tick(_:)))
        configureDisplayLink(link)
        link.add(to:.main,forMode:.common); displayLink = link
    }
    private func configureDisplayLink(_ link: CADisplayLink) {
        let cap = configuration.fpsCap
        if cap > 0 {
            let rate = Float(min(120,max(1,cap)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum:1,maximum:rate,preferred:rate)
        } else {
            // ProMotion iPhones additionally need `CADisableMinimumFrameDurationOnPhone`
            // in the host's Info.plist before the system grants more than 60 Hz.
            let rate = Float(window?.screen.maximumFramesPerSecond ?? 60)
            link.preferredFrameRateRange = CAFrameRateRange(minimum:min(60,rate),maximum:rate,preferred:rate)
        }
    }
    fileprivate func displayTick() {
        let now = CACurrentMediaTime()
        let wasSeeking = seekPending
        advanceFling(now)
        render(at:now)
        if !clock.isPlaying
            && !interaction.suspended
            && !layoutDirty
            && !reflowInProgress
            && runningEntryAnimation == nil
            && now >= entryAnimationHandoffUntil
            && now >= clearUntil
            && !wasSeeking && !hasPendingBlurBake
            && pressedIndex == nil && tapFlashIndex == nil
            && !groups.contains(where: \.isBlurRevealAnimating)
            && groups.allSatisfy({ $0.settled(now) })
        {
            stopDisplayLink()
        }
    }

    private var platformBackingScale: Double {
        return Double(window?.screen.scale ?? traitCollection.displayScale)
    }
    private var platformDisplayColorSpace: CGColorSpace {
        let wide = (window?.traitCollection ?? traitCollection).displayGamut == .P3
        return CGColorSpace(name: wide ? CGColorSpace.displayP3 : CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    }
    private var platformInLiveResize: Bool {
        return false
    }
    #endif

    /// Deterministic host-time entry point for a replay, trace, or offscreen comparison.
    @discardableResult public func render(at now: Double) -> LyricsFrame {
        let started = CACurrentMediaTime()
        if rendering, let lastFrame { return lastFrame }
        rendering = true; defer { rendering = false }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        previousHost = now
        // Fullscreen/AppKit transitions can swallow a matching mouse-exit
        // event. Reconcile only an already-entered pointer here so a stale
        // hover gate cannot suppress inactive-row blur forever, while a real
        // pointer still receives ownership from tracking-area events.
        reconcilePointerTracking(hostTime: now)
        let seek = seekPending
        let seekMotion = seek ? pendingSeekMotion : .immediate
        seekPending = false
        pendingSeekMotion = .immediate
        let media = clock.time(at:now)
        let seekPreview = seek && seekMotion == .preview
        let resumeDelay = configuration.profile == .upstream ? nil : configuration.motion.browseResumeDelay
        if interaction.update(now:now,profile:configuration.profile,allowAutoResume:!hoverInside,resumeDelay:resumeDelay) { followPending = true }
        let snapshot = timeline.update(media,seek:seek,hasBottom:!configuration.bottomText.isEmpty)
        // Manual browsing remains anchored while the pointer is over the lyric
        // surface, even when playback advances into another line.  The
        // interaction timeout is armed on pointer exit and is the only
        // implicit return path; an explicit follow request still returns now.
        let returning = followPending
        followPending = false
        if returning { interaction.resume() }
        let backingScale = platformBackingScale
        let requestedRenderScale = configuration.renderScale.isFinite ? configuration.renderScale : 1
        let renderScale = min(1,max(0.35,requestedRenderScale))
        let scale = backingScale * renderScale
        // The compositor works in the display's color space; rasterizing the
        // snapshot in a different one shifts the row's colour and brightness,
        // which is visible as a small change every time a row switches between
        // the baked bitmap and the live layer.
        let displayColorSpace = platformDisplayColorSpace
        let widthChanged = abs(bounds.width - lastSize.width) > 0.5
        let heightOnlyChanged = !widthChanged && abs(bounds.height - lastSize.height) > 0.5
        let needsReflow = layoutDirty || widthChanged || scale != lastScale || groups.count != prepared.count
        // AppKit sends a layout pass for every live-resize tick. Keep the
        // existing text shaping while the pointer is still resizing the
        // window; reflow once at the latest size after the resize ends. This
        // avoids repeatedly throwing away an in-progress batch before the
        // text width has even settled, which otherwise makes the windowed
        // lyric surface the dominant main-thread cost during a drag.
        let deferLiveResizeReflow = platformInLiveResize
        // `reflowed` means a new generation started in this frame. A
        // continuation frame keeps the resize spring's current velocity.
        var reflowed = false
        if needsReflow && !deferLiveResizeReflow {
            reflowAnimatesContent = contentToggleReflowPending && configuration.spring
                && groups.count == prepared.count && !widthChanged && scale == lastScale
            contentToggleReflowPending = false
            if groups.count != prepared.count {
                // Keep stable indices and entrance tracks for the whole song,
                // but shape only the focus neighbourhood on this first frame.
                // Empty shells avoid shaping every preceding row when a new
                // surface is installed in the middle of a song.
                prepareGroupShells(now: now, scale: scale)
                beginIncrementalReflow(focus: snapshot.focus)
                _ = processIncrementalReflow(now: now, scale: scale, initial: true)
                lastSize = bounds.size
                lastScale = scale
                layoutDirty = false
                reflowed = true
            } else {
                beginIncrementalReflow(focus: snapshot.focus)
                lastSize = bounds.size
                lastScale = scale
                layoutDirty = false
                reflowed = true
                _ = processIncrementalReflow(now: now, scale: scale)
            }
        } else if heightOnlyChanged {
            // A vertical-only resize (for example hiding/showing bottom player
            // controls) does not change line wrapping. Keep all rows moving
            // together on the same spring without incremental reflow detachment.
            lastSize = bounds.size
            for group in groups {
                group.isReflowing = false
                group.reflowTarget = nil
            }
        } else if reflowInProgress {
            if seek {
                // A seek during installation must prepare the new viewport
                // next, rather than waiting behind the old focus window.
                pendingReflowIndices = pendingReflowIndices.dropFirst(pendingReflowCursor).sorted {
                    let lhs = abs($0 - snapshot.focus), rhs = abs($1 - snapshot.focus)
                    return lhs == rhs ? $0 < $1 : lhs < rhs
                }
                pendingReflowCursor = 0
            }
            _ = processIncrementalReflow(now: now, scale: scale)
        }
        if lastContentFrame != bounds {
            content.frame = bounds
            lastContentFrame = bounds
        }
        let backdropColor = configuration.backdropColor
        if !hasAppliedBackdropColor || lastBackdropColor != backdropColor {
            content.backgroundColor = backdropColor?.cgColor
            lastBackdropColor = backdropColor
            hasAppliedBackdropColor = true
        }
        let blendOpacity = configuration.blendOpacity.isFinite ? Curves.clamp(configuration.blendOpacity) : 1
        if lastContentOpacity.map({ abs($0 - blendOpacity) > 0.0001 }) ?? true {
            content.opacity = Float(blendOpacity)
            lastContentOpacity = blendOpacity
        }
        var focus = snapshot.focus
        if interaction.suspended { focus = interaction.frozenFocus }
        let focusChanged = focus != lastFocus
        if focusChanged || seek || snapshot.interlude != gapIdentity {
            lastFocusTime = now; lastFocus = focus
        }
        var heights: [Double] = []
        heights.reserveCapacity(groups.count)
        var layoutHeights: [Double] = []
        layoutHeights.reserveCapacity(groups.count)
        for (i,group) in groups.enumerated() {
            let active = snapshot.playing.contains(i)
            // AMLL's buffered foreground rows are presentation-active even
            // after their own authored range ends.  Treating only `active`
            // as active made a completed duet row shrink/collapse while the
            // long main row and the next duet row were still highlighted.
            let presentationActive = active || snapshot.highlighted.contains(i)
            if seek {
                group.exitTime = nil; group.lastMedia = media; group.exitMedia = media
                group.isReflowing = false; group.reflowTarget = nil
            } else if group.active && !active { group.exitTime = now; group.exitMedia = media }
            else if !group.active && active { group.exitTime = nil }
            group.active = active
            group.scale.retarget(configuration.scale && clock.isPlaying && !presentationActive ? 0.97 : 1,at:now)
            let expanded = presentationActive || !clock.isPlaying
            group.reveal.set(expanded ? 1 : 0,at:now,duration:configuration.motion.backgroundTransition)
            if seek { group.reveal.snap(expanded ? 1 : 0) }
            group.scale.resolve(now)
            let reveal = group.reveal.value(now)
            let visualHeight = group.layout.collapsedHeight+(group.layout.expandedHeight-group.layout.collapsedHeight)*reveal
            heights.append(visualHeight)
            // When spring positioning is active, stack targets must use the
            // target expanded/collapsed height immediately instead of chasing
            // `reveal` frame-by-frame. Otherwise, rows below an activating
            // background group initially aim at the collapsed Y, lose their
            // stagger delay on the very next frame as `reveal` ticks up (under
            // `.top` alignment, before the active row itself starts moving),
            // and overshoot into the background line before bouncing back down.
            layoutHeights.append(
                configuration.spring
                    ? (expanded ? group.layout.expandedHeight : group.layout.collapsedHeight)
                    : visualHeight
            )
        }
        var offsets = [0.0]; offsets.reserveCapacity(layoutHeights.count + 1); for height in layoutHeights { offsets.append(offsets.last!+height) }
        let gap = snapshot.interlude
        let introInterlude = gap?.anchor == -1
        let focusIndex = min(max(0,focus),groups.count)
        let interludeSlotsEmpty = snapshot.playing.isEmpty && snapshot.highlighted.isEmpty
        if seek || !interludeSlotsEmpty || !configuration.motion.focusInterludeSlot {
            postInterludeFocusIndex = nil
        }
        // When `focusInterludeSlot` is enabled (Apple Music iOS style):
        // 1. Wait until the outgoing line actually leaves `playing`/`highlighted`
        //    before inserting `gapHeight` (avoids the 20 ms pre-exit lookahead
        //    pushing the next row downward before the stack shifts up).
        // 2. Once a mid-song interlude finishes (0.25 s before the next line's
        //    authored start), keep the stack anchored on `anchor + 1` via
        //    `postInterludeFocusIndex` instead of snapping back to `anchor` and
        //    dropping the completed row back down into view.
        let activeMidSongInterlude = configuration.motion.focusInterludeSlot
            && gap != nil
            && !introInterlude
            && interludeSlotsEmpty
            && (gap!.anchor + 1) < offsets.count
        if activeMidSongInterlude {
            postInterludeFocusIndex = gap!.anchor + 1
        }
        let heldPostInterludeIndex: Int? = {
            guard configuration.motion.focusInterludeSlot,
                  gap == nil,
                  interludeSlotsEmpty,
                  let next = postInterludeFocusIndex,
                  next < offsets.count else { return nil }
            return next
        }()
        let shouldInsertInterludeGap = gap != nil && (!configuration.motion.focusInterludeSlot || introInterlude || activeMidSongInterlude)
        let gapHeight: Double = {
            guard shouldInsertInterludeGap else { return 0 }
            if configuration.motion.focusInterludeSlot, configuration.alignAnchor == .top {
                return interludeSlotHeight
            }
            guard introInterlude, focusIndex < layoutHeights.count else {
                return interludeSlotHeight
            }
            return layoutHeights[focusIndex] / 2
                + interludeMarkerHeight / 2
                + interludeMarkerMargin
        }()
        if shouldInsertInterludeGap, let gap {
            for i in offsets.indices where i>=gap.anchor+1 { offsets[i] += gapHeight }
        }
        let alignOffset = configuration.alignOffset.isFinite ? configuration.alignOffset : 0
        let focusInterlude = activeMidSongInterlude
        let effectiveAnchorIndex = heldPostInterludeIndex ?? focusIndex
        let focusInterludeChanged = (focusInterlude != lastFocusedInterlude)
        lastFocusedInterlude = focusInterlude
        let focusTransition = focusChanged || focusInterludeChanged
        if focusInterludeChanged { lastFocusTime = now }
        let interludeSlotTop = focusInterlude ? (offsets[gap!.anchor + 1] - gapHeight) : 0
        let anchorOffset = focusInterlude ? interludeSlotTop : offsets[effectiveAnchorIndex]
        // For an intro gap the marker owns the active height. Keep the stack
        // origin at the normal active anchor instead of subtracting the
        // inserted spacing; the first lyric then lands directly below it.
        let baseOrigin = bounds.height*configuration.alignPosition
            - anchorOffset
            + (introInterlude ? gapHeight : 0)
        // Keep the same boundary model as AMLL's LayoutCalculator: the
        // minimum reaches the first group before focus, while the maximum
        // places the end of the lyric stack around the viewport midpoint.
        scrollBoundary.min = min(0, -anchorOffset)
        scrollBoundary.max = max(0, scrollBoundary.min, baseOrigin+(offsets.last ?? 0)-bounds.height/2)
        interaction.offset = max(scrollBoundary.min,min(scrollBoundary.max,interaction.offset))
        var origin = baseOrigin
        let anchorHeight = focusInterlude
            ? gapHeight
            : (effectiveAnchorIndex<layoutHeights.count ? layoutHeights[effectiveAnchorIndex] : configuration.fontSize*2)
        if configuration.alignAnchor == .center { origin -= anchorHeight/2 }
        if configuration.alignAnchor == .bottom { origin -= anchorHeight }
        origin -= interaction.offset + alignOffset
        let startingEntry = pendingEntryAnimation != nil
        startPendingEntryAnimation(
            focus: focus,
            origin: origin,
            offsets: offsets,
            snapshot: snapshot,
            now: now
        )
        if !startingEntry, runningEntryAnimation != nil, configuration.spring {
            prewarmEntryContent(focus: focus, origin: origin, offsets: offsets, now: now, scale: scale)
        } else if !startingEntry, runningEntryAnimation == nil, !reflowInProgress, !focusChanged, !seek, !groups.isEmpty {
            prewarmUpcomingContent(focus: focus, origin: origin, offsets: offsets, now: now, scale: scale)
        }
        let focusInterLineGap: Double? = {
            guard !seek, !returning,
                  let document,
                  effectiveAnchorIndex > 0,
                  effectiveAnchorIndex < document.groups.count else { return nil }
            let previousEnd = document.groups[effectiveAnchorIndex - 1].main.range.end
            let currentStart = document.groups[effectiveAnchorIndex].main.range.start
            guard previousEnd.isFinite, currentStart.isFinite else { return nil }
            return max(0, currentStart - previousEnd)
        }()
        let configuredSpring = configuration.effectivePositionSpring(interLineGap: focusInterLineGap)
        let position = seekPreview
            ? .nonBouncyPosition(from: configuredSpring)
            : configuredSpring
        // Clicks cascade in movement direction: top-to-bottom on forward jumps
        // and bottom-to-top on reverse jumps. Scrubbing moves the stack
        // directly, and cannot leave delayed springs from a previous click.
        let seekCascade = ((seek && seekMotion == .cascade) || returning) && !reflowed && configuration.spring
        let immediateSeek = seek && seekMotion == .immediate
        if seekCascade { cascadeUntil = now+1.0 }
        if immediateSeek { cascadeUntil = 0 }
        let firstCurrentVisible = groups.firstIndex { $0.y.value(now)+$0.layout.expandedHeight >= 0 }
        let lastCurrentVisible = groups.lastIndex { $0.y.value(now) <= bounds.height }
        let firstTargetVisible = groups.indices.first { origin+offsets[$0]+layoutHeights[$0] >= 0 }
        let lastTargetVisible = groups.indices.last { origin+offsets[$0] <= bounds.height }
        let focusCurrentY = groups.indices.contains(focusIndex) ? groups[focusIndex].y.value(now) : 0
        let focusTargetY = offsets.indices.contains(focusIndex) ? origin+offsets[focusIndex] : focusCurrentY
        let isReverseSeekCascade = focusTargetY > focusCurrentY + 0.5
        let seekViewportsOverlap: Bool = {
            guard let fc = firstCurrentVisible, let lc = lastCurrentVisible,
                  let ft = firstTargetVisible, let lt = lastTargetVisible else {
                return false
            }
            return fc <= lt && ft <= lc
        }()
        let forwardCascadeAnchor = seekViewportsOverlap
            ? (firstCurrentVisible ?? 0)
            : (firstTargetVisible ?? 0)
        let reverseCascadeAnchor = seekViewportsOverlap
            ? (lastCurrentVisible ?? max(groups.count-1, 0))
            : (lastTargetVisible ?? max(groups.count-1, 0))
        let reverseCascadeStep = min(configuration.motion.clickStagger, 0.03)
        let forwardExitStep = min(configuration.motion.clickStagger * 0.35, 0.018)
        let forwardFocusBaseDelay = min(0.08, Double(max(0, focusIndex - forwardCascadeAnchor)) * forwardExitStep)
        let forwardExitSpring = SpringParameters.position(duration: 0.34, bounce: 0.20)
        var stagger = 0.0, baseDelay = reflowed ? 0 : 0.05
        #if os(macOS)
        var bakeBudget = groups.contains(where: \.isBlurBakePending) ? 0 : 1
        #elseif os(iOS)
        // Snapshot capture stays on the main thread. Keep only one row per view
        // in flight, and defer baking across the opening 60 ms of a focus switch
        // so 120 Hz spring starts never hitch on synchronous layer capture.
        let deferBakeForFocus = focusTransition || (clock.isPlaying && lastFocusTime.map { (now - $0) < 0.06 } == true)
        var bakeBudget = (deferBakeForFocus || groups.contains(where: \.isBlurBakePending)) ? 0 : 1
        let bakeContentVariant = clock.isPlaying ? 1 : 0
        let maxBlur = max(configuration.motion.blurRadius, configuration.motion.maximumBlurRadius)
        let bakeRadius = maxBlur
        let bakeScale = bakeRadius >= 1 ? 1.0 : backingScale
        let revealDuration = clock.isPlaying ? max(0.32, configuration.motion.blurTransition) : 0
        #endif
        var frames: [LyricsGroupFrame] = []
        frames.reserveCapacity(groups.count)
        var leadingXs: [Double] = []
        leadingXs.reserveCapacity(groups.count)
        let pad = configuration.resolvedHorizontalPadding(for: bounds.width)
        let entryFocus = min(max(0, focus), max(0, groups.count-1))
        for (i,group) in groups.enumerated() {
            let target = origin+offsets[i]
            let resizeTargetChanged = group.reflowTarget.map { abs($0-target) > 0.5 } ?? false
            let entryMotionActive = runningEntryAnimation != nil || now < entryAnimationHandoffUntil
            if entryMotionActive {
                group.isReflowing = false; group.reflowTarget = nil
                let presentationActive = snapshot.playing.contains(i)
                    || snapshot.highlighted.contains(i)
                // Delay is part of the entry event, not a per-frame layout
                // decision. Re-arming it while the focus/height target moves
                // can strand a row in the pending state and then make it snap
                // to the target after the visible spring has already played.
                let remainingEntryDelay = max(0, group.entryDelayUntil-now)
                let normalScale = configuration.scale && clock.isPlaying
                    && !presentationActive ? 0.97 : 1
                if configuration.spring {
                    group.y.retarget(
                        target,
                        at: now,
                        delay: remainingEntryDelay,
                        parameters: entryPositionSpring,
                        preserveVelocity: true
                    )
                    group.scale.retarget(
                        normalScale,
                        at: now,
                        delay: remainingEntryDelay,
                        parameters: entryScaleSpring,
                        preserveVelocity: true
                    )
                } else {
                    group.y.snap(target,at:now)
                    group.scale.snap(normalScale,at:now)
                }
            } else if group.isReflowing && !seek && !seekCascade && configuration.spring && !focusChanged && !resizeTargetChanged {
                if group.reflowTarget == nil { group.reflowTarget = target }
                group.y.retarget(target,at:now,parameters:configuration.motion.resizeSpring,preserveVelocity:!reflowed)
                if group.y.settled(now) { group.isReflowing = false; group.reflowTarget = nil }
            } else if configuration.spring && !immediateSeek && !interaction.suspended {
                // A playback focus/height transition supersedes a resize
                // reflow. Clearing the marker here prevents the next frame
                // from applying the critically damped resize spring to the
                // authored lyric movement, which otherwise reads as a hitch.
                group.isReflowing = false; group.reflowTarget = nil
                let delay: Double
                var rowSpring = position
                if seekCascade {
                    if isReverseSeekCascade {
                        delay = min(0.6, Double(max(0, reverseCascadeAnchor - i)) * reverseCascadeStep)
                    } else if i < focusIndex {
                        // Rows exiting off the top clear quickly so the tapped
                        // row doesn't wait behind them.
                        delay = min(0.07, Double(max(0, i - forwardCascadeAnchor)) * forwardExitStep)
                        rowSpring = forwardExitSpring
                    } else {
                        delay = min(0.55, forwardFocusBaseDelay + Double(i - focusIndex) * configuration.motion.clickStagger)
                    }
                } else {
                    delay = focusTransition && !seekPreview ? stagger : 0
                }
                if seekCascade { group.cascadeStart = now+delay }
                let remainingDelay = now < cascadeUntil ? max(0,group.cascadeStart-now) : delay
                group.y.retarget(target,at:now,delay:remainingDelay,parameters:rowSpring)
            } else if interaction.suspended && configuration.spring && !immediateSeek {
                group.isReflowing = false; group.reflowTarget = nil
                group.y.retarget(target,at:now,parameters:position)
            } else {
                group.isReflowing = false; group.reflowTarget = nil
                group.y.snap(target,at:now)
            }
            group.y.resolve(now)
            let y = group.y.value(now)
            // Keep lyrics sharp throughout manual browsing until auto-return
            // resumes following the playing line, so blur restores in sync with
            // the return animation instead of snapping back on finger lift.
            let clear = hoverInside || interaction.suspended || now < clearUntil || seekPreview
            let parallelHighlight = snapshot.highlighted.contains(i) && !group.active && configuration.preserveCompletedHighlight
            var animationTime = media, floatTime = media, highlightHold = false
            var highlightCatchUpProgress: Double?, highlightFadeDuration: Double?
            if !group.active, let exit = group.exitTime {
                let wordEnd = max(group.main.mask.points.last?.time ?? 0,group.background?.mask.points.last?.time ?? 0)
                let remaining = max(0,wordEnd-group.exitMedia)
                let duration = max(configuration.motion.catchUpMinimum,min(configuration.motion.catchUpMaximum,remaining))
                let catchUpDuration = max(0.001,min(duration,remaining))
                // Discrete words light on their own clock. An early exit fades
                // at the plain exit duration instead of holding the highlight
                // until the mask reaches the line end.
                let discreteHighlight = configuration.usesDiscreteHighlight
                highlightFadeDuration = discreteHighlight ? nil : max(configuration.motion.exitFade,duration*1.5)
                if !discreteHighlight,
                   !parallelHighlight,
                   configuration.profile == .currentPlayer,
                   clock.isPlaying,
                   !seek,
                   remaining > 0.016 {
                    animationTime = exitCatchUpTime(start:group.exitMedia,end:wordEnd,elapsed:now-exit,duration:duration)
                    floatTime = group.exitMedia-(now-exit)
                    // The hold boundary follows the actual warped media time,
                    // not a separate host-time deadline. This keeps blur and
                    // highlight alive until the visible mask reaches the line
                    // end, even when the display link or media clock skips.
                    let catchUpComplete = animationTime >= wordEnd-0.001
                    highlightHold = !catchUpComplete
                    if highlightHold {
                        highlightCatchUpProgress = min(1,max(0,(now-exit)/catchUpDuration))
                    }
                } else {
                    highlightHold = parallelHighlight
                }
            }
            // AMLL keeps every row in the current foreground span crisp.  The
            // highlighted set includes rows retained across a parallel voice,
            // so a completed middle row does not suddenly blur while its
            // neighbouring duet/main rows continue singing.
            let isFocus = snapshot.playing.contains(i) || snapshot.highlighted.contains(i)
            #if os(macOS)
            let distance = abs(Double(i - focus))
            let blurTarget = configuration.blur && !clear && !isFocus && !highlightHold
                ? min(configuration.motion.maximumBlurRadius, configuration.motion.blurRadius + distance * 0.45)
                : 0
            if seekPreview || highlightHold {
                // Scrub previews and exit catch-up must remain readable without
                // spending frames fading old blur away.
                group.blur.snap(0)
            } else {
                group.blur.set(blurTarget,at:now,duration:configuration.motion.blurTransition)
            }
            #elseif os(iOS)
            let signedOffset = i - focus
            // Tiered depth blur matching Apple Music:
            //   0  -> sharp
            //  +1  -> moderate blur (0.56 * max)
            //  +2 and -1 -> near-full blur (0.82 * max)
            //  +3+ and -2- -> full blur (1.0 * max)
            let tierFraction: Double = {
                switch signedOffset {
                case 0: return isFocus ? 0 : 0.82
                case 1: return 0.56
                case 2, -1: return 0.82
                default: return 1.0
                }
            }()
            let blurTarget = configuration.blur && !clear && !isFocus && !highlightHold
                ? maxBlur * tierFraction
                : 0
            if seekPreview || highlightHold || immediateSeek {
                // Scrub previews, immediate seeks, and exit catch-up must remain
                // crisp immediately without spending frames fading old blur away.
                group.blur.snap(blurTarget)
            } else {
                let currentBlur = group.blur.value(now)
                let duration = blurTarget < currentBlur
                    ? min(0.18, configuration.motion.blurTransition)
                    : configuration.motion.blurTransition
                group.blur.set(blurTarget,at:now,duration:duration)
            }
            #endif
            let passed = configuration.hidePassedLines && i<(gap.map { $0.anchor+1 } ?? snapshot.focus) && clock.isPlaying
            // The timeline's highlighted set is AMLL's buffered foreground
            // span, not only the currently hot rows. Retained parallel rows
            // therefore keep the same buffered opacity until the next
            // foreground transition rebuilds that span.
            // The upstream fullscreen stylesheet forces the line wrapper to
            // opaque (`lyricLineWrapper { opacity: 1 !important; }`). Keep
            // that same readable baseline on the window surface as well; a
            // blanket .2 wrapper made converted line-timed LRC tracks look
            // washed out and hid their inactive-row contrast.
            let groupAlpha: Double
            if configuration.usesOpaqueCompositing || snapshot.playing.contains(i) {
                groupAlpha = 1
            } else if snapshot.highlighted.contains(i) {
                // Retained parallel rows stay just under the currently active
                // line so overlapping lyrics remain legible without fading
                // line-timed tracks too dimly.
                groupAlpha = 0.85
            } else {
                let configuredInactive = configuration.inactiveRowOpacity.isFinite
                    ? Curves.clamp(configuration.inactiveRowOpacity)
                    : 1
                groupAlpha = clear ? max(configuredInactive, 0.85) : configuredInactive
            }
            group.opacity.set(passed ? 0 : groupAlpha,at:now)
            let groupOpacity = Float(group.opacity.value(now))
            let groupBounds = CGRect(x:0,y:0,width:bounds.width,height:heights[i])
            group.updateCompositor(configuration)
            let blur = group.blur.value(now)
            let duet = i < preparedIsDuet.count ? preparedIsDuet[i] : false
            let x = duet ? bounds.width-pad-group.layout.main.width : pad
            leadingXs.append(x)
            let bgFirst = (i < preparedBackgroundFirst.count ? preparedBackgroundFirst[i] : false) && !configuration.alwaysPostpositionBackground
            let reveal = group.reveal.value(now)
            let bgHeight = group.layout.background?.height ?? 0
            let bgFlowHeight = bgHeight+group.layout.gap
            let bs = configuration.scale ? 0.9+0.1*reveal : 1
            let mainY = group.layout.padding+(bgFirst ? bgFlowHeight*reveal : 0)
            let ms = group.scale.value(now)
            let prewarmEntryFocus = runningEntryAnimation != nil && i == entryFocus
            group.isVisible = prewarmEntryFocus
                || (y+heights[i] >= -configuration.overscan && y<=bounds.height+configuration.overscan)
            if group.isVisible {
                let mainAnchorInRoot = CGPoint(x:x+(duet ? group.layout.main.width : 0),y:mainY+group.layout.main.height/2)
                group.main.setPresentation(
                    anchor: CGPoint(x:duet ? 1 : 0,y:0.5),
                    position: mainAnchorInRoot,
                    scale: ms
                )
                #if os(iOS)
                group.setBlurScalePresentation(anchorInRoot: mainAnchorInRoot, scale: ms)
                #endif
            }
            let alphaTarget = Curves.clamp((ms-0.97)/0.03)
            group.alpha = alphaTarget
            group.lastMedia = media
            if group.isVisible {
                var pillOpacity: Float = 0
                if configuration.tapHighlight {
                    if pressedIndex == i {
                        pillOpacity = Self.tapHighlightMaxOpacity
                    } else if tapFlashIndex == i {
                        let elapsed = now - tapFlashStart
                        if elapsed <= Self.tapFlashHoldDuration {
                            pillOpacity = Self.tapHighlightMaxOpacity
                        } else if elapsed < Self.tapFlashHoldDuration + Self.tapFlashFadeDuration {
                            let t = (elapsed - Self.tapFlashHoldDuration) / Self.tapFlashFadeDuration
                            pillOpacity = Self.tapHighlightMaxOpacity * Float(1 - t * t)
                        } else {
                            tapFlashIndex = nil
                        }
                    }
                }
                if pillOpacity <= 0.001, configuration.hoverBackground, hoveredIndex == i {
                    pillOpacity = 0.07
                }
                #if os(macOS)
                let pillFrame = groupBounds.insetBy(dx: 8, dy: 1)
                #elseif os(iOS)
                let pillX = max(4.0, pad - 16.0)
                let pillFrame = CGRect(
                    x: pillX,
                    y: 2,
                    width: max(0, bounds.width - pillX * 2),
                    height: max(0, heights[i] - 4)
                )
                #endif
                group.setPresentation(
                    position: CGPoint(x:0,y:y),
                    opacity: groupOpacity,
                    bounds: groupBounds,
                    hidden: false,
                    hoverFrame: pillFrame,
                    hoverHidden: pillOpacity <= 0.001,
                    hoverOpacity: pillOpacity
                )
            } else {
                // Skip mutating CALayer geometry on offscreen hidden rows so
                // springs don't commit 60+ invisible layers every 120 Hz frame.
                group.setHiddenOnly(true)
            }
            let active = group.active
            let presentationActive = snapshot.playing.contains(i) || snapshot.highlighted.contains(i)
            // Resolve the freeze state before the live content is refreshed. A row
            // that stops being baked in this frame must refresh its glyph content
            // in this same frame: un-hiding a subtree whose content was frozen at
            // bake time and refreshing it one frame later showed a stale frame at
            // a shifted position, which is what made a hovered row flash and drift
            // before snapping back.
            // Settled-blur mode rejects rasterization whenever this row has blur,
            // so don't walk its glyph tree to compute a result that will be unused.
            #if os(macOS)
            let canRasterize = !(configuration.bakeSettledBlur && blur > 0.01)
                && group.isVisible
                && !active
                && !presentationActive
                && !highlightHold
                && !parallelHighlight
                && !seek
                && !entryMotionActive
                && !group.isReflowing
                && (group.isRasterized || group.settled(now))
            let canBake = group.isVisible
                && !active
                && !presentationActive
                && !highlightHold
                && !parallelHighlight
                && !seek
                && !entryMotionActive
                && !group.isReflowing
                && group.blur.settled(now)
                && !clock.isPlaying
                && blur > 0.01
                && configuration.bakeSettledBlur
                && !group.isHovered
                && group.bakedContentIsStatic(now)
            if !canBake { group.unbakeBlur() }
            if Self.parityDebugEnabled {
                print("[parity] i=\(i) canBake=\(canBake) baked=\(group.isBlurBaked) static=\(group.bakedContentIsStatic(now)) visible=\(group.isVisible) active=\(group.active) presActive=\(presentationActive) hh=\(highlightHold) ph=\(parallelHighlight) seek=\(seek) entry=\(entryMotionActive) entryUntil=\(String(format: "%.2f", entryAnimationHandoffUntil)) now=\(String(format: "%.2f", now)) reflow=\(group.isReflowing) hover=\(group.isHovered)")
            }
            let contentIsFrozenOnScreen = configuration.bakeSettledBlur
                ? group.isBlurBaked
                : group.isRasterized
            let canReuseRasterizedContent = contentIsFrozenOnScreen
                && !active
                && !presentationActive
                && !highlightHold
                && !parallelHighlight
                && !seek
                && !entryMotionActive
                && !group.isReflowing
            #elseif os(iOS)
            let canRasterize = blur <= 0.01
                && group.isVisible
                && !active
                && !presentationActive
                && !highlightHold
                && !parallelHighlight
                && !seek
                && !entryMotionActive
                && !group.isReflowing
                // A group that is already cached has already passed the
                // settled check. Avoid walking every glyph again on every
                // display tick while it remains in the static state.
                && (group.isRasterized || group.settled(now))
            // Preserve existing blur ladders across seeks on inactive rows so
            // tapping to jump never flashes sharp and re-blurs upon arrival, and
            // let a newly focused row step smoothly down its existing blur ladder
            // instead of hard-cutting straight from blurred to sharp.
            let deblurringActive = configuration.blur
                && group.isVisible
                && group.hasBlurLadder
                && blur > 0.01
                && !seekPreview
                && !immediateSeek
                && !group.isReflowing
            let inactiveBlurEligible = configuration.blur
                && group.isVisible
                && !active
                && !presentationActive
                && !highlightHold
                && !parallelHighlight
                && !group.isReflowing
                && (blur > 0.01 || blurTarget > 0.01)
            let keepBlurLadder = deblurringActive || inactiveBlurEligible
            if !keepBlurLadder {
                // Keep the canonical-scale blur ladder warm on visible rows that
                // already match the current playing/paused alpha variant so they
                // begin blurring immediately on frame 0 when exiting focus.
                if group.isVisible && group.hasBlurLadder && group.matchesBlurContentVariant(bakeContentVariant) && !group.isReflowing {
                    group.hideBlurPresentation()
                } else {
                    group.unbakeBlur()
                }
            } else {
                group.updateBlurPresentation(radius: blur, now: now)
            }
            if Self.parityDebugEnabled {
                print("[parity] i=\(i) canBake=\(inactiveBlurEligible && blurTarget > 0.01 && group.bakedContentIsStatic(now)) baked=\(group.isBlurBaked) static=\(group.bakedContentIsStatic(now)) visible=\(group.isVisible) active=\(group.active) presActive=\(presentationActive) hh=\(highlightHold) ph=\(parallelHighlight) seek=\(seek) entry=\(entryMotionActive) entryUntil=\(String(format: "%.2f", entryAnimationHandoffUntil)) now=\(String(format: "%.2f", now)) reflow=\(group.isReflowing) hover=\(group.isHovered)")
            }
            // Only skip the content refresh while the baked bitmap fully
            // replaces the live subtree on screen and matches the current
            // playing/paused alpha variant. During the initial 0..25%
            // progressive cross-fade or active de-blur, live glyphs stay current.
            let contentIsFrozenOnScreen = group.isLiveContentHiddenByBlur
            let canReuseRasterizedContent = contentIsFrozenOnScreen
                && group.matchesBlurContentVariant(bakeContentVariant)
                && !active
                && !presentationActive
                && !highlightHold
                && !parallelHighlight
                && !seek
                && !entryMotionActive
                && !group.isReflowing
            #endif
            var builtContentThisFrame = false
            if group.isVisible {
                if !canReuseRasterizedContent {
                    if group.main.words.isEmpty && !group.layout.main.words.isEmpty {
                        builtContentThisFrame = true
                    }
                    group.main.ensureContent(cache:cache,scale:scale,config:configuration,now:now)
                    group.background?.ensureContent(cache:cache,scale:scale,config:configuration,now:now)
                        group.main.update(now:now,media:animationTime,floatTime:floatTime,active:group.active,alpha:group.alpha,background:prepared[i].main.isBackground,config:configuration,playing:clock.isPlaying,seek:seek,highlightHold:highlightHold,highlightCatchUpProgress:highlightCatchUpProgress,highlightFadeDuration:highlightFadeDuration,preserveHighlight:parallelHighlight)
                }
                if let background = group.background {
                    // For a background-first group, AMLL's negative margin
                    // keeps the visual bottom of the chorus attached to the
                    // main line while it is scaled and revealed.  Recreate
                    // that relation in points instead of letting the two
                    // layers drift independently.
                    //
                    // `main.root` is vertically centered. Resolve the scaled
                    // main bounds first, then attach the background to those
                    // bounds with the fixed group gap so scale transitions
                    // never introduce sub-point background jitter.
                    let mainHeight = group.layout.main.height
                    let mainTop = mainY + (mainHeight-mainHeight*ms)/2
                    let mainBottom = mainTop + mainHeight*ms
                    let by = bgFirst
                        ? mainTop-group.layout.gap-background.layout.height*bs
                        : mainBottom+group.layout.gap
                    group.setBackgroundPresentation(position: CGPoint(x:x,y:by),opacity: Float(reveal))
                    background.setPresentation(
                        anchor: CGPoint(x:duet ? 1 : 0,y:0),
                        position: CGPoint(x:duet ? background.layout.width : 0,y:0),
                        scale: bs
                    )
                    background.setOpacity(1)
                    if !canReuseRasterizedContent {
                        background.update(now:now,media:animationTime,floatTime:floatTime,active:group.active,alpha:group.alpha,background:true,config:configuration,playing:clock.isPlaying,seek:seek,highlightHold:highlightHold,highlightCatchUpProgress:highlightCatchUpProgress,highlightFadeDuration:highlightFadeDuration,preserveHighlight:parallelHighlight)
                    }
                }
            } else {
                let prewarmBottom = bounds.height + configuration.overscan + max(180.0, configuration.fontSize * 6)
                if y + heights[i] < -configuration.overscan || y > prewarmBottom {
                    group.unbakeBlur()
                    group.main.discardContent()
                    group.background?.discardContent()
                }
            }
            #if os(macOS)
            if canBake, bakeBudget > 0,
               group.bakeBlur(radius: blur, scale: backingScale, renderScale: renderScale, context: imageContext, colorSpace: displayColorSpace, tolerance: 0.12) {
                bakeBudget -= 1
            }
            if !group.isBlurBaked {
                if blur > 0.01 && abs(blur - group.appliedBlur) > 0.001 {
                    if group.blurFilter == nil { group.blurFilter = CIFilter(name:"CIGaussianBlur") }
                    group.blurFilter?.setValue(blur,forKey:kCIInputRadiusKey)
                    group.root.filters = group.blurFilter.map { [$0.copy() as! CIFilter] }
                    group.appliedBlur = blur
                } else if blur <= 0.01 && group.appliedBlur != 0 {
                    group.root.filters = nil
                    group.appliedBlur = 0
                }
            }
            let rasterizeEligible = configuration.bakeSettledBlur
                ? (canRasterize && !group.isBlurBaked && blur <= 0.01)
                : canRasterize
            group.setRasterized(rasterizeEligible, scale: scale)
            #elseif os(iOS)
            // Skip `bakedContentIsStatic` and `bakeBlur` completely when this
            // row already has a matching canonical blur ladder (eliminates
            // per-frame word/glyph settling walks on every blurred row).
            if inactiveBlurEligible,
               blurTarget > 0.01,
               !builtContentThisFrame,
               bakeBudget > 0,
               !group.hasValidBlurLadder(radius: bakeRadius, scale: bakeScale, tolerance: 0.3, contentVariant: bakeContentVariant),
               group.bakedContentIsStatic(now),
               group.bakeBlur(radius: bakeRadius, scale: bakeScale, renderScale: renderScale, colorSpace: displayColorSpace, tolerance: 0.3, animateRevealDuration: revealDuration, now: now, contentVariant: bakeContentVariant) {
                bakeBudget -= 1
            }
            // Keep rasterization for static sharp rows only: a baked row is a
            // single image already.
            let rasterizeEligible = canRasterize && !group.isBlurBaked
            group.setRasterized(rasterizeEligible, scale: scale)
            #endif
            if !Self.haltSwitch.isEmpty {
                if clock.isPlaying {
                    if haltPlayStart.isInfinite { haltPlayStart = now }
                } else {
                    haltPlayStart = .infinity
                }
                let armed = Self.haltAfterSec <= 0 || (now - haltPlayStart) >= Self.haltAfterSec
                let wasBaked = haltBakedState[i] ?? false
                let isBakedNow = group.isBlurBaked
                haltBakedState[i] = isBakedNow
                if armed && ((Self.haltSwitch == "unbake" && wasBaked && !isBakedNow)
                    || (Self.haltSwitch == "bake" && !wasBaked && isBakedNow)) {
                    let msg = "[MelismaKit/halt] \(Self.haltSwitch) row=\(i) blur=\(String(format: "%.2f", blur)) y=\(String(format: "%.0f", y))\n"
                    try? msg.write(toFile: "/tmp/melismakit_halt.log", atomically: true, encoding: .utf8)
                    print(msg)
                    stopDisplayLink()
                }
            }
            frames.append(.init(index:i,y:y,height:heights[i],scale:ms,backgroundScale:bs,backgroundSlide:0,opacity:group.opacity.value(now),blur:blur,active:group.active,maskPosition:group.main.renderedCursor))
            if target+layoutHeights[i]>=0 && !seekCascade { stagger += baseDelay; if i>=focus { baseDelay /= 1.05 } }
        }
        if runningEntryAnimation != nil,
           groups.allSatisfy({ $0.y.settled(now) && $0.scale.settled(now) }) {
            runningEntryAnimation = nil
            entryAnimationHandoffUntil = now + 0.18
            for group in groups { group.entryDelayUntil = 0 }
        }
        if runningEntryAnimation == nil, now >= entryAnimationHandoffUntil {
            entryAnimationHandoffUntil = 0
        }
        let introMarkerY: Double? = {
            guard introInterlude else { return nil }
            if configuration.motion.focusInterludeSlot, configuration.alignAnchor == .top {
                let slotTop = bounds.height * configuration.alignPosition - interaction.offset - alignOffset
                return slotTop + interludeMarkerMargin + interludeMarkerHeight / 2
            }
            // `LyricsInterludeFrame.y` is a center coordinate. Resolve the
            // normal focused row first, then remove the intro virtual slot
            // from its offset. This keeps .top/.center/.bottom semantics
            // identical for the marker and the real active line.
            let focusOffsetWithoutIntro = offsets[focusIndex] - gapHeight
            var normalOrigin = bounds.height*configuration.alignPosition - focusOffsetWithoutIntro
            if configuration.alignAnchor == .center { normalOrigin -= anchorHeight/2 }
            if configuration.alignAnchor == .bottom { normalOrigin -= anchorHeight }
            // The dots are centred on the same active-row anchor that the
            // first lyric will use after the intro slot is removed.
            return normalOrigin + anchorHeight/2 - interaction.offset - alignOffset
        }()
        let interludeFrame = shouldInsertInterludeGap
            ? updateDots(
                snapshot,
                media: media,
                now: now,
                frames: frames,
                leadingXs: leadingXs,
                introMarkerY: introMarkerY
            )
            : {
                if let identity = gapIdentity, !identity.range.contains(media) {
                    gapIdentity = nil
                    gapLastMedia = -Double.infinity
                }
                setDotsHidden(true)
                return nil
            }()
        let bottomText = configuration.bottomText
        if lastBottomText != bottomText {
            bottom.string = bottomText
            lastBottomText = bottomText
        }
        let bottomFontSize = CGFloat(max(10, configuration.fontSize * 0.5))
        if lastBottomFontSize != bottomFontSize {
            bottom.fontSize = bottomFontSize
            lastBottomFontSize = bottomFontSize
        }
        if lastBottomContentsScale != scale {
            bottom.contentsScale = scale
            lastBottomContentsScale = scale
        }
        // An empty bottom caption is not rendered. Do not move its text layer
        // along with every lyric frame; re-enable frame tracking when a
        // caption is configured later.
        if bottomText.isEmpty {
            lastBottomFrame = nil
        } else {
            let bottomFrame = CGRect(
                x: 20,
                y: origin + (offsets.last ?? 0) + configuration.fontSize,
                width: max(0, bounds.width - 40),
                height: configuration.fontSize * 2
            )
            if lastBottomFrame != bottomFrame {
                bottom.frame = bottomFrame
                lastBottomFrame = bottomFrame
            }
        }
        CATransaction.commit()
        let result = LyricsFrame(timeline:snapshot,groups:frames,interlude:interludeFrame,following:!interaction.suspended,glyphCacheBytes:cache.bytes,glyphCacheMisses:cache.misses,layoutCount:layoutEngine.layoutCount,renderMilliseconds:(CACurrentMediaTime()-started)*1000)
        lastFrame = result; onFrame?(result); return result
    }

    private func startPendingEntryAnimation(
        focus: Int,
        origin: Double,
        offsets: [Double],
        snapshot: LyricsTimelineSnapshot,
        now: Double
    ) {
        guard let pending = pendingEntryAnimation else { return }
        guard !groups.isEmpty else {
            pendingEntryAnimation = nil
            return
        }

        pendingEntryAnimation = nil
        runningEntryAnimation = pending
        let entryFocus = min(max(0, focus), max(0, groups.count-1))

        switch pending {
        case .load:
            // Groups are created below the viewport. A small initial scale
            // gives the spring rise a little depth without affecting the
            // authored text layout. Do not gate this on clock.isPlaying: a
            // real track change can install its lyric document during the
            // transport's short paused/loading handoff. Cancelling here turns
            // the whole entrance into the hard seek snap seen on true track
            // changes, while same-track replay happens to keep playing=true.
            let initialScale = configuration.scale ? 0.94 : 1
            // Re-arm the position track explicitly. A document can be
            // reloaded while the previous frame is still visible, so relying
            // only on GroupLayers' construction-time value can leave the new
            // entry starting at (or already settled on) its final target.
            let entryStartY = max(1, bounds.height * 2)
            for (i, group) in groups.enumerated() {
                group.y.snap(entryStartY, at: now)
                group.entryDelayUntil = now + min(0.28, Double(max(0, i-entryFocus))*0.04)
                group.scale.snap(initialScale,at:now)
            }
        case .wake:
            // The focused row starts exactly at its normal target. Rows above
            // begin farther above and rows below farther below, then both sides
            // move inward so the initial state has expanded line spacing.
            let spacing = min(180, max(20, configuration.fontSize*0.9))
            for i in groups.indices {
                let target = origin + (offsets.indices.contains(i) ? offsets[i] : 0)
                let distance = Double(abs(i-entryFocus))
                let direction: Double
                if i < entryFocus { direction = -1 }
                else if i > entryFocus { direction = 1 }
                else { direction = 0 }
                groups[i].y.snap(target + direction*distance*spacing,at:now)
                groups[i].entryDelayUntil = now + min(0.24, distance*0.04)

                let presentationActive = snapshot.playing.contains(i)
                    || snapshot.highlighted.contains(i)
                let normalScale = configuration.scale && clock.isPlaying
                    && !presentationActive ? 0.97 : 1
                groups[i].scale.snap(configuration.scale ? min(normalScale,0.97) : normalScale,at:now)
            }
        }
    }

    /// Build one upcoming row before its entry spring reaches the viewport.
    /// Visible rows still build immediately; this spreads their first glyph
    /// rasterization across the preceding display ticks without delaying text.
    private func prewarmEntryContent(focus: Int, origin: Double, offsets: [Double], now: Double, scale: Double) {
        let top = -configuration.overscan
        let bottom = bounds.height + configuration.overscan
        let candidate = groups.indices.lazy.filter { index in
            let group = self.groups[index]
            let needsMain = group.main.words.isEmpty && !group.layout.main.words.isEmpty
            let needsBackground = group.background.map { $0.words.isEmpty && !$0.layout.words.isEmpty } ?? false
            guard needsMain || needsBackground else { return false }
            let target = origin + offsets[index]
            guard target <= bottom, target + group.layout.expandedHeight >= top else { return false }
            let current = group.y.value(now)
            return current > bottom || current + group.layout.expandedHeight < top
        }.min { abs($0 - focus) < abs($1 - focus) }
        guard let index = candidate else { return }
        groups[index].main.ensureContent(cache: cache, scale: scale, config: configuration, now: now)
        groups[index].background?.ensureContent(cache: cache, scale: scale, config: configuration, now: now)
    }

    /// Prewarm glyphs for upcoming rows sitting just below the visible overscan
    /// band using a strict <= 1.5 ms per-frame time budget. Rasterizing 2-3
    /// uncached glyphs per idle frame avoids the 10-16 ms hitch of building a
    /// full 30-glyph row synchronously in one frame; once all glyphs of a row
    /// are cached, its layer tree builds in < 0.2 ms.
    private func prewarmUpcomingContent(focus: Int, origin: Double, offsets: [Double], now: Double, scale: Double) {
        let overscanBottom = bounds.height + configuration.overscan
        let prewarmBottom = overscanBottom + max(180, configuration.fontSize * 6)
        let deadline = CACurrentMediaTime() + 0.0015
        var rasterizedAny = false
        for index in max(0, focus)..<groups.count {
            let group = groups[index]
            let target = origin + offsets[index]
            if target > prewarmBottom { break }
            guard target > overscanBottom else { continue }
            let needsMain = group.main.words.isEmpty && !group.layout.main.words.isEmpty
            let needsBackground = group.background.map { $0.words.isEmpty && !$0.layout.words.isEmpty } ?? false
            guard needsMain || needsBackground else { continue }
            var allCached = true
            func warmLine(_ layout: LineTextLayout) -> Bool {
                for word in layout.words {
                    for piece in word.pieces where !cache.hasGlyph(piece, scale: scale) {
                        if rasterizedAny && CACurrentMediaTime() >= deadline {
                            allCached = false
                            return false
                        }
                        _ = cache.glyph(piece, scale: scale)
                        rasterizedAny = true
                    }
                }
                for piece in layout.sublines where !cache.hasGlyph(piece, scale: scale) {
                    if rasterizedAny && CACurrentMediaTime() >= deadline {
                        allCached = false
                        return false
                    }
                    _ = cache.glyph(piece, scale: scale)
                    rasterizedAny = true
                }
                return true
            }
            if needsMain, !warmLine(group.layout.main) { return }
            if needsBackground, let bg = group.layout.background, !warmLine(bg) { return }
            if allCached && !rasterizedAny {
                group.main.ensureContent(cache: cache, scale: scale, config: configuration, now: now)
                group.background?.ensureContent(cache: cache, scale: scale, config: configuration, now: now)
            }
            return
        }
    }

    private func prepareGroupShells(now: Double, scale: Double) {
        groups.forEach { $0.teardown() }
        groups.removeAll(keepingCapacity: true)
        let size = max(10, configuration.fontSize)
        let emptyLine = LineTextLayout(
            words: [], sublines: [], height: size * 1.2,
            width: 0, fontSize: size, isDynamic: false
        )
        let shell = GroupTextLayout(
            main: emptyLine, background: nil, padding: size * 0.4,
            gap: size * 0.3, width: max(1, bounds.width)
        )
        for index in prepared.indices {
            let group = GroupLayers(
                index: index, layout: shell, initialY: bounds.height * 2,
                cache: cache, scale: scale, config: configuration, now: now
            )
            groups.append(group)
            content.insertSublayer(group.root, below: dots)
        }
    }

    private func beginIncrementalReflow(focus: Int) {
        pendingReflowIndices = prepared.indices.sorted {
            let lhs = abs($0 - focus), rhs = abs($1 - focus)
            return lhs == rhs ? $0 < $1 : lhs < rhs
        }
        pendingReflowCursor = 0
        reflowInProgress = !pendingReflowIndices.isEmpty
    }

    @discardableResult
    private func processIncrementalReflow(now: Double, scale: Double, initial: Bool = false) -> Bool {
        guard reflowInProgress, let document else { return false }
        cache.budget = configuration.cacheBudgetBytes
        let started = CACurrentMediaTime()
        var processed = 0
        while pendingReflowCursor < pendingReflowIndices.count {
            if processed >= (initial ? reflowBatchLimit * 2 : reflowBatchLimit) { break }
            if processed > 0 && CACurrentMediaTime() - started >= reflowFrameBudget * (initial ? 2 : 1) { break }
            let index = pendingReflowIndices[pendingReflowCursor]
            pendingReflowCursor += 1
            reflowGroup(at: index, now: now, scale: scale, document: document)
            processed += 1
        }
        if pendingReflowCursor >= pendingReflowIndices.count {
            pendingReflowIndices.removeAll(keepingCapacity: true)
            pendingReflowCursor = 0
            reflowInProgress = false
        }
        return processed > 0
    }

    private func reflowGroup(at index: Int, now: Double, scale: Double, document: LyricsDocument) {
        guard prepared.indices.contains(index) else { return }
        let dynamic = usesVisualWordTiming(prepared[index].main, document: document)
            || prepared[index].background.map { usesVisualWordTiming($0, document: document) } == true
        let layout = layoutEngine.group(
            prepared[index],
            width: max(1, bounds.width),
            config: configuration,
            dynamic: dynamic,
            hasDuet: document.hasDuet
        )
        if index < groups.count {
            groups[index].reflow(layout, cache: cache, scale: scale, config: configuration, now: now, preserveWordMotion: reflowAnimatesContent)
        } else {
            let group = GroupLayers(
                index: index,
                layout: layout,
                initialY: bounds.height * 2,
                cache: cache,
                scale: scale,
                config: configuration,
                now: now
            )
            groups.append(group)
            content.insertSublayer(group.root, below: dots)
        }
    }

    private func setDotsHidden(_ hidden: Bool) {
        guard dotsHidden != hidden else { return }
        dotsHidden = hidden
        dots.isHidden = hidden
        dotLayers.forEach { $0.isHidden = hidden }
    }
    private func updateDots(
        _ snapshot: LyricsTimelineSnapshot,
        media: Double,
        now: Double,
        frames: [LyricsGroupFrame],
        leadingXs: [Double],
        introMarkerY: Double?
    ) -> LyricsInterludeFrame? {
        guard !frames.isEmpty else {
            setDotsHidden(true)
            return nil
        }
        guard let gap = snapshot.interlude else {
            // Once playback has actually left the previous gap, forget its
            // progress so seeking back into that gap gets a correct entrance.
            // A hidden marker caused by scrolling or a cover-blur layer keeps
            // the identity intact and therefore cannot trigger a duplicate
            // entrance on the next visible frame.
            if let identity = gapIdentity, !identity.range.contains(media) {
                gapIdentity = nil
                gapLastMedia = -Double.infinity
            }
            setDotsHidden(true)
            return nil
        }
        guard configuration.effectiveRenderLayer != .highlight,
              !interaction.dotsHidden(now)
        else {
            setDotsHidden(true)
            return nil
        }
        if gap != gapIdentity {
            gapIdentity = gap
            // Anchor the entrance clock to the authored gap start for both
            // profiles so delayed playback callbacks never restart the fade.
            gapEntrance = gap.range.start
            gapLastMedia = max(gap.range.start, media)
        }
        // The host media clock may briefly move backwards when a presentation
        // callback races the display link. Do not rewind the marker's own
        // elapsed time; AMLL advances InterludeDots by positive deltas and
        // therefore keeps an in-flight entrance from replaying.
        let dotsMedia = max(media, gapLastMedia)
        gapLastMedia = dotsMedia
        let sample = interludeSample(
            elapsed: dotsMedia-gapEntrance,
            duration: gap.range.end-gapEntrance,
            profile: configuration.profile
        )
        let dotScale = configuration.interludeDotScale.isFinite
            ? min(4,max(0.25,configuration.interludeDotScale))
            : 1
        let size = max(1,configuration.fontSize*0.3*dotScale)
        let step = size*1.7
        setDotsHidden(false)
        // Entrance and exit are a single global fade. Per-dot progress is
        // represented by the inactive-to-active color below, so all surfaces
        // retain an actual inactive state instead of forcing three bright dots.
        dots.opacity = Float(Curves.clamp(sample.opacity))

        let nextIndex = min(frames.count-1,max(0,gap.anchor+1))
        let leadingX = leadingXs.indices.contains(nextIndex)
            ? leadingXs[nextIndex]
            : configuration.resolvedHorizontalPadding(for: bounds.width)
        let nextLineIsDuet = prepared.indices.contains(nextIndex)
            && prepared[nextIndex].main.isDuet
        let dotWidth = size + step*2
        let dotHeight = interludeMarkerHeight
        // Align the marker with the next singing line: left-edge for a main
        // line and right-edge for a duet line. Keep that edge pinned while the
        // centered layer breathes so the marker does not drift across the row.
        let peakScale = 0.7*1.05
        let pad = configuration.resolvedHorizontalPadding(for: bounds.width)
        let alignmentEdgeX = nextLineIsDuet ? bounds.width-pad : leadingX
        let dotX = nextLineIsDuet
            ? alignmentEdgeX-dotWidth*(1+peakScale)/2
            : alignmentEdgeX+dotWidth*(peakScale-1)/2

        let nextTop = frames[nextIndex].y
        let previousBottom: Double
        if gap.anchor >= 0, frames.indices.contains(gap.anchor) {
            previousBottom = frames[gap.anchor].y + frames[gap.anchor].height
        } else {
            previousBottom = nextTop - interludeSlotHeight
        }
        // The marker is attached to the preceding row's bottom edge with a
        // fixed margin. Intro gaps use the virtual active anchor calculated
        // above; normal gaps use the same slot contract between real rows.
        let centerY = gap.anchor == -1 && introMarkerY != nil
            ? introMarkerY!
            : previousBottom + interludeMarkerMargin + dotHeight/2
        dots.bounds = CGRect(x:0,y:0,width:dotWidth,height:dotHeight)
        dots.position = CGPoint(x:dotX+dotWidth/2,y:centerY)
        dots.transform = CATransform3DMakeScale(sample.scale,sample.scale,1)
        for i in 0..<3 {
            dotLayers[i].frame = CGRect(
                x: Double(i)*step,
                y: (dotHeight-size)/2,
                width: size,
                height: size
            )
            dotLayers[i].cornerRadius = size/2
            // AMLL's walk starts at 0.25. Normalize that baseline to the
            // configured inactive color, then blend toward the exact active
            // main-lyric color as each dot walks in.
            let walk = sample.walk.indices.contains(i) ? sample.walk[i] : 0
            let progress = Curves.clamp((walk-0.25)/0.75)
            dotLayers[i].backgroundColor = interpolateLyricsColor(
                configuration.palette.mainInactive,
                configuration.palette.mainActive,
                progress
            ).cgColor
        }
        return LyricsInterludeFrame(
            anchor: gap.anchor,
            range: gap.range,
            x: dotX,
            y: centerY,
            width: dotWidth,
            height: dotHeight,
            scale: sample.scale,
            opacity: sample.opacity,
            walk: sample.walk
        )
    }

    public func groupIndex(at point: CGPoint) -> Int? {
        let now = previousHost ?? CACurrentMediaTime()
        if let group = groups.first(where: { group in
            guard group.opacity.value(now) > 0.01 else { return false }
            let reveal = group.reveal.value(now)
            let height = group.layout.collapsedHeight
                + (group.layout.expandedHeight - group.layout.collapsedHeight) * reveal
            let y = group.y.value(now)
            return point.y >= y && point.y < y + height
        }) {
            return group.index
        }
        return lastFrame?.groups.first {
            $0.opacity > 0.01 && point.y >= $0.y && point.y < $0.y + $0.height
        }?.index
    }
    private func lyricViewportContains(_ point: CGPoint) -> Bool {
        guard !isPointerInteractionSuppressed,
              bounds.contains(point)
        else { return false }
        // SwiftUI's fullscreen mask/offset can make AppKit's `visibleRect`
        // describe only a lower slice of this layer-backed view. The visual
        // effect is row-gated by `pointerRegionContains`; using `bounds` here
        // keeps the complete lyric column hittable while still rejecting
        // points outside the view or under suppressed overlays.
        return true
    }
    private func pointerRegionContains(_ point: CGPoint) -> Bool {
        guard lyricViewportContains(point) else { return false }
        // The NSView is intentionally taller than the masked fullscreen
        // viewport. Only a rendered lyric row is a hover surface; whitespace,
        // overbleed and the area below the embedded window must stay inert.
        return groupIndex(at: point) != nil
    }
    public func seekTime(forGroup index: Int) -> Double? {
        guard prepared.indices.contains(index) else { return nil }
        return max(0,prepared[index].source.main.range.start+configuration.timing.seekOffset)
    }
    public func scroll(by delta: Double, hostTime: Double = CACurrentMediaTime()) {
        guard delta.isFinite else { return }
        setPointerInside(true,hostTime:hostTime)
        let oldOffset = interaction.offset
        interaction.scroll(delta,now:hostTime,timeline:timeline.snapshot)
        clearUntil = hostTime+configuration.motion.pointerExitDelay
        interaction.offset = max(scrollBoundary.min,min(scrollBoundary.max,interaction.offset))
        let translation = oldOffset-interaction.offset
        for group in groups { group.y.translate(translation) }
        wake()
    }
    public func setPointerInside(_ inside: Bool, hostTime: Double = CACurrentMediaTime()) {
        let nextInside = inside && !isPointerInteractionSuppressed
        hoverInside = nextInside
        if !nextInside {
            clearUntil = hostTime+configuration.motion.pointerExitDelay
            hoveredIndex = nil
            interaction.pointerExited(now: hostTime)
        }
        wake()
    }
    public func setPointerInteractionSuppressed(_ suppressed: Bool, hostTime: Double = CACurrentMediaTime()) {
        guard isPointerInteractionSuppressed != suppressed else {
            if suppressed { setPointerInside(false, hostTime: hostTime) }
            return
        }
        isPointerInteractionSuppressed = suppressed
        if suppressed {
            setPointerInside(false, hostTime: hostTime)
        } else {
            // The overlay may disappear while the mouse is already over a
            // lyric. Reconcile from the authoritative screen position instead
            // of waiting for a new mouse-moved event.
            reconcilePointerTracking(hostTime: hostTime)
        }
    }
    #if os(macOS)
    private func pointerIsInsideWindow(_ window: NSWindow) -> Bool {
        window.isVisible
            && !window.isMiniaturized
            && window.frame.contains(NSEvent.mouseLocation)
    }
    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let window, event.window === window,
              pointerIsInsideWindow(window),
              pointerRegionContains(point),
              let i = groupIndex(at: point),
              let time = seekTime(forGroup:i)
        else {
            setPointerInside(false)
            return
        }
        setPointerInside(true)
        if configuration.tapHighlight, onSeek != nil {
            tapFlashIndex = i
            tapFlashStart = CACurrentMediaTime()
        }
        interaction.resume(); onSeek?(time); wake()
        DispatchQueue.main.async { [weak self] in self?.reconcilePointerTracking() }
    }
    public override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        reconcilePointerTracking()
    }
    public override func scrollWheel(with event: NSEvent) {
        guard lyricViewportContains(convert(event.locationInWindow, from: nil)) else {
            setPointerInside(false)
            return
        }
        let delta = -event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 50)
        scroll(by: delta, hostTime: CACurrentMediaTime())
        onUserScroll?(LyricsScrollEvent(phase: .changed, delta: delta, offset: interaction.offset))
    }
    public override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect:bounds,options:[.activeInActiveApp,.mouseEnteredAndExited,.mouseMoved],owner:self))
    }
    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard lyricViewportContains(point) else { return nil }
        return self
    }
    public override func mouseEntered(with event: NSEvent) { mouseMoved(with:event) }
    public override func mouseExited(with event: NSEvent) { setPointerInside(false) }
    public override func mouseMoved(with event: NSEvent) {
        guard let window, event.window === window, pointerIsInsideWindow(window) else {
            setPointerInside(false)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard pointerRegionContains(point) else {
            setPointerInside(false)
            return
        }
        setPointerInside(true)
        hoveredIndex = groupIndex(at: point)
    }
    private func reconcilePointerTracking(hostTime: Double = CACurrentMediaTime()) {
        guard let window else { return }
        guard !isPointerInteractionSuppressed,
              pointerIsInsideWindow(window)
        else {
            if hoverInside { setPointerInside(false, hostTime: hostTime) }
            return
        }
        let pointInWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let point = convert(pointInWindow, from: nil)
        if pointerRegionContains(point) {
            if !hoverInside { setPointerInside(true, hostTime: hostTime) }
            hoveredIndex = groupIndex(at: point)
        } else if hoverInside {
            setPointerInside(false, hostTime: hostTime)
        }
    }
    public override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard lyricViewportContains(point) else { return nil }
        let menu = NSMenu()
        if pointerRegionContains(point), let i = groupIndex(at: point) {
            let item = menu.addItem(withTitle:copyLyricsMenuTitle,action:#selector(copyLyric(_:)),keyEquivalent:""); item.target = self; item.tag = i
        }
        let hostItems = contextMenuItems?() ?? []
        if !hostItems.isEmpty {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            for item in hostItems { menu.addItem(item) }
        }
        return menu.items.isEmpty ? nil : menu
    }
    @objc private func copyLyric(_ sender: NSMenuItem) {
        guard prepared.indices.contains(sender.tag) else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(prepared[sender.tag].source.main.text,forType:.string)
    }
    public func snapshotImage(scale: Double = 2) -> CGImage? {
        layoutSubtreeIfNeeded(); CATransaction.flush()
        let w = max(1,Int(bounds.width*scale)), h = max(1,Int(bounds.height*scale))
        guard let context = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let pixelBounds = CGRect(x:0,y:0,width:w,height:h)
        let backdrop = configuration.backdropColor ?? LyricsColor(0.055,0.075,0.12)
        context.setFillColor(backdrop.cgColor); context.fill(pixelBounds)
        let visible = groups.filter { !$0.root.isHidden }
        let dotsHidden = dots.isHidden, bottomHidden = bottom.isHidden
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer {
            visible.forEach { $0.root.isHidden = false }; dots.isHidden = dotsHidden; bottom.isHidden = bottomHidden
            CATransaction.commit()
        }
        groups.forEach { $0.root.isHidden = true }; dots.isHidden = true; bottom.isHidden = true
        func capture() -> CGImage? {
            guard let bitmap = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            bitmap.scaleBy(x:scale,y:scale); bitmap.translateBy(x:0,y:bounds.height); bitmap.scaleBy(x:1,y:-1)
            hostLayer.render(in:bitmap); return bitmap.makeImage()
        }
        for group in visible {
            group.root.isHidden = false
            if let image = capture() {
                let radius = group.blur.value(previousHost ?? 0)*scale
                let filtered = radius>0.01 ? imageContext.createCGImage(CIImage(cgImage:image).applyingFilter("CIGaussianBlur",parameters:[kCIInputRadiusKey:radius]),from:pixelBounds) : image
                if let filtered { context.draw(filtered,in:pixelBounds) }
            }
            group.root.isHidden = true
        }
        dots.isHidden = dotsHidden; bottom.isHidden = bottomHidden
        if let image = capture() { context.draw(image,in:pixelBounds) }
        return context.makeImage()
    }
    #elseif os(iOS)
    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // Same gate as AppKit's hit test: the whole lyric column scrolls, while
        // row-level highlighting stays gated by `pointerRegionContains`.
        lyricViewportContains(point)
    }
    /// UIKit has no global pointer location to query; hover gestures deliver
    /// the authoritative pointer state instead.
    private func reconcilePointerTracking(hostTime: Double = CACurrentMediaTime()) {}

    // MARK: Touch and pointer input

    fileprivate func installTouchInteraction() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:)))
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.45
        longPress.isEnabled = onLongPress != nil
        tap.require(toFail: longPress)
        longPressRecognizer = longPress
        addGestureRecognizer(tap); addGestureRecognizer(pan); addGestureRecognizer(hover); addGestureRecognizer(longPress)
        contextMenuDelegate.view = self
        addInteraction(UIContextMenuInteraction(delegate: contextMenuDelegate))
    }
    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, let onLongPress else { return }
        let point = recognizer.location(in: self)
        guard pointerRegionContains(point),
              let i = groupIndex(at: point),
              let time = seekTime(forGroup: i),
              prepared.indices.contains(i) else { return }
        stopFling()
        pressedIndex = nil
        if configuration.tapHighlight {
            tapFlashIndex = i
            tapFlashStart = CACurrentMediaTime()
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onLongPress(LyricsLongPressEvent(groupIndex: i, sourceTime: time, text: prepared[i].source.main.text))
        wake()
    }
    /// A tap on a row seeks to it, like a click on macOS.
    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        let point = recognizer.location(in: self)
        guard pointerRegionContains(point),
              let i = groupIndex(at: point),
              let time = seekTime(forGroup: i)
        else { return }
        stopFling()
        pressedIndex = nil
        if configuration.tapHighlight, onSeek != nil {
            tapFlashIndex = i
            tapFlashStart = CACurrentMediaTime()
        }
        interaction.resume(); onSeek?(time); wake()
    }
    /// Dragging browses the lyrics the way a scroll wheel does on macOS; a
    /// release with speed continues with UIScrollView's normal deceleration.
    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        let now = CACurrentMediaTime()
        switch recognizer.state {
        case .began:
            pressedIndex = nil
            stopFling(exitPointer: false)
            panTranslation = 0
            setPointerInside(true, hostTime: now)
            onUserScroll?(LyricsScrollEvent(phase: .began, delta: 0, offset: interaction.offset))
        case .changed:
            let translation = recognizer.translation(in: self).y
            let delta = -(translation - panTranslation)
            scroll(by: delta, hostTime: now)
            panTranslation = translation
            onUserScroll?(LyricsScrollEvent(phase: .changed, delta: delta, offset: interaction.offset))
        case .ended, .cancelled, .failed:
            let velocity = -recognizer.velocity(in: self).y
            onUserScroll?(LyricsScrollEvent(phase: .ended, delta: 0, offset: interaction.offset))
            if recognizer.state == .ended, abs(velocity) > 60 {
                flingVelocity = velocity; flingLastHost = now; wake()
            } else {
                setPointerInside(false, hostTime: now)
            }
        default: break
        }
    }
    /// iPad pointer hover mirrors the AppKit tracking area.
    @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
        let now = CACurrentMediaTime()
        switch recognizer.state {
        case .began, .changed:
            let point = recognizer.location(in: self)
            if pointerRegionContains(point) {
                if !hoverInside { setPointerInside(true, hostTime: now) }
                hoveredIndex = groupIndex(at: point)
            } else if hoverInside {
                setPointerInside(false, hostTime: now)
            }
        default:
            if hoverInside { setPointerInside(false, hostTime: now) }
        }
    }
    /// Advance an in-flight fling by one display frame.
    fileprivate func advanceFling(_ now: Double) {
        guard flingVelocity != 0, let last = flingLastHost else { return }
        let dt = min(0.05, max(0, now - last))
        flingLastHost = now
        let before = interaction.offset
        scroll(by: flingVelocity * dt, hostTime: now)
        // UIScrollView.DecelerationRate.normal: 0.998 per millisecond.
        flingVelocity *= pow(0.998, dt * 1000)
        if abs(flingVelocity) < 20 || (dt > 0 && abs(interaction.offset - before) < 0.01) {
            stopFling()
        }
    }
    private func stopFling(exitPointer: Bool = true) {
        guard flingVelocity != 0 else { return }
        flingVelocity = 0; flingLastHost = nil
        if exitPointer { setPointerInside(false) }
    }
    fileprivate func copyableText(at point: CGPoint) -> String? {
        guard pointerRegionContains(point), let i = groupIndex(at: point), prepared.indices.contains(i) else { return nil }
        return prepared[i].source.main.text
    }
    /// The long-press menu: copy for the pressed row, then the host's items,
    /// which are offered anywhere in the lyric column.
    fileprivate func contextMenuElements(at point: CGPoint) -> [UIMenuElement] {
        guard lyricViewportContains(point) else { return [] }
        var elements: [UIMenuElement] = []
        if let text = copyableText(at: point) {
            elements.append(UIAction(title: copyLyricsMenuTitle, image: UIImage(systemName: "doc.on.doc")) { _ in UIPasteboard.general.string = text })
        }
        let hostItems = contextMenuItems?() ?? []
        // An inline group draws the separator between copy and host items.
        if !hostItems.isEmpty { elements.append(UIMenu(options: .displayInline, children: hostItems)) }
        return elements
    }
    public func snapshotImage(scale: Double = 2) -> CGImage? {
        layoutIfNeeded()
        CATransaction.flush()
        let w = max(1,Int(bounds.width*scale)), h = max(1,Int(bounds.height*scale))
        guard let context = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let pixelBounds = CGRect(x:0,y:0,width:w,height:h)
        let backdrop = configuration.backdropColor ?? LyricsColor(0.055,0.075,0.12)
        context.setFillColor(backdrop.cgColor); context.fill(pixelBounds)
        // A row still waiting for its bake is drawn sharp by CALayer.render(in:);
        // blur it here so the export matches what the row will settle into.
        let visible = groups.filter { !$0.root.isHidden }
        let dotsHidden = dots.isHidden, bottomHidden = bottom.isHidden
        // The backdrop is already filled above. Left on `content`, it would make
        // every per-row capture opaque and the last one would cover the rows.
        let contentBackground = content.backgroundColor
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer {
            visible.forEach { $0.root.isHidden = false }; dots.isHidden = dotsHidden; bottom.isHidden = bottomHidden
            content.backgroundColor = contentBackground
            CATransaction.commit()
        }
        groups.forEach { $0.root.isHidden = true }; dots.isHidden = true; bottom.isHidden = true
        content.backgroundColor = nil
        func capture() -> CGImage? {
            guard let bitmap = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            bitmap.scaleBy(x:scale,y:scale); bitmap.translateBy(x:0,y:bounds.height); bitmap.scaleBy(x:1,y:-1)
            hostLayer.render(in:bitmap); return bitmap.makeImage()
        }
        for group in visible {
            group.root.isHidden = false
            if let image = capture() {
                let radius = group.isBlurBaked ? 0 : group.blur.value(previousHost ?? 0)*scale
                let filtered = radius>0.01 ? GroupLayers.gaussianApproximation(image,sigma:radius) : image
                if let filtered { context.draw(filtered,in:pixelBounds) }
            }
            group.root.isHidden = true
        }
        dots.isHidden = dotsHidden; bottom.isHidden = bottomHidden
        if let image = capture() { context.draw(image,in:pixelBounds) }
        return context.makeImage()
    }
    #endif
}
