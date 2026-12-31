#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
import CoreText
import Metal
import QuartzCore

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

private struct ReduceMotionTransition {
    var startTime: Double
    var duration: Double
    var fadeOutStartOpacity: Double = 1
    var heldOrigin: Double
    var heldFocus: Int
    var snapped: Bool

    var halfDuration: Double { duration * 0.5 }
    var fadeOutDuration: Double { halfDuration * fadeOutStartOpacity }

    func fadeInOpacity(at now: Double) -> Double {
        Curves.ease.value(at: Curves.clamp((now - startTime - fadeOutDuration) / halfDuration))
    }
}

/// Only lines with real word/ruby boundaries — or isolated single-word lines
/// inside an already word-timed document — use word-level sweep timing.
/// Line-timed documents and multi-word single-span lines stay on whole-line
/// highlighting instead of synthesizing pseudo word-by-word sweep.
func usesVisualWordTiming(_ line: LyricLine, document: LyricsDocument) -> Bool {
    usesVisualWordTiming(line, mode: document.effectiveTimingMode)
}

private func usesVisualWordTiming(_ line: LyricLine, mode: LyricsTimingMode) -> Bool {
    if line.hasEffectiveWordTiming { return true }
    guard mode == .word,
          line.isWordTimed,
          line.words.count == 1,
          let raw = line.words.first?.text else { return false }
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return false }
    let hasCJKOrKana = trimmed.unicodeScalars.contains {
        (0x2E80...0x9FFF).contains($0.value)
            || (0xAC00...0xD7AF).contains($0.value)
            || (0xF900...0xFAFF).contains($0.value)
            || (0x3040...0x30FF).contains($0.value)
    }
    return !hasCJKOrKana || trimmed.count <= 3
}

/// Native lyrics surface for macOS (AppKit) and iOS (UIKit).
///
/// The view owns the scene graph, the display link and the clock; it renders
/// through a single transparent `CAMetalLayer`. Every frame the main thread
/// folds the scene into an immutable `LyricsRenderSnapshot` and hands it to a
/// serial render queue, which owns the drawable and the GPU work.
@MainActor public final class LyricsView: MelismaPlatformView {
    public var configuration = LyricsConfiguration() {
        didSet {
            let dirty = configuration.diff(from: oldValue)
            guard !dirty.isEmpty else { return }
            if dirty.contains(.cache) {
                cache.budget = configuration.resolvedCacheBudgetBytes
            }
            if dirty.contains(.timeline) {
                rebuildTimeline()
            }
            if dirty.contains(.outro) {
                recomputeOutroQualification()
            }
            if dirty.contains(.layout) {
                if configuration.typography != oldValue.typography {
                    // Do not retain the entire song at every scrubbed weight.
                    layoutEngine.clear()
                    updatingTypography = true
                }
                layoutDirty = true
                animatedContentReflowPending = dirty.contains(.contentToggle)
                    || configuration.layout.horizontalAlignment != oldValue.layout.horizontalAlignment
            }
            if dirty.contains(.rasterReset) {
                // A full atlas reset is only needed when the rasterisation
                // scale changes; palette/effect changes are resolved per frame.
                if abs(configuration.resolvedRenderScale - lastRasterScale) > 0.0001 {
                    glyphAtlas?.reset()
                    lastRasterScale = configuration.resolvedRenderScale
                }
            }
            wake()
        }
    }

    // MARK: Interaction & State Callbacks

    public var onLineTap: ((LyricsLineTapEvent) -> Void)?
    /// Handles a long press on a lyric row (both macOS and iOS).
    /// When set on iOS, suppresses the built-in copy context menu.
    public var onLongPress: ((LyricsLongPressEvent) -> Void)? {
        didSet {
            #if os(iOS)
            longPressRecognizer?.isEnabled = onLongPress != nil
            #elseif os(macOS)
            macLongPressRecognizer?.isEnabled = onLongPress != nil
            #endif
        }
    }
    /// Reports user-initiated manual scroll gestures with complete `.began` / `.changed` / `.ended` phases on both macOS and iOS.
    public var onUserScroll: ((LyricsScrollEvent) -> Void)?
    /// Edge-triggered notification emitted ONLY when `outroState` changes.
    public var onOutroStateChange: ((LyricsOutroState) -> Void)?
    public var onFrame: ((LyricsFrame) -> Void)?

    // MARK: Context Menu

    /// Title of the built-in item that copies the clicked or pressed row.
    public var copyLyricsMenuTitle = "Copy lyrics"
    /// Title of the built-in item that shows or hides the translation rows.
    public var translationMenuTitle = "Translation"
    /// Title of the built-in item that shows or hides the romanization rows.
    public var romanizationMenuTitle = "Romanization"
    /// Shows the built-in translation / romanization row toggles whenever the document carries those layers.
    public var showsRowVisibilityMenuItems = true
    /// Reports a built-in row visibility toggle so the host can mirror it into its own configuration.
    public var onRowVisibilityChange: ((LyricsRowVisibility) -> Void)?
    /// Host items appended to the context menu with exact row/whitespace context.
    public var contextMenuProvider: ((LyricsMenuContext) -> [MelismaPlatformMenuItem])?

    // MARK: Read-Only State

    public private(set) var document: LyricsDocument?
    /// Resolved media duration: host-supplied override takes priority over `document.mediaDuration`.
    public var mediaDuration: Double? {
        OutroController.effectiveMediaDuration(document: document, hostOverride: hostMediaDuration)
    }
    public private(set) var lastFrame: LyricsFrame?
    public var outroState: LyricsOutroState { outroController.state }
    public var automaticDisplayUpdates = true {
        didSet {
            guard automaticDisplayUpdates != oldValue else { return }
            redrawBackdropWithoutDocument()
            wake()
        }
    }
    /// Called on the main thread at the start of every rendered frame, before
    /// the scene is folded. Composite hosts use it to sample per-frame inputs
    /// such as audio energy without a SwiftUI invalidation.
    public var willRenderFrame: (() -> Void)?
    public var isDisplayUpdateRunning: Bool { displayLink != nil }
    public var isFollowing: Bool { !interaction.suspended }

    #if os(macOS)
    /// True while a host overlay owns the pointer above the lyric surface (macOS).
    public private(set) var isPointerInteractionSuppressed = false
    public override var isFlipped: Bool { true }
    public override var acceptsFirstResponder: Bool { true }
    #else
    private var isPointerInteractionSuppressed = false
    #endif

    // MARK: Internal Test / Diagnostic Probes

    var diagnosticTimings: [LyricGroup] { prepared.map(\.displayGroup) }
    var preparedRuntimeLineIDs: [LyricRuntimeID] { prepared.map(\.mainID) }
    var preparedRuntimeWordIDs: [[LyricRuntimeID]] { prepared.map(\.mainWordIDs) }
    /// Overrides the system Reduce Motion setting for hosts that already
    /// resolved it themselves (SwiftUI environment, custom settings panes).
    public var reduceMotionOverride: Bool? {
        didSet {
            guard reduceMotionOverride != oldValue else { return }
            wake()
        }
    }
    var effectiveReduceMotion: Bool {
        if let reduceMotionOverride { return reduceMotionOverride }
        #if os(macOS)
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #else
        return UIAccessibility.isReduceMotionEnabled
        #endif
    }
    /// Overrides the system Low Power Mode state (`ProcessInfo.processInfo.isLowPowerModeEnabled`).
    /// Leave `nil` (default) to follow the system setting automatically.
    public var lowPowerModeOverride: Bool? {
        didSet {
            guard lowPowerModeOverride != oldValue else { return }
            wake()
        }
    }
    private var systemLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    var effectiveLowPowerMode: Bool { lowPowerModeOverride ?? systemLowPowerMode }
    var effectiveFPSCap: Int {
        configuration.effectiveFPSCap(lowPowerMode: effectiveLowPowerMode)
    }

    var resolvedIsDarkAppearance: Bool {
        #if os(macOS)
        let match = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        return match == .darkAqua
        #else
        return traitCollection.userInterfaceStyle == .dark
        #endif
    }

    var resolvedPalette: LyricsPalette {
        // Dark ink contributes almost nothing under additive compositing.
        // Match the Playground's fluid stage even when the window uses Aqua.
        let usesLightInk = isComposingIntoExternalSurface && effectiveSurfaceBlend == .plusLighter
        return configuration.resolvedPalette(isDarkAppearance: usesLightInk || resolvedIsDarkAppearance)
    }

    var areInterludeDotLayersVisible: Bool { dotsVisible }
    var glyphContentGroupIndices: [Int] { groups.filter { !$0.main.words.isEmpty }.map(\.index) }
    var blurredGroupIndices: [Int] { blurredIndices }
    /// Per-row focus brightness factor handed to the scene, for regression tests.
    var groupFocusAlphas: [Double] { groups.map(\.alpha) }
    var shadowGlowGlyphCount: Int { glowGlyphCount }
    /// True while the glyph atlas still has masks queued for rasterisation.
    var hasPendingGlyphRasterization: Bool { glyphAtlas?.hasPendingRasterization ?? false }
    var glyphAtlasBytes: Int { glyphAtlas?.residentBytes ?? 0 }
    /// Latest rendered snapshot, for diagnostics and offscreen tooling.
    var lastRenderSnapshot: LyricsRenderSnapshot? { surface?.lastSnapshot }
    var glyphAtlasPages: Int { glyphAtlas?.pageCount ?? 0 }

    /// When `true`, the view leaves `surfaceBlendMode` to the host's layer stack
    /// instead of compositing it natively.
    public var defersSurfaceBlendToHost = false

    /// The part of this view that can currently be seen, in points of the
    /// view's own coordinates (top-left origin on macOS and iOS). `nil`, the
    /// default, draws the full `bounds`.
    ///
    /// Set it when the view extends past a host mask, so that the hidden part
    /// takes no drawable memory. Layout, scrolling, row culling, overscan, edge
    /// fades, entry and exit motion, hit testing and `snapshotImage(scale:)`
    /// keep using the full `bounds`, and the pixels inside the rect do not
    /// change. (Bit-identical for a rect that starts at the view's top left;
    /// elsewhere the GPU may round a glyph vertex to the next 1/256 pixel, which
    /// changes a few edge pixels by less than two 8-bit steps.) The rect is clipped to `bounds`. It is not a mask: the view
    /// may draw some content outside it.
    ///
    /// Before an area is revealed with an animation, set the final, larger rect
    /// once; after an area was covered, set the smaller one when the animation
    /// ends. If the rect does change on every frame, the drawable grows in
    /// steps and is trimmed 0.5 s after the last change.
    ///
    /// Main actor only. Has no effect while `MelismaStage` owns the drawable.
    public var visibleCanvasRect: CGRect? {
        didSet {
            guard visibleCanvasRect != oldValue else { return }
            // A null rect is a valid answer: nothing is visible.
            let isNumber = visibleCanvasRect.map { ![$0.minX, $0.minY, $0.width, $0.height].contains(where: \.isNaN) }
            surface?.visibleRect = isNumber == true ? visibleCanvasRect : nil
            redrawBackdropWithoutDocument()
            wake()
        }
    }

    /// Uses an 8-bit drawable, half the size of the default 16-bit one.
    ///
    /// The canvas is still blended in 16-bit float and is converted once, to
    /// Display P3 with a dither pattern fixed to the pixels of the view. Blur
    /// and glow textures stay 16-bit. Stored values stay within one 8-bit step of
    /// the default; a display deeper than 8 bits shows finer steps without it.
    /// Set it before the view appears: the first use compiles pipelines, and
    /// each change reallocates the drawables.
    ///
    /// Defaults to `true`. Set to `false` to store 16-bit float drawables.
    /// Main actor only. GPUs that cannot read the canvas inside a render pass
    /// (the iOS simulator) keep the 16-bit drawable. Has no effect on
    /// `snapshotImage(scale:)` or while `MelismaStage` owns the drawable.
    public var prefersCompactDrawable = true {
        didSet {
            guard prefersCompactDrawable != oldValue else { return }
            surface?.setCompactDrawables(prefersCompactDrawable)
            redrawBackdropWithoutDocument()
            wake()
        }
    }

    // MARK: Private State

    weak var boundController: LyricsController?
    // These derived facts scan the document. Resolve once per install, not
    // once per reflowed row (quadratic for line-only, non-duet documents).
    private var documentTimingMode: LyricsTimingMode = .line
    private var documentHasDuet = false
    private var hostMediaDuration: Double?
    private var outroController = OutroController()
    private var prepared: [PreparedGroup] = []
    private var preparedBackgroundFirst: [Bool] = []
    private var timeline = LyricsTimeline(bounds: [], advanceStrategy: .adaptive)
    private var clock = LyricsClock()
    // Set only at an anchor boundary, after predicting with the previous rate.
    internal var playbackRate: Double {
        get { clock.rate }
        set { clock.rate = newValue.isFinite && newValue > 0 ? newValue : 1 }
    }
    private var interaction = LyricsInteraction()
    private let layoutEngine = TextLayoutEngine()
    let cache = GlyphCache()

    private var groups: [GroupNode] = []
    private var displayLink: CADisplayLink?
    private let displayTarget = DisplayTarget()
    private var observations: [NSObjectProtocol] = []
    private var accessibilityObservations: [NSObjectProtocol] = []
    private var powerStateObserver: NSObjectProtocol?
    private var layoutDirty = true
    private var updatingTypography = false
    private var waitingForVisibleGlyphs = false
    private var lastSize = CGSize.zero
    private var lastScale = 0.0
    private var lastRasterScale = 1.0
    private var pendingReflowIndices: [Int] = []
    private var pendingReflowCursor = 0
    private var reflowInProgress = false
    private var animatedContentReflowPending = false
    private var reflowAnimatesContent = false
    private let reflowBatchLimit = 4
    private let reflowFrameBudget: Double = 0.004
    private var previousHost: Double?
    private var seekPending = true
    private var pendingSeekMotion: LyricsSeekMotion = .immediate
    private var cascadeUntil = 0.0
    private var followPending = false
    private var returnSpring: SpringParameters?
    private var hoverInside = false

    #if os(macOS)
    private var macScrollGestureActive = false
    private var macLongPressRecognizer: NSPressGestureRecognizer?
    #endif
    #if os(iOS)
    private let touchScroll = LyricsScrollView()
    private let contextMenuDelegate = LyricsContextMenuDelegate()
    private var longPressRecognizer: UILongPressGestureRecognizer?
    #endif

    private var pointerExitClearUntil = -Double.infinity
    private var hoveredIndex: Int?
    private var pressedIndex: Int?
    private var tapFlashIndex: Int?
    private var tapFlashStart = -Double.infinity
    private static let tapFlashHoldDuration = 0.14
    private static let tapHighlightMaxOpacity: Double = 0.14
    private var gapIdentity: LyricInterlude?
    private var gapEntrance = 0.0
    private var gapLastMedia = -Double.infinity
    private var lastFocus = -1
    private var lastFocusedInterlude = false
    private var lastFocusTime: Double?
    private var pendingEntryAnimation: LyricsEntryAnimation?
    private var runningEntryAnimation: LyricsEntryAnimation?
    private var entryAnimationHandoffUntil = 0.0
    private var reduceMotionTransition: ReduceMotionTransition?
    private var reduceMotionLastOrigin: Double?
    private var reduceMotionLastFocus: Int?
    private var rendering = false
    private var scrollBoundary = (min: 0.0, max: 0.0)
    private var currentExitOffset: Double = 0

    private(set) var surface: LyricsMetalSurface?
    private var glyphAtlas: GlyphAtlas? { surface?.atlas }
    private var renderQueue: MetalRenderQueue? { surface?.queue }
    private var footerPlacement: GlyphPlacement?
    private var footerKey: String?
    private var dotsVisible = false
    private var blurredIndices: [Int] = []
    private var glowGlyphCount = 0

    private var effectiveFontSize: Double {
        configuration.resolvedFontSize(for: bounds.width)
    }

    private var entryPositionSpring: SpringParameters {
        configuration.effectivePositionSpring
    }

    private var interludeMarkerHeight: Double {
        max(10, effectiveFontSize)
    }

    private var interludeMarkerMargin: Double {
        interludeMarkerHeight * 0.4
    }

    private var interludeSlotHeight: Double {
        interludeMarkerHeight + interludeMarkerMargin * 2
    }

    // MARK: - Lifecycle

    public override init(frame frameRect: CGRect) { super.init(frame: frameRect); setUp() }
    public required init?(coder: NSCoder) { super.init(coder: coder); setUp() }

    private func setUp() {
        cache.budget = configuration.resolvedCacheBudgetBytes
        lastRasterScale = configuration.resolvedRenderScale
        #if os(macOS)
        wantsLayer = true
        #endif
        configureMetalSurface()
        displayTarget.view = self
        #if os(macOS)
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("Lyrics")
        installMacGestures()
        accessibilityObservations.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.wake() }
            }
        )
        #elseif os(iOS)
        isAccessibilityElement = true; accessibilityLabel = "Lyrics"
        isOpaque = false; backgroundColor = .clear
        installTouchInteraction()
        accessibilityObservations.append(
            NotificationCenter.default.addObserver(
                forName: UIAccessibility.reduceMotionStatusDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.wake() }
            }
        )
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: LyricsView, _) in
            self.wake()
        }
        #endif
        powerStateObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let oldState = self.effectiveLowPowerMode
                self.systemLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
                if oldState != self.effectiveLowPowerMode { self.wake() }
            }
        }
    }

    /// Builds the Metal surface, shader pipelines, glyph atlas and render queue.
    private func configureMetalSurface() {
        #if os(iOS)
        guard let layer = layer as? CAMetalLayer else { return }
        #else
        guard let layer = self.layer as? CAMetalLayer else { return }
        #endif
        surface = LyricsMetalSurface(layer: layer, scale: platformBackingScale, cache: cache, compact: prefersCompactDrawable)
        surface?.atlas.onGlyphsReady = { [weak self] in self?.wake() }
    }

    #if os(macOS)
    public override func makeBackingLayer() -> CALayer { CAMetalLayer() }
    #endif

    #if os(iOS)
    public override class var layerClass: AnyClass { CAMetalLayer.self }
    #endif

    deinit {
        displayLink?.invalidate()
        observations.forEach(NotificationCenter.default.removeObserver)
        if let powerStateObserver {
            NotificationCenter.default.removeObserver(powerStateObserver)
        }
        #if os(macOS)
        accessibilityObservations.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        #else
        accessibilityObservations.forEach(NotificationCenter.default.removeObserver)
        #endif
        groups.removeAll()
        cache.removeAll()
        layoutEngine.clear()
    }

    // MARK: - Document

    /// Parsing succeeds before the previous document/surface is changed.
    public func load(
        ttml data: Data,
        mediaDuration: Double? = nil,
        time: Double = 0,
        playing: Bool = false,
        hostTime: Double = CACurrentMediaTime()
    ) throws {
        let decoded = try TTMLDecoder().decode(data)
        install(document: decoded, mediaDuration: mediaDuration, time: time, playing: playing, hostTime: hostTime)
    }

    /// Install a parsed `LyricsDocument` on the main actor.
    public func install(
        document: LyricsDocument,
        mediaDuration: Double? = nil,
        time: Double = 0,
        playing: Bool = false,
        hostTime: Double = CACurrentMediaTime()
    ) {
        cache.budget = configuration.resolvedCacheBudgetBytes
        cache.removeAll()
        glyphAtlas?.reset()
        updatingTypography = false
        waitingForVisibleGlyphs = false
        layoutEngine.beginInstall()
        self.document = document
        documentTimingMode = document.effectiveTimingMode
        documentHasDuet = document.hasDuet
        self.hostMediaDuration = sanitizeMediaDuration(mediaDuration)
        outroController.reset()
        recomputeOutroQualification()
        groups.removeAll()
        rebuildTimeline()
        resetDocumentInteraction()
        gapIdentity = nil; gapLastMedia = -Double.infinity
        lastFocus = -1; lastFocusedInterlude = false
        pendingEntryAnimation = effectiveReduceMotion ? nil : .load
        runningEntryAnimation = nil
        entryAnimationHandoffUntil = 0
        reduceMotionTransition = nil
        reduceMotionLastOrigin = nil
        reduceMotionLastFocus = nil
        let sample = LyricsClock.initialSample(time: time, playing: playing, host: hostTime)
        clock.synchronize(time: sample.time, playing: sample.playing, host: sample.host, force: true)
        previousHost = nil; layoutDirty = true; seekPending = true; lastFrame = nil
        if bounds.width > 0 && bounds.height > 0 { render(at: sample.host) }
        wake()
    }

    /// Clear the current document while retaining clock readiness for a subsequent install.
    public func clear(time: Double = 0, playing: Bool = false, hostTime: Double = CACurrentMediaTime()) {
        document = nil
        updatingTypography = false
        waitingForVisibleGlyphs = false
        hostMediaDuration = nil
        let previousOutro = outroController.state
        outroController.reset()
        prepared.removeAll()
        preparedBackgroundFirst.removeAll()
        timeline = LyricsTimeline(
            bounds: [],
            advanceStrategy: configuration.behavior.timing.advanceStrategy,
            preserveParallelHighlight: configuration.behavior.timing.preservesCompletedParallelHighlight
        )
        groups.removeAll()
        cache.removeAll()
        glyphAtlas?.reset()
        layoutEngine.clear()
        setDotsVisible(false)
        footerPlacement = nil
        footerKey = nil
        let sample = LyricsClock.initialSample(time: time, playing: playing, host: hostTime)
        clock.synchronize(time: sample.time, playing: sample.playing, host: sample.host, force: true)
        resetDocumentInteraction()
        gapIdentity = nil; gapLastMedia = -Double.infinity
        lastFocus = -1; lastFocusedInterlude = false
        pendingEntryAnimation = nil
        runningEntryAnimation = nil
        entryAnimationHandoffUntil = 0
        reduceMotionTransition = nil
        reduceMotionLastOrigin = nil
        reduceMotionLastFocus = nil
        previousHost = nil; layoutDirty = true; seekPending = true; lastFrame = nil
        pendingReflowIndices.removeAll(); pendingReflowCursor = 0; reflowInProgress = false
        submitEmptySnapshot()
        if isComposingIntoExternalSurface { wake() } else { stopDisplayLink() }
        if outroController.state != previousOutro {
            onOutroStateChange?(outroController.state)
        }
    }

    /// Updates the real media duration without reloading the document. Only
    /// rows whose inferred timing changed need new word placements.
    public func setMediaDuration(_ duration: Double?) {
        let sanitized = sanitizeMediaDuration(duration)
        guard sanitized != hostMediaDuration else { return }
        let oldDuration = mediaDuration
        hostMediaDuration = sanitized
        if oldDuration != mediaDuration, let last = prepared.last, last.source.main.range.end == nil {
            // An open trailing line is closed against the next cue, the media
            // duration, or a five-second fallback, in that order. Run the same
            // policy as install (including overlap repair and backing voices).
            let old = prepared
            rebuildTimeline(invalidateLayout: false)
            // Word placements include timing and emphasis envelopes. Rebuild
            // just the affected rows, preserving any outstanding reflow work.
            if !layoutDirty {
                var pending = Set(pendingReflowIndices.dropFirst(pendingReflowCursor))
                for index in prepared.indices where old[index].main != prepared[index].main
                    || old[index].background != prepared[index].background {
                    pending.insert(index)
                }
                pendingReflowIndices = pending.sorted()
                pendingReflowCursor = 0
                reflowInProgress = !pending.isEmpty
            }
        }
        recomputeOutroQualification()
        wake()
    }

    private func sanitizeMediaDuration(_ duration: Double?) -> Double? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        return duration
    }

    private func recomputeOutroQualification() {
        outroController.recomputeQualification(
            document: document,
            hostMediaDuration: hostMediaDuration,
            config: configuration
        )
    }

    @discardableResult
    public func synchronize(time: Double, playing: Bool, rate: Double = 1, seek: Bool = false, motion: LyricsSeekMotion = .immediate, hostTime: Double = CACurrentMediaTime()) -> Double {
        let predicted = clock.time(at: hostTime)
        guard time.isFinite, hostTime.isFinite, rate.isFinite, rate > 0 else { return predicted }
        let requested = max(0, time)
        let playbackTransition = clock.isPlaying != playing
        let discontinuity = abs(requested - predicted) > (playbackTransition ? LyricsClock.backwardsJitterTolerance : 0.5)
            || (clock.isPlaying && playing && requested < predicted - LyricsClock.backwardsJitterTolerance)
        clock.synchronize(
            time: time,
            playing: playing,
            host: hostTime,
            force: seek || discontinuity
        )
        playbackRate = rate
        // An ordinary playing sample can rebase the clock backwards within
        // the same gap. Keep its marker monotonic; updateDots detects a new
        // gap by identity. Explicit seeks and paused/transition scrubs differ.
        if seek || (discontinuity && (playbackTransition || !playing)) {
            gapIdentity = nil
            gapLastMedia = -Double.infinity
        }
        let activeSeekCascade = !seek && !playbackTransition && discontinuity && hostTime < cascadeUntil
        if seek || (discontinuity && !activeSeekCascade) {
            seekPending = true; pendingSeekMotion = motion; resumeFollowing()
            outroController.clearUserReveal()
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

    private func resumeFollowing() {
        #if os(iOS)
        touchScroll.cancelMotion()
        #endif
        interaction.resume()
    }

    private func resetDocumentInteraction() {
        resumeFollowing()
        interaction = LyricsInteraction()
        pendingSeekMotion = .immediate
        cascadeUntil = 0
        followPending = false
        pressedIndex = nil
        tapFlashIndex = nil
        hoveredIndex = nil
    }

    public func followCurrentLyrics() {
        followPending = interaction.suspended
        resumeFollowing()
        outroController.clearUserReveal()
        wake()
    }

    public func prepareWakeEntryAnimation() {
        guard !effectiveReduceMotion,
              document != nil, !groups.isEmpty, lastFrame != nil,
              pendingEntryAnimation == nil, runningEntryAnimation == nil,
              CACurrentMediaTime() >= entryAnimationHandoffUntil
        else { return }
        resumeFollowing()
        pendingEntryAnimation = .wake
        wake()
    }

    /// Stops the display link, waits for the render queue and frees the
    /// blur, glow, glyph and layout caches together with the layer's drawables.
    ///
    /// The view turns transparent, so hide it, remove it or set
    /// `automaticDisplayUpdates` to `false` first. It stays usable: the next
    /// rendered frame restores the canvas size. That frame is requested when the
    /// view is shown or moved to a window again, when `automaticDisplayUpdates`
    /// is turned back on, and by any playback or configuration change.
    ///
    /// Main actor only. While `MelismaStage` owns the drawable, the shared
    /// canvas is left alone.
    public func releaseRenderingResources() {
        #if os(iOS)
        touchScroll.cancelMotion()
        #endif
        displayLink?.invalidate(); displayLink = nil
        surface?.releaseResources()
        groups.removeAll(); cache.removeAll(); layoutDirty = true
        pendingEntryAnimation = nil
        runningEntryAnimation = nil
        entryAnimationHandoffUntil = 0
        reduceMotionTransition = nil
        reduceMotionLastOrigin = nil
        reduceMotionLastFocus = nil
        pendingReflowIndices.removeAll(); pendingReflowCursor = 0; reflowInProgress = false
        layoutEngine.clear()
    }

    /// Prune transient text metrics and reduce glyph cache to half budget during background/routine maintenance.
    public func pruneTransientCaches() {
        cache.prune(targetBytes: configuration.resolvedCacheBudgetBytes / 2)
        layoutEngine.clear()
        for group in groups where !group.isVisible {
            group.main.discardContent()
            group.background?.discardContent()
        }
    }

    private func rebuildTimeline(invalidateLayout: Bool = true) {
        guard let document else { return }
        prepared = TimingPolicy.prepare(document, configuration, mediaDurationOverride: hostMediaDuration)
        preparedBackgroundFirst = prepared.map(\.backgroundFirst)
        timeline = LyricsTimeline(prepared: prepared, configuration: configuration)
        seekPending = true
        if invalidateLayout { layoutDirty = true }
    }

    // MARK: - Platform lifecycle

    #if os(macOS)
    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        wake()
    }
    public override func layout() {
        super.layout()
        guard bounds.size != lastSize else { return }
        if abs(bounds.width - lastSize.width) > 0.5 || groups.isEmpty {
            layoutDirty = true
        }
        if window != nil, automaticDisplayUpdates, !bounds.isEmpty, !isHiddenOrHasHiddenAncestor {
            if document != nil {
                render(at: CACurrentMediaTime())
            } else {
                submitEmptySnapshot()
            }
        }
        wake()
    }
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        setPointerInsideInternal(false, hostTime: CACurrentMediaTime())
        displayLink?.invalidate(); displayLink = nil
        observations.forEach(NotificationCenter.default.removeObserver); observations.removeAll()
        if let window {
            window.acceptsMouseMovedEvents = true
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification, NSWindow.didChangeBackingPropertiesNotification] {
                observations.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.wake() }
                })
            }
            prepareWakeEntryAnimation()
            layoutSubtreeIfNeeded()
            if bounds.width > 0 && bounds.height > 0 && document != nil {
                render(at: CACurrentMediaTime())
            }
            redrawBackdropWithoutDocument()
            wake()
        } else {
            renderQueue?.pause()
        }
    }
    public override func viewDidHide() {
        super.viewDidHide()
        setPointerInsideInternal(false, hostTime: CACurrentMediaTime())
        stopDisplayLink()
        renderQueue?.waitUntilIdle()
        renderQueue?.pause()
    }
    public override func viewDidUnhide() {
        super.viewDidUnhide()
        renderQueue?.resume()
        prepareWakeEntryAnimation()
        redrawBackdropWithoutDocument()
        wake()
    }
    private func stopDisplayLink() { displayLink?.invalidate(); displayLink = nil }
    private func wake() {
        guard automaticDisplayUpdates, canDriveDisplay, let window, !isHiddenOrHasHiddenAncestor, !window.isMiniaturized, window.occlusionState.contains(.visible) else { stopDisplayLink(); return }
        renderQueue?.resume()
        if let link = displayLink {
            configureDisplayLink(link)
            return
        }
        let link = displayLink(target: displayTarget, selector: #selector(DisplayTarget.tick(_:)))
        configureDisplayLink(link)
        link.add(to: .main, forMode: .common); displayLink = link
    }
    private func configureDisplayLink(_ link: CADisplayLink) {
        let cap = effectiveFPSCap
        if cap > 0 {
            let rate = Float(min(120, max(1, cap)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 1, maximum: rate, preferred: rate)
        } else {
            let rate = Float(window?.screen?.maximumFramesPerSecond ?? 60)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, rate), maximum: rate, preferred: rate)
        }
    }
    private var platformBackingScale: Double {
        Double(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
    }
    private var platformInLiveResize: Bool {
        window?.inLiveResize == true
    }
    #elseif os(iOS)
    public override func layoutSubviews() {
        super.layoutSubviews()
        if touchScroll.frame.size != bounds.size {
            touchScroll.cancelMotion()
            touchScroll.frame = bounds
        }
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
        touchScroll.cancelMotion()
        setPointerInsideInternal(false, hostTime: CACurrentMediaTime())
        displayLink?.invalidate(); displayLink = nil
        observations.forEach(NotificationCenter.default.removeObserver); observations.removeAll()
        if let window {
            for name in [UIScene.didEnterBackgroundNotification, UIScene.willEnterForegroundNotification, UIScene.didActivateNotification] {
                observations.append(NotificationCenter.default.addObserver(forName: name, object: window.windowScene, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.sceneVisibilityChanged() }
                })
            }
            prepareWakeEntryAnimation()
            layoutIfNeeded()
            if bounds.width > 0 && bounds.height > 0 && document != nil {
                render(at: CACurrentMediaTime())
            }
            redrawBackdropWithoutDocument()
            wake()
        } else {
            renderQueue?.pause()
        }
    }
    /// Leaving the foreground drains in-flight GPU work before stopping the clock.
    private func sceneVisibilityChanged() {
        guard let scene = window?.windowScene, scene.activationState == .background else {
            renderQueue?.resume()
            wake()
            return
        }
        touchScroll.cancelMotion()
        setPointerInsideInternal(false, hostTime: CACurrentMediaTime())
        stopDisplayLink()
        renderQueue?.waitUntilIdle()
        renderQueue?.pause()
    }
    public override var isHidden: Bool {
        didSet {
            guard isHidden != oldValue else { return }
            if isHidden {
                touchScroll.cancelMotion()
                setPointerInsideInternal(false, hostTime: CACurrentMediaTime())
                stopDisplayLink()
                renderQueue?.waitUntilIdle()
                renderQueue?.pause()
            } else {
                renderQueue?.resume()
                prepareWakeEntryAnimation()
                redrawBackdropWithoutDocument()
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
        guard automaticDisplayUpdates, canDriveDisplay, let window, !isHiddenOrHasHiddenAncestor,
              window.windowScene?.activationState != .background else { stopDisplayLink(); return }
        renderQueue?.resume()
        if let link = displayLink {
            configureDisplayLink(link)
            return
        }
        let link = CADisplayLink(target: displayTarget, selector: #selector(DisplayTarget.tick(_:)))
        configureDisplayLink(link)
        link.add(to: .main, forMode: .common); displayLink = link
    }
    private func configureDisplayLink(_ link: CADisplayLink) {
        let cap = effectiveFPSCap
        if cap > 0 {
            let rate = Float(min(120, max(1, cap)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 1, maximum: rate, preferred: rate)
        } else {
            let rate = Float(window?.screen.maximumFramesPerSecond ?? 60)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, rate), maximum: rate, preferred: rate)
        }
    }
    private var platformBackingScale: Double {
        return Double(window?.screen.scale ?? traitCollection.displayScale)
    }
    private var platformInLiveResize: Bool {
        return false
    }
    #endif

    private var compositeDemand: (() -> Bool)?
    private var backdropNeedsFrame: Bool { compositeDemand?() == true }

    private var canDriveDisplay: Bool {
        if !bounds.isEmpty && document != nil { return true }
        let canvas = compositeCanvasSize ?? bounds.size
        return isComposingIntoExternalSurface && canvas.width > 0 && canvas.height > 0
    }

    /// A change may need a single refresh even when both clocks are paused.
    package func requestCompositeFrame() {
        guard isComposingIntoExternalSurface else { return }
        wake()
    }

    fileprivate func displayTick() {
        let now = CACurrentMediaTime()
        guard canDriveDisplay else { stopDisplayLink(); return }
        #if os(iOS)
        guard !isHiddenOrHasHiddenAncestor else { stopDisplayLink(); return }
        #endif
        guard document != nil, !bounds.isEmpty else {
            // No timeline or layout work for instrumental tracks. The stage
            // still samples its audio provider and uses the same drawable.
            willRenderFrame?()
            submitEmptySnapshot(at: now)
            if !backdropNeedsFrame { stopDisplayLink() }
            return
        }
        let wasSeeking = seekPending
        render(at: now)
        if !backdropNeedsFrame
            && !clock.isPlaying
            && !interaction.suspended
            && !layoutDirty
            && !reflowInProgress
            && !outroController.isAnimating
            && runningEntryAnimation == nil
            && reduceMotionTransition == nil
            && now >= entryAnimationHandoffUntil
            && now >= pointerExitClearUntil
            && !wasSeeking
            && pressedIndex == nil && tapFlashIndex == nil
            && !waitingForVisibleGlyphs
            && !hasPendingGlyphRasterization
            && surface?.isCanvasSettling != true
            && groups.allSatisfy({ $0.settled(now) })
        {
            stopDisplayLink()
        }
    }

    /// A stage may reserve only part of its drawable for this view. Keep
    /// layout, interaction, and local captures in the view's own coordinates.
    package var compositeCanvasSize: CGSize?

    private func submit(_ snapshot: LyricsRenderSnapshot) {
        guard window != nil else { return }
        var frameSnapshot = snapshot
        if let canvas = compositeCanvasSize, isComposingIntoExternalSurface {
            frameSnapshot.placeLyrics(at: frame.origin, in: canvas)
        }
        surface?.submit(frameSnapshot)
    }

    // Use each row's own cadence even after focus has moved on. A seek
    // samples the same emphasis phase as uninterrupted playback.
    private func rowTiming(at index: Int) -> (gap: Double?, interval: Double?) {
        guard index > 0, index < prepared.count else { return (nil, nil) }
        let previous = prepared[index - 1], current = prepared[index]
        let gap = max(0, current.source.main.range.start - previous.source.main.range.resolvedEnd)
        let incoming = current.range.start - previous.range.start
        let outgoing = index + 1 < prepared.count ? prepared[index + 1].range.start - current.range.start : .infinity
        return (gap, min(incoming, outgoing))
    }

    // MARK: - Frame

    /// Deterministic host-time entry point for a replay, trace, or offscreen comparison.
    @discardableResult public func render(at now: Double) -> LyricsFrame {
        let started = CACurrentMediaTime()
        if rendering, let lastFrame { return lastFrame }
        rendering = true; defer { rendering = false }
        willRenderFrame?()
        previousHost = now
        // Resizing or rehosting the view can move its viewport under a
        // stationary pointer without a new AppKit tracking event.
        reconcilePointerTracking(hostTime: now)
        let seek = seekPending
        let seekMotion = seek ? pendingSeekMotion : .immediate
        seekPending = false
        pendingSeekMotion = .immediate
        let media = clock.time(at: now)
        let seekPreview = seek && seekMotion == .preview
        let reduceMotion = effectiveReduceMotion
        let lowPowerMode = effectiveLowPowerMode
        let blurEnabled = configuration.effectiveBlurEnabled(lowPowerMode: lowPowerMode)
        let glowEnabled = configuration.effectiveGlowEnabled(lowPowerMode: lowPowerMode)
        let springEnabled = configuration.motion.isSpringEnabled && !reduceMotion
        let scaleEnabled = configuration.effects.isInactiveRowScaleEnabled && !reduceMotion
        let pointerClearsBlur = hoverInside || now < pointerExitClearUntil
        let palette = resolvedPalette
        let fontSize = effectiveFontSize
        let overscan = configuration.resolvedOverscan
        let footerText = configuration.resolvedFooterText

        // Live playback leaves CoreText rasterization to the worker. Manual
        // replay can advance faster than wall time, so help it once per frame.
        if !automaticDisplayUpdates { glyphAtlas?.drain(budget: 0.0015) }

        let resumeDelay = configuration.resolvedBrowseResumeDelay
        #if os(iOS)
        let canResume = !hoverInside && !touchScroll.ownsOffset
        #else
        let canResume = !hoverInside
        #endif
        if interaction.update(now: now, allowAutoResume: canResume, resumeDelay: resumeDelay) {
            followPending = true
        }
        let snapshot = timeline.update(
            media,
            seek: seek,
            hasBottom: !footerText.isEmpty,
            mediaDuration: mediaDuration,
            outroRange: outroController.qualifyingOutroRange
        )
        let returning = followPending && !seek
        followPending = false
        if returning {
            interaction.resume()
            outroController.clearUserReveal()
        }
        let changedOutroState = outroController.update(
            mediaTime: media,
            hostTime: now,
            isPlaying: clock.isPlaying,
            isSeek: seek,
            isBrowsing: interaction.suspended,
            timelinePhase: snapshot.phase,
            config: configuration,
            reduceMotion: reduceMotion
        )
        let backingScale = platformBackingScale
        let renderScale = configuration.resolvedRenderScale
        let scale = backingScale * renderScale
        let widthChanged = abs(bounds.width - lastSize.width) > 0.5
        let heightOnlyChanged = !widthChanged && abs(bounds.height - lastSize.height) > 0.5
        // When scrubbing, finish the in-flight visible rows before starting
        // another layout. Newer weight changes coalesce in configuration.
        let finishVisible = waitingForVisibleGlyphs && !seek && !widthChanged
            && scale == lastScale && groups.count == prepared.count
        let needsReflow = !finishVisible && (layoutDirty || widthChanged || scale != lastScale || groups.count != prepared.count)
        // Process the visible rows first so wrapping can keep up while the
        // window edge is moving.
        let liveResizeReflow = platformInLiveResize
        var reflowed = false
        if needsReflow {
            reflowAnimatesContent = animatedContentReflowPending && springEnabled
                && groups.count == prepared.count && !widthChanged && scale == lastScale
            animatedContentReflowPending = false
            if groups.count != prepared.count {
                prepareGroupShells(now: now)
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
                _ = processIncrementalReflow(now: now, scale: scale, budgetScale: liveResizeReflow ? 6 : 1)
            }
        } else if heightOnlyChanged {
            lastSize = bounds.size
            for group in groups {
                group.isReflowing = false
                group.reflowTarget = nil
            }
        } else if reflowInProgress && !finishVisible {
            if seek {
                pendingReflowIndices = pendingReflowIndices.dropFirst(pendingReflowCursor).sorted {
                    let lhs = abs($0 - snapshot.focus), rhs = abs($1 - snapshot.focus)
                    return lhs == rhs ? $0 < rhs : lhs < rhs
                }
                pendingReflowCursor = 0
            }
            _ = processIncrementalReflow(now: now, scale: scale)
        }
        let exitProgress = outroController.exitProgress
        // The exit is carried by its travel: rows stay opaque while they move and fade only
        // as they leave the viewport. Under Reduce Motion there is no movement, so the
        // `fadeDuration` curve stands in for it.
        let outroOpacity = reduceMotion
            ? outroController.opacity
            : Self.exitOpacityFactor(exitProgress)
        var focus = snapshot.focus
        if interaction.suspended { focus = interaction.frozenFocus }
        let focusChanged = focus != lastFocus
        if focusChanged || seek || snapshot.interlude != gapIdentity {
            lastFocusTime = now; lastFocus = focus
        }
        let pad = configuration.resolvedHorizontalPadding(for: bounds.width)
        let inactiveScale = scaleEnabled && clock.isPlaying ? configuration.resolvedInactiveRowScale : 1

        let slotRows = configuration.motion.focusesInterludeSlot ? timeline.interludeLayoutRows : nil
        var heights: [Double] = []
        heights.reserveCapacity(groups.count)
        var layoutHeights: [Double] = []
        layoutHeights.reserveCapacity(groups.count)
        for (i, group) in groups.enumerated() {
            let active = snapshot.playing.contains(i)
            if seek {
                group.exitTime = nil; group.lastMedia = media; group.exitMedia = media
                group.isReflowing = false; group.reflowTarget = nil
            } else if group.active && !active { group.exitTime = now; group.exitMedia = media }
            else if !group.active && active { group.exitTime = nil }
            group.active = active
            let expanded = !clock.isPlaying || (active && media < (prepared[i].background?.range.resolvedEnd ?? .infinity))
            group.updateBacking(expanded: expanded, at: now, duration: configuration.resolvedBackgroundTransition,
                                animated: !seek && !reduceMotion)
            let reveal = group.reveal.value(now)
            let visualHeight = group.layout.collapsedHeight + (group.layout.expandedHeight - group.layout.collapsedHeight) * reveal
            heights.append(visualHeight)
            // A backing vocal can fade during a short rest. Keep the outgoing
            // focus slot intact until the next cue or interlude takes it.
            let holdingSlot = slotRows == nil && focus == i && media >= prepared[i].range.start
                && i + 1 < groups.count && !interaction.suspended
            let reserveHeight = expanded || holdingSlot || snapshot.highlighted.contains(i)
            let targetHeight = reserveHeight ? group.layout.expandedHeight : group.layout.collapsedHeight
            layoutHeights.append(springEnabled || holdingSlot ? targetHeight : visualHeight)
        }
        var offsets = [0.0]; offsets.reserveCapacity(layoutHeights.count + 1); for height in layoutHeights { offsets.append(offsets.last! + height) }
        let gap = snapshot.interlude
        let introInterlude = gap?.anchor == -1
        let focusIndex = min(max(0, focus), groups.count)
        let focusInterludeSlot = configuration.motion.focusesInterludeSlot
        let compactSlotEnd = configuration.motion.compactsInterludeSlot ? slotRows?.upperBound : nil
        let focusInterlude = slotRows != nil
        let showsMarker = gap != nil && (!focusInterludeSlot || introInterlude || focusInterlude)
        let gapHeight: Double = {
            guard showsMarker, !focusInterlude else { return 0 }
            if focusInterludeSlot, configuration.layout.focusAnchor == .top {
                return interludeSlotHeight
            }
            guard introInterlude, focusIndex < layoutHeights.count else {
                return interludeSlotHeight
            }
            return layoutHeights[focusIndex] / 2
                + interludeMarkerHeight / 2
                + interludeMarkerMargin
        }()
        if gapHeight > 0, let gap {
            for i in offsets.indices where i >= gap.anchor + 1 { offsets[i] += gapHeight }
        }
        let focusOffset = configuration.resolvedFocusOffset
        let focusPosition = configuration.resolvedFocusPosition
        let effectiveAnchorIndex = slotRows?.lowerBound ?? focusIndex
        // During the intro the timeline already points at row zero. The
        // marker hands off its slot without changing that row index.
        let markerOwnsFocus = introInterlude || focusInterlude
        let focusInterludeChanged = markerOwnsFocus != lastFocusedInterlude
        lastFocusedInterlude = markerOwnsFocus
        let focusTransition = focusChanged || focusInterludeChanged
        if focusInterludeChanged { lastFocusTime = now }
        let anchorOffset: Double
        let anchorHeight: Double
        if let rows = slotRows {
            let next = rows.upperBound + 1
            anchorOffset = offsets[next]
            let outgoing = groups[rows.lowerBound].layout
            let height: Double
            if compactSlotEnd != nil {
                // Anchor the marker like a single lyric row. The entire following
                // stack moves up by the excess, including during marker fade-out.
                anchorHeight = min(outgoing.singleRowHeight, outgoing.expandedHeight)
                height = anchorHeight
            } else {
                // Preserve the outgoing block even while harmonies collapse.
                anchorHeight = outgoing.expandedHeight
                height = rows.reduce(0.0) { sum, index in
                    let expanded = index == rows.lowerBound || timeline.preserveParallelHighlight
                    return sum + (expanded ? groups[index].layout.expandedHeight : layoutHeights[index])
                }
            }
            for i in next..<offsets.count { offsets[i] += height }
        } else {
            anchorOffset = offsets[focusIndex]
            anchorHeight = focusIndex < layoutHeights.count ? layoutHeights[focusIndex] : fontSize * 2
        }
        let baseOrigin = bounds.height * focusPosition
            - anchorOffset
            + (introInterlude ? gapHeight : 0)
        scrollBoundary.min = min(0, -anchorOffset)
        scrollBoundary.max = max(0, scrollBoundary.min, baseOrigin + (offsets.last ?? 0) - bounds.height / 2)
        // UIKit may be carrying a real overscroll past either end. Clamping
        // here would erase its rubber band on the very next Metal frame.
        #if os(iOS)
        if !touchScroll.ownsOffset {
            clampBrowseOffset()
            touchScroll.synchronize(viewport: bounds, range: scrollBoundary.min...scrollBoundary.max, offset: interaction.offset)
        }
        #else
        clampBrowseOffset()
        #endif
        var origin = baseOrigin
        if configuration.layout.focusAnchor == .center { origin -= anchorHeight / 2 }
        if configuration.layout.focusAnchor == .bottom { origin -= anchorHeight }
        origin -= interaction.offset + focusOffset
        let startingEntry = pendingEntryAnimation != nil
        // Under Reduce Motion, cross-dissolve line transitions (fade out -> snap -> fade in)
        // instead of hard-cutting the vertical layout in a single frame.
        let reduceMotionFadeDuration = configuration.resolvedReduceMotionFadeDuration
        if !reduceMotion
            || reduceMotionFadeDuration <= 0.001
            || startingEntry
            || interaction.suspended
            || reflowed
            || (seek && seekMotion != .cascade)
        {
            reduceMotionTransition = nil
        } else if (focusTransition || returning || (seek && seekMotion == .cascade)),
                  let previousOrigin = reduceMotionLastOrigin,
                  let previousFocus = reduceMotionLastFocus,
                  abs(origin - previousOrigin) > 0.5
        {
            if let current = reduceMotionTransition {
                if current.snapped {
                    // Interrupted mid fade-in: reverse smoothly from current alpha back toward 0.
                    // Begin at the *rendered* opacity, not a linear-time approximation.
                    reduceMotionTransition = ReduceMotionTransition(
                        startTime: now,
                        duration: reduceMotionFadeDuration,
                        fadeOutStartOpacity: current.fadeInOpacity(at: now),
                        heldOrigin: previousOrigin,
                        heldFocus: previousFocus,
                        snapped: false
                    )
                }
                // Still fading out: keep holding the original layout until midpoint snap.
            } else {
                reduceMotionTransition = ReduceMotionTransition(
                    startTime: now,
                    duration: reduceMotionFadeDuration,
                    heldOrigin: previousOrigin,
                    heldFocus: previousFocus,
                    snapped: false
                )
            }
        }
        var effectiveOrigin = origin
        var effectiveBlurFocus = focus
        var reduceMotionFadeOpacity = 1.0
        var holdingReduceMotionFadeOut = false
        if var transition = reduceMotionTransition {
            let outgoing = transition.fadeOutDuration
            let elapsed = max(0, now - transition.startTime)
            let epsilon = 1e-9
            if elapsed + epsilon < outgoing {
                let progress = Curves.clamp(elapsed / outgoing)
                reduceMotionFadeOpacity = transition.fadeOutStartOpacity * (1 - Curves.ease.value(at: progress))
                effectiveOrigin = transition.heldOrigin
                effectiveBlurFocus = transition.heldFocus
                holdingReduceMotionFadeOut = true
                reduceMotionTransition = transition
            } else if elapsed + epsilon < outgoing + transition.halfDuration {
                transition.snapped = true
                reduceMotionFadeOpacity = transition.fadeInOpacity(at: now)
                effectiveOrigin = origin
                effectiveBlurFocus = focus
                reduceMotionTransition = transition
            } else {
                reduceMotionTransition = nil
                effectiveOrigin = origin
                effectiveBlurFocus = focus
                reduceMotionFadeOpacity = 1.0
            }
        }
        if reduceMotion {
            reduceMotionLastOrigin = effectiveOrigin
            reduceMotionLastFocus = effectiveBlurFocus
        } else {
            reduceMotionLastOrigin = nil
            reduceMotionLastFocus = nil
        }
        let effectiveContentOpacity = configuration.resolvedContentOpacity * outroOpacity * reduceMotionFadeOpacity
        // The first natural line change owns the position spring, even if
        // entry is still settling. Never cancel a load-time clock rebase.
        let naturalTransition = focusTransition && !startingEntry && !seek && !returning
            && !interaction.suspended && springEnabled
        let animatedCascade = (returning || (seek && seekMotion == .cascade)) && !reflowed && springEnabled
        let returnCascade = animatedCascade && returning
        if naturalTransition || animatedCascade {
            runningEntryAnimation = nil
            entryAnimationHandoffUntil = 0
        }
        startPendingEntryAnimation(
            focus: focus,
            origin: origin,
            offsets: offsets,
            snapshot: snapshot,
            now: now,
            reduceMotion: reduceMotion
        )
        if !startingEntry, runningEntryAnimation != nil, springEnabled {
            prewarmEntryContent(focus: focus, origin: origin, offsets: offsets, now: now, scale: scale)
        } else if !startingEntry, runningEntryAnimation == nil, !reflowInProgress, !focusChanged, !seek, !groups.isEmpty {
            prewarmUpcomingContent(focus: focus, origin: origin, offsets: offsets, now: now, scale: scale)
        }
        let configuredSpring: SpringParameters
        if !seek, !returning, effectiveAnchorIndex > 0, effectiveAnchorIndex < prepared.count {
            let timing = rowTiming(at: effectiveAnchorIndex)
            configuredSpring = configuration.effectivePositionSpring(interLineGap: timing.gap, cueInterval: timing.interval)
        } else {
            configuredSpring = configuration.effectivePositionSpring
        }
        // A small spring overshoot over many screens can span several rows.
        // Keep the same monotone solver for the entire return, including queued rows.
        if returnCascade {
            returnSpring = .nonBouncyPosition(from: configuredSpring)
        } else if seek || naturalTransition || startingEntry || interaction.suspended || reflowed || !springEnabled {
            returnSpring = nil
        }
        let position = returnSpring ?? (seekPreview ? .nonBouncyPosition(from: configuredSpring) : configuredSpring)
        let immediateSeek = seek && seekMotion == .immediate
        if animatedCascade { cascadeUntil = now + 1.0 }
        if immediateSeek || startingEntry || naturalTransition { cascadeUntil = 0 }
        let firstCurrentVisible = groups.firstIndex { $0.y.value(now) + $0.layout.expandedHeight >= 0 }
        let lastCurrentVisible = groups.lastIndex { $0.y.value(now) <= bounds.height }
        let firstTargetVisible = groups.indices.first { origin + offsets[$0] + layoutHeights[$0] >= 0 }
        let lastTargetVisible = groups.indices.last { origin + offsets[$0] <= bounds.height }
        let focusCurrentY = groups.indices.contains(focusIndex) ? groups[focusIndex].y.value(now) : 0
        let focusTargetY = offsets.indices.contains(focusIndex) ? origin + offsets[focusIndex] : focusCurrentY
        let movesDown = focusTargetY > focusCurrentY + 0.5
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
        let clickStagger = configuration.resolvedClickStagger
        // Browsing may leave the focus many screens away. Propagate from
        // the leading visible edge, with no additional delay outside the viewport.
        let returnTop = firstCurrentVisible ?? 0
        let returnBottom = max(returnTop, lastCurrentVisible ?? returnTop)
        let returnStep = min(clickStagger, 0.18 / Double(max(1, returnBottom - returnTop)))
        let forwardExitStep = min(clickStagger * 0.35, 0.018)
        let forwardFocusBaseDelay = min(0.08, Double(max(0, focusIndex - forwardCascadeAnchor)) * forwardExitStep)
        let forwardExitSpring = SpringParameters.position(duration: 0.34, bounce: 0.20)
        let sweepAdvance = configuration.effectiveSweepAdvance
        // Keep the lead row close to the beat even in tall viewports.
        let response = sqrt(max(0.01, position.mass) / max(0.01, position.stiffness))
        let rowInterval = min(0.05, 0.6 * response)
        var stagger = 0.0, baseDelay = rowInterval
        if tapFlashIndex != nil, now - tapFlashStart >= Self.tapFlashHoldDuration {
            tapFlashIndex = nil
        }
        let baseBlurRadius = configuration.resolvedBlurRadius
        let blurRowStep = configuration.resolvedBlurRowStep
        let maxBlur = configuration.resolvedMaxBlurRadius
        let blurTransition = reduceMotion ? 0 : configuration.resolvedBlurTransition
        var frames: [LyricsGroupFrame] = []
        frames.reserveCapacity(groups.count)
        var leadingXs: [Double] = []
        leadingXs.reserveCapacity(groups.count)
        let visibleFocus = min(max(0, focus), max(0, groups.count - 1))
        for (i, group) in groups.enumerated() {
            // Interludes and backing vocals can also change the intervening offsets.
            // Hold the real on-screen positions, not just the old anchor origin.
            let target = holdingReduceMotionFadeOut ? group.y.value(now) : effectiveOrigin + offsets[i]
            let resizeTargetChanged = group.reflowTarget.map { abs($0 - target) > 0.5 } ?? false
            let entryMotionActive = runningEntryAnimation != nil || now < entryAnimationHandoffUntil
            if startingEntry || seek || returning || interaction.suspended || !springEnabled {
                group.cascadeStart = 0
            }
            let presentationActive = group.active || snapshot.highlighted.contains(i)
            let focused = presentationActive || !clock.isPlaying
            let targetScale = focused ? 1 : inactiveScale
            var rowSpring = position
            var delay = 0.0
            var preserveVelocity = true
            var schedule = true
            if entryMotionActive {
                group.isReflowing = false; group.reflowTarget = nil
                delay = max(0, group.entryDelayUntil - now)
                rowSpring = entryPositionSpring
            } else if group.isReflowing && !seek && !animatedCascade && springEnabled && !focusTransition && !resizeTargetChanged {
                if group.reflowTarget == nil { group.reflowTarget = target }
                rowSpring = configuration.motion.resizeSpring
                preserveVelocity = !reflowed
            } else {
                group.isReflowing = false; group.reflowTarget = nil
                if returnCascade {
                    let row = min(returnBottom, max(returnTop, i))
                    let distance = movesDown ? returnBottom - row : row - returnTop
                    delay = Double(distance) * returnStep
                    group.freezeMotion(at: now)
                } else if animatedCascade {
                    if movesDown {
                        delay = min(0.6, Double(max(0, i - focusIndex)) * clickStagger)
                        group.freezeMotion(at: now)
                    } else if i < focusIndex {
                        delay = min(0.07, Double(max(0, i - forwardCascadeAnchor)) * forwardExitStep)
                        rowSpring = forwardExitSpring
                    } else {
                        delay = min(0.55, forwardFocusBaseDelay + Double(i - focusIndex) * clickStagger)
                    }
                } else if naturalTransition {
                    delay = stagger
                }
                if animatedCascade || naturalTransition { group.cascadeStart = now + delay }
                delay = max(0, group.cascadeStart - now)
                // Allow a queued entrance to launch before replacing its target.
                schedule = animatedCascade || now >= group.entryDelayUntil || delay == 0
            }
            if schedule {
                group.setMotion(y: target, scale: targetScale, focused: focused, at: now,
                                delay: delay, spring: rowSpring, preserveVelocity: preserveVelocity,
                                animated: springEnabled && (!immediateSeek || entryMotionActive))
            }
            group.y.resolve(now)
            group.scale.resolve(now)
            group.focus.resolve(now)
            if group.isReflowing && group.y.settled(now) { group.isReflowing = false; group.reflowTarget = nil }
            if seek || presentationActive {
                group.presentationExitTime = nil
            } else if group.presentationActive {
                group.presentationExitTime = now + delay
            }
            group.presentationActive = presentationActive
            let y = group.y.value(now)
            let clear = interaction.suspended || seekPreview
            let parallelHighlight = snapshot.highlighted.contains(i) && !group.active && configuration.behavior.timing.preservesCompletedParallelHighlight
            var sweepTime = media + sweepAdvance
            var animationTime = media, highlightHold = false
            if !group.active, let exit = group.exitTime {
                let wordEnd = group.main.mask.points.last?.time ?? 0
                let sweepStart = group.exitMedia + sweepAdvance
                let isLineTimedGroup = configuration.effects.forcesLineTiming
                    || !group.main.layout.isDynamic
                let discreteHighlight = configuration.usesDiscreteHighlight || isLineTimedGroup
                if !discreteHighlight,
                   !parallelHighlight,
                   configuration.behavior.timing.advanceStrategy == .adaptive,
                   clock.isPlaying,
                   !seek {
                    // Bound both clocks by the same exit window. A delayed sweep
                    // may still have ink to cover after the last word has ended.
                    func catchUp(from start: Double) -> Double {
                        let duration = max(configuration.resolvedCatchUpMinimum,
                                           min(configuration.resolvedCatchUpMaximum, wordEnd - start))
                        return exitCatchUpTime(start: start, end: wordEnd, elapsed: now - exit, duration: duration)
                    }
                    if wordEnd - group.exitMedia > 0.016 {
                        animationTime = catchUp(from: group.exitMedia)
                    }
                    if wordEnd - sweepStart > 0.016 {
                        sweepTime = sweepAdvance == 0 ? animationTime : catchUp(from: sweepStart)
                        highlightHold = sweepTime < wordEnd - 0.001
                    }
                } else {
                    highlightHold = parallelHighlight
                }
            }
            let blurTarget: Double
            if blurEnabled && !clear && !pointerClearsBlur && !group.presentationActive {
                blurTarget = i < effectiveBlurFocus ? maxBlur : min(maxBlur, baseBlurRadius + Double(i - effectiveBlurFocus) * blurRowStep)
            } else {
                blurTarget = 0
            }
            if holdingReduceMotionFadeOut {
                // Keep blur steady while fading out the previous line layout.
                group.blur.snap(blurEnabled ? group.blur.value(now) : 0)
            } else if seekPreview || reduceMotion {
                group.blur.snap(reduceMotion ? blurTarget : 0)
            } else {
                let isBlurring = blurTarget > group.blur.value(now)
                let duration = isBlurring ? blurTransition : min(3.2 * response, blurTransition)
                let exitDelay = group.presentationExitTime.map {
                    max(0, $0 + configuration.resolvedExitBlurDelay - now)
                } ?? 0
                let sharpenDelay = presentationActive && !clear && !pointerClearsBlur ? delay : 0
                group.blur.set(blurTarget, at: now, duration: duration, delay: isBlurring ? exitDelay : sharpenDelay)
            }
            let passed = configuration.layout.hidesPassedLines && i < (gap.map { $0.anchor + 1 } ?? snapshot.focus) && clock.isPlaying
            let groupAlpha: Double
            if configuration.usesOpaqueCompositing || snapshot.playing.contains(i) {
                groupAlpha = 1
            } else if snapshot.highlighted.contains(i) {
                groupAlpha = 0.85
            } else {
                let configuredInactive = configuration.resolvedInactiveRowOpacity
                groupAlpha = clear ? max(configuredInactive, 0.85) : configuredInactive
            }
            group.opacity.set(passed ? 0 : groupAlpha, at: now, delay: clear ? 0 : delay)
            let groupOpacity = group.opacity.value(now)
            let groupBounds = CGRect(x: 0, y: 0, width: bounds.width, height: heights[i])
            let blur = group.blur.value(now)
            let anchorX = Curves.clamp(group.horizontalAnchor.value(now))
            let x = pad + (bounds.width - 2 * pad - group.layout.main.width) * anchorX
            leadingXs.append(x)
            let bgFirst = (i < preparedBackgroundFirst.count ? preparedBackgroundFirst[i] : false) && !configuration.layout.alwaysPostpositionsBackground
            let alphaTarget = Curves.clamp(group.focus.value(now))
            // The backing cannot unfold ahead of the delayed row spring.
            // Its own reveal still controls collapse and non-spring transitions.
            let reveal = min(group.reveal.value(now), alphaTarget)
            let bgHeight = group.layout.background?.height ?? 0
            let bgFlowHeight = bgHeight + group.layout.gap
            // Move toward the adjacent main text, whichever side the backing
            // vocal occupies. Fade before its ink crosses the main baseline.
            let hidden = 1 - reveal
            let travel = group.layout.gap + bgHeight * 0.5 + min(fontSize, group.layout.main.height) * 0.3
            let slide = bgHeight > 0 && !reduceMotion ? (bgFirst ? 1.0 : -1.0) * travel * hidden : 0
            let ms = group.scale.value(now)
            let backingScale = scaleEnabled && bgHeight > 0 ? ms - 0.06 * hidden : ms
            let mainY = group.layout.padding + (bgFirst ? bgFlowHeight * reveal : 0)
            // A focus change can take ownership before the new row has
            // entered the viewport. Keep its sweep cursor current throughout.
            group.isVisible = (i == visibleFocus && !interaction.suspended)
                || (y + heights[i] >= -overscan && y <= bounds.height + overscan)
            group.blurRadius = blur
            if group.isVisible {
                let mainAnchorInRoot = CGPoint(x: x + group.layout.main.width * anchorX, y: mainY + group.layout.main.height / 2)
                group.main.presentationAnchor = CGPoint(x: anchorX, y: 0.5)
                group.main.presentationPosition = mainAnchorInRoot
                group.main.presentationScale = ms
            }
            group.alpha = alphaTarget
            group.lastMedia = media
            group.pruneFading(now: now)
            let tapped = configuration.resolvedTapHighlight && (pressedIndex == i || tapFlashIndex == i)
            let hovered = configuration.behavior.interaction.showsHoverBackground && hoveredIndex == i
            let pillTarget = tapped ? Self.tapHighlightMaxOpacity : (hovered ? 0.07 : 0)
            let pillOpacity = group.pillFade.sample(
                target: group.isVisible ? pillTarget : 0, at: now,
                spring: configuredSpring, animated: springEnabled && group.isVisible
            )
            if group.isVisible {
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
                group.presentationPosition = CGPoint(x: 0, y: y)
                group.presentationOpacity = groupOpacity
                group.presentationBounds = groupBounds
                group.hoverPill = pillOpacity > 0.001 ? pillFrame : nil
                group.hoverOpacity = pillOpacity
                group.isHovered = pillOpacity > 0.001 && hoveredIndex == i
            } else {
                group.presentationOpacity = 0
                group.hoverPill = nil
            }
            if group.isVisible {
                group.main.ensureContent(config: configuration, now: now)
                group.background?.ensureContent(config: configuration, now: now)
                let timing = rowTiming(at: i)
                let cadence = springEnabled
                    ? configuration.rowCadence(interLineGap: timing.gap, cueInterval: timing.interval).duration : 1
                group.main.update(
                    now: now,
                    media: animationTime,
                    sweepTime: sweepTime,
                    floatTime: media,
                    cadence: cadence,
                    active: group.active,
                    alpha: group.alpha,
                    background: prepared.indices.contains(i) ? prepared[i].main.isBackground : false,
                    config: configuration,
                    palette: palette,
                    reduceMotion: reduceMotion,
                    playing: clock.isPlaying,
                    seek: seek,
                    highlightHold: highlightHold,
                    preserveHighlight: parallelHighlight,
                    presentationExitTime: group.presentationExitTime,
                    glowEnabled: glowEnabled
                )
                if let background = group.background {
                    let mainHeight = group.layout.main.height
                    let mainTop = mainY + (mainHeight - mainHeight * ms) / 2
                    let mainBottom = mainTop + mainHeight * ms
                    let by = bgFirst
                        ? mainTop - group.layout.gap - background.layout.height * backingScale
                        : mainBottom + group.layout.gap
                    group.backgroundPosition = CGPoint(x: x, y: by + slide)
                    background.presentationAnchor = CGPoint(x: anchorX, y: 0)
                    background.presentationPosition = CGPoint(x: background.layout.width * anchorX, y: 0)
                    background.presentationScale = backingScale
                    group.backgroundOpacity = min(group.backgroundOpacity, alphaTarget * alphaTarget)
                    background.opacity = 1
                    let end = prepared[i].background?.range.resolvedEnd ?? prepared[i].range.resolvedEnd
                    let backingTime = min(media, end)
                    background.update(
                        now: now,
                        media: backingTime,
                        sweepTime: min(backingTime + sweepAdvance, end),
                        floatTime: backingTime,
                        cadence: cadence,
                        active: group.active && media < end,
                        alpha: group.alpha,
                        background: true,
                        config: configuration,
                        palette: palette,
                        reduceMotion: reduceMotion,
                        playing: clock.isPlaying,
                        seek: seek,
                        highlightHold: false,
                        preserveHighlight: false,
                        presentationExitTime: group.exitTime,
                        glowEnabled: glowEnabled
                    )
                }
            } else {
                let prewarmBottom = bounds.height + overscan + max(180.0, fontSize * 6)
                if y + heights[i] < -overscan || y > prewarmBottom {
                    group.main.discardContent()
                    group.background?.discardContent()
                }
            }
            frames.append(.init(index: i, y: y, height: heights[i], scale: ms, backgroundScale: backingScale, backgroundSlide: slide, opacity: groupOpacity, blur: blur, active: group.active, maskPosition: group.main.renderedCursor))
            // Start both edges of a compact gap on the same spring tick.
            if target + layoutHeights[i] >= 0 && !animatedCascade && i != compactSlotEnd {
                if i < focus - 1 {
                    stagger = min(stagger + rowInterval * 0.2, rowInterval * 0.4)
                } else {
                    stagger += baseDelay
                    if i >= focus { baseDelay /= 1.05 }
                }
            }
        }
        if returnSpring != nil, groups.allSatisfy({ $0.y.settled(now) }) {
            returnSpring = nil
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
            if focusInterludeSlot, configuration.layout.focusAnchor == .top {
                let slotTop = bounds.height * focusPosition - interaction.offset - focusOffset
                return slotTop + interludeMarkerMargin + interludeMarkerHeight / 2
            }
            let focusOffsetWithoutIntro = offsets[focusIndex] - gapHeight
            var normalOrigin = bounds.height * focusPosition - focusOffsetWithoutIntro
            if configuration.layout.focusAnchor == .center { normalOrigin -= anchorHeight / 2 }
            if configuration.layout.focusAnchor == .bottom { normalOrigin -= anchorHeight }
            return normalOrigin + anchorHeight / 2 - interaction.offset - focusOffset
        }()
        let interludeFrame: LyricsInterludeFrame?
        if showsMarker {
            interludeFrame = updateDots(
                snapshot,
                media: media,
                now: now,
                frames: frames,
                leadingXs: leadingXs,
                introMarkerY: introMarkerY,
                palette: palette,
                reduceMotion: reduceMotion
            )
        } else {
            if let identity = gapIdentity, !identity.range.contains(media) {
                gapIdentity = nil
                gapLastMedia = -Double.infinity
            }
            setDotsVisible(false)
            interludeFrame = nil
        }
        var footerDescription: LyricsSceneDescription.FooterDescription?
        if !footerText.isEmpty {
            let footerFontSize = max(10, fontSize * 0.5)
            let key = "\(footerText)|\(footerFontSize)"
            if footerKey != key {
                footerKey = key
                footerPlacement = makeFooterPlacement(text: footerText, fontSize: footerFontSize)
            }
            if let placement = footerPlacement {
                let inkWidth = placement.width
                let inkX = 20 + max(0, (bounds.width - 40 - inkWidth) / 2)
                footerDescription = .init(
                    placement: placement,
                    frame: CGRect(x: inkX, y: effectiveOrigin + (offsets.last ?? 0) + fontSize, width: inkWidth, height: footerFontSize * 2),
                    color: palette.footer
                )
            }
        }
        let contentBottom = (frames.last.map { $0.y + $0.height } ?? 0) + (footerText.isEmpty ? 0 : fontSize * 3)
        let exitOffset = exitProgress * max(bounds.height, contentBottom)
        currentExitOffset = exitOffset

        let description = LyricsSceneDescription(
            cacheBlur: configuration.effects.bakesSettledBlur,
            edgeFade: configuration.effects.resolvedEdgeFade,
            size: bounds.size,
            drawableScale: CGFloat(backingScale),
            contentOffset: CGPoint(x: 0, y: -exitOffset),
            contentOpacity: effectiveContentOpacity,
            backdrop: configuration.appearance.backdropColor,
            glyphScale: scale,
            footer: footerDescription,
            dots: dotsDescription,
            glowColor: palette.emphasisGlow,
            glowSourceRadius: configuration.resolvedGlowSourceRadius,
            glowReach: configuration.resolvedGlowReach,
            glowTransition: configuration.resolvedGlowTransition,
            glowFalloff: configuration.resolvedGlowFalloff,
            glowExposure: Float(configuration.resolvedGlowExposure),
            hostTime: now,
            hoverCornerRadius: Self.hoverCornerRadius,
            additiveSurfaceBlend: additiveSurface,
            surfaceBlend: effectiveSurfaceBlend
        )
        let renderSnapshot = LyricsSceneComposer.snapshot(groups: groups, description: description, atlas: glyphAtlas)
        // Keep the last complete drawable until all visible masks are ready.
        // Offscreen prefetches and failed glyphs must not block presentation.
        waitingForVisibleGlyphs = updatingTypography && renderSnapshot.hasPendingGlyphs
            && surface?.lastSnapshot?.size == bounds.size && (surface?.lastSnapshot?.glyphCount ?? 0) > 0
        if !waitingForVisibleGlyphs {
            surface?.remember(description, snapshot: renderSnapshot)
            blurredIndices = frames.filter { $0.blur > 0.01 }.map(\.index)
            glowGlyphCount = renderSnapshot.glowGlyphs.count
            if !bounds.isEmpty { submit(renderSnapshot) }
            if !reflowInProgress && !layoutDirty { updatingTypography = false }
        }

        if let changedOutroState {
            onOutroStateChange?(changedOutroState)
        }
        let result = LyricsFrame(
            timeline: snapshot,
            outro: outroController.state,
            groups: frames,
            interlude: interludeFrame,
            following: !interaction.suspended,
            contentOpacity: effectiveContentOpacity,
            glyphCacheBytes: cache.bytes,
            glyphCacheMisses: cache.misses,
            layoutCount: layoutEngine.layoutCount,
            renderMilliseconds: (CACurrentMediaTime() - started) * 1000,
            gpuMilliseconds: renderQueue?.gpuMilliseconds ?? 0,
            drawCalls: renderQueue?.drawCalls ?? 0,
            glyphAtlasBytes: glyphAtlas?.residentBytes ?? 0,
            glyphAtlasPages: glyphAtlas?.pageCount ?? 0
        )
        lastFrame = result; onFrame?(result); return result
    }

    private static var hoverCornerRadius: Float {
        #if os(macOS)
        return 12
        #else
        return 18
        #endif
    }

    private var dotsDescription: [ShapeDraw] = []

    /// The blend mode the renderer evaluates against the host backdrop. Hosts
    /// that composite the surface themselves (SwiftUI `.blendMode`) keep
    /// `normal` here and apply the mode outside the Metal canvas.
    private var effectiveSurfaceBlend: LyricsBlendMode {
        guard !defersSurfaceBlendToHost,
              !configuration.appearance.compositing.channelBlend.isExplicit
        else { return .normal }
        return configuration.appearance.compositing.surfaceBlendMode
    }

    /// Native additive compositing is used when the host asked for `plusLighter`
    /// and is not applying the blend itself through SwiftUI.
    private var additiveSurface: Bool {
        guard !defersSurfaceBlendToHost,
              !configuration.appearance.compositing.channelBlend.isExplicit
        else { return false }
        return configuration.appearance.compositing.surfaceBlendMode == .plusLighter
    }

    /// The display link does not run without a document, but a configured
    /// backdrop color still has to follow surface changes.
    private func redrawBackdropWithoutDocument() {
        guard document == nil, configuration.appearance.backdropColor != nil, !isComposingIntoExternalSurface,
              automaticDisplayUpdates, window != nil, !bounds.isEmpty, !isHiddenOrHasHiddenAncestor else { return }
        renderQueue?.resume()
        submitEmptySnapshot()
    }

    /// Clears the surface after `clear()` so stale pixels cannot linger.
    private func submitEmptySnapshot(at now: Double = CACurrentMediaTime()) {
        let size = bounds.isEmpty ? (compositeCanvasSize ?? .zero) : bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let description = LyricsSceneDescription(
            cacheBlur: configuration.effects.bakesSettledBlur,
            edgeFade: configuration.effects.resolvedEdgeFade,
            size: size,
            drawableScale: CGFloat(platformBackingScale),
            contentOffset: .zero,
            contentOpacity: 0,
            backdrop: configuration.appearance.backdropColor,
            glyphScale: configuration.resolvedRenderScale,
            footer: nil,
            dots: [],
            glowColor: resolvedPalette.emphasisGlow,
            glowSourceRadius: configuration.resolvedGlowSourceRadius,
            glowReach: configuration.resolvedGlowReach,
            glowTransition: configuration.resolvedGlowTransition,
            glowFalloff: configuration.resolvedGlowFalloff,
            glowExposure: Float(configuration.resolvedGlowExposure),
            hostTime: now,
            hoverCornerRadius: Self.hoverCornerRadius,
            additiveSurfaceBlend: false,
            surfaceBlend: .normal
        )
        let snapshot = LyricsSceneComposer.snapshot(groups: [], description: description, atlas: nil)
        surface?.remember(description, snapshot: snapshot)
        submit(snapshot)
    }

    private func makeFooterPlacement(text: String, fontSize: Double) -> GlyphPlacement? {
        guard !text.isEmpty else { return nil }
        let font = PlatformFont.systemFont(ofSize: CGFloat(fontSize))
        let line = TextLayoutEngine.shape(text, font: font)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        guard width.isFinite, width > 0, width < 1800 else { return nil }
        return GlyphPlacement(text: text, origin: .zero, width: Double(width), font: font, characterIndex: nil)
    }

    // MARK: - Entry animation

    private func startPendingEntryAnimation(
        focus: Int,
        origin: Double,
        offsets: [Double],
        snapshot: LyricsTimelineSnapshot,
        now: Double,
        reduceMotion: Bool
    ) {
        guard let pending = pendingEntryAnimation else { return }
        guard !groups.isEmpty, !reduceMotion else {
            pendingEntryAnimation = nil
            return
        }

        pendingEntryAnimation = nil
        runningEntryAnimation = pending
        let entryFocus = min(max(0, focus), max(0, groups.count - 1))
        let scaleEnabled = configuration.effects.isInactiveRowScaleEnabled
        let inactiveScale = scaleEnabled ? configuration.resolvedInactiveRowScale : 1
        let fontSize = effectiveFontSize

        switch pending {
        case .load:
            let initialScale = scaleEnabled ? 0.94 : 1
            let entryStartY = max(1, bounds.height * 2)
            for (i, group) in groups.enumerated() {
                group.y.snap(entryStartY, at: now)
                group.entryDelayUntil = now + min(0.28, Double(max(0, i - entryFocus)) * 0.04)
                group.scale.snap(initialScale, at: now)
                // A freshly installed document must not fade its inactive rows
                // from full brightness: settle the focus factor with the layout.
                let focused = snapshot.playing.contains(i) || snapshot.highlighted.contains(i)
                group.focus.snap(focused || !clock.isPlaying ? 1 : 0, at: now)
            }
        case .wake:
            let spacing = min(180, max(20, fontSize * 0.9))
            for i in groups.indices {
                let target = origin + (offsets.indices.contains(i) ? offsets[i] : 0)
                let distance = Double(abs(i - entryFocus))
                let direction: Double
                if i < entryFocus { direction = -1 }
                else if i > entryFocus { direction = 1 }
                else { direction = 0 }
                groups[i].y.snap(target + direction * distance * spacing, at: now)
                groups[i].entryDelayUntil = now + min(0.24, distance * 0.04)

                let presentationActive = snapshot.playing.contains(i)
                    || snapshot.highlighted.contains(i)
                let normalScale = scaleEnabled && clock.isPlaying
                    && !presentationActive ? inactiveScale : 1
                groups[i].scale.snap(scaleEnabled ? min(normalScale, inactiveScale) : normalScale, at: now)
            }
        }
    }

    private func prewarmEntryContent(focus: Int, origin: Double, offsets: [Double], now: Double, scale: Double) {
        let overscan = configuration.resolvedOverscan
        let top = -overscan
        let bottom = bounds.height + overscan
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
        glyphAtlas?.prefetch(groups[index].layout.main.words.flatMap(\.pieces), scale: scale)
        if let background = groups[index].layout.background {
            glyphAtlas?.prefetch(background.words.flatMap(\.pieces) + background.sublines, scale: scale)
        }
    }

    private func prewarmUpcomingContent(focus: Int, origin: Double, offsets: [Double], now: Double, scale: Double) {
        let overscanBottom = bounds.height + configuration.resolvedOverscan
        let prewarmBottom = overscanBottom + max(180, effectiveFontSize * 6)
        for index in max(0, focus)..<groups.count {
            let group = groups[index]
            let target = origin + offsets[index]
            if target > prewarmBottom { break }
            guard target > overscanBottom else { continue }
            let needsMain = group.main.words.isEmpty && !group.layout.main.words.isEmpty
            let needsBackground = group.background.map { $0.words.isEmpty && !$0.layout.words.isEmpty } ?? false
            guard needsMain || needsBackground else { continue }
            glyphAtlas?.prefetch(group.layout.main.words.flatMap(\.pieces) + group.layout.main.sublines, scale: scale)
            if let background = group.layout.background {
                glyphAtlas?.prefetch(background.words.flatMap(\.pieces) + background.sublines, scale: scale)
            }
            return
        }
    }

    private func prepareGroupShells(now: Double) {
        groups.removeAll(keepingCapacity: true)
        let size = max(10, effectiveFontSize)
        let emptyLine = LineTextLayout(
            words: [], sublines: [], height: size * 1.2,
            width: 0, fontSize: size, isDynamic: false
        )
        let shell = GroupTextLayout(
            main: emptyLine, background: nil, padding: size * 0.4,
            gap: size * 0.3, width: max(1, bounds.width)
        )
        for index in prepared.indices {
            let group = GroupNode(
                index: index, layout: shell, initialY: bounds.height * 2,
                config: configuration, now: now
            )
            groups.append(group)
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
    private func processIncrementalReflow(now: Double, scale: Double, initial: Bool = false, budgetScale: Double = 1) -> Bool {
        guard reflowInProgress, document != nil else { return false }
        cache.budget = configuration.resolvedCacheBudgetBytes
        let started = CACurrentMediaTime()
        var processed = 0
        let batch = Int((Double(initial ? reflowBatchLimit * 2 : reflowBatchLimit) * budgetScale).rounded())
        let budget = reflowFrameBudget * (initial ? 2 : 1) * budgetScale
        while pendingReflowCursor < pendingReflowIndices.count {
            if processed >= batch { break }
            if processed > 0 && CACurrentMediaTime() - started >= budget { break }
            let index = pendingReflowIndices[pendingReflowCursor]
            pendingReflowCursor += 1
            reflowGroup(at: index, now: now)
            processed += 1
        }
        if pendingReflowCursor >= pendingReflowIndices.count {
            pendingReflowIndices.removeAll(keepingCapacity: true)
            pendingReflowCursor = 0
            reflowInProgress = false
        }
        return processed > 0
    }

    private func reflowGroup(at index: Int, now: Double) {
        guard prepared.indices.contains(index) else { return }
        let dynamic = usesVisualWordTiming(prepared[index].main, mode: documentTimingMode)
            || prepared[index].background.map { usesVisualWordTiming($0, mode: documentTimingMode) } == true
        let layout = layoutEngine.group(
            prepared[index],
            width: max(1, bounds.width),
            config: configuration,
            dynamic: dynamic,
            hasDuet: documentHasDuet
        )
        if index < groups.count {
            groups[index].reflow(layout, config: configuration, now: now, preserveWordMotion: reflowAnimatesContent)
        } else {
            let group = GroupNode(
                index: index,
                layout: layout,
                initialY: bounds.height * 2,
                config: configuration,
                now: now
            )
            groups.append(group)
        }
    }

    // MARK: - Interlude dots

    private func setDotsVisible(_ visible: Bool) {
        guard dotsVisible != visible else { return }
        dotsVisible = visible
        if !visible { dotsDescription = [] }
    }

    private func updateDots(
        _ snapshot: LyricsTimelineSnapshot,
        media: Double,
        now: Double,
        frames: [LyricsGroupFrame],
        leadingXs: [Double],
        introMarkerY: Double?,
        palette: LyricsPalette,
        reduceMotion: Bool
    ) -> LyricsInterludeFrame? {
        guard !frames.isEmpty else {
            setDotsVisible(false)
            return nil
        }
        guard let gap = snapshot.interlude else {
            if let identity = gapIdentity, !identity.range.contains(media) {
                gapIdentity = nil
                gapLastMedia = -Double.infinity
            }
            setDotsVisible(false)
            return nil
        }
        guard configuration.effectiveRenderPass != .highlight,
              !interaction.dotsHidden(now)
        else {
            setDotsVisible(false)
            return nil
        }
        if gap != gapIdentity {
            gapIdentity = gap
            gapEntrance = gap.range.start
            gapLastMedia = max(gap.range.start, media)
        }
        let dotsMedia = max(media, gapLastMedia)
        gapLastMedia = dotsMedia
        let sample = interludeSample(
            elapsed: dotsMedia - gapEntrance,
            duration: gap.range.resolvedEnd - gapEntrance,
            reduceMotion: reduceMotion
        )
        let dotScale = configuration.resolvedInterludeDotScale
        let size = max(1, effectiveFontSize * 0.3 * dotScale)
        let step = size * 1.7
        setDotsVisible(true)

        let nextIndex = min(frames.count - 1, max(0, gap.anchor + 1))
        let leadingX = leadingXs.indices.contains(nextIndex)
            ? leadingXs[nextIndex]
            : configuration.resolvedHorizontalPadding(for: bounds.width)
        let nextGroup = groups[nextIndex]
        let anchorX = Curves.clamp(nextGroup.horizontalAnchor.value(now))
        let dotWidth = size + step * 2
        let dotHeight = interludeMarkerHeight
        let peakScale = 0.7 * 1.05
        let lineAnchorX = leadingX + nextGroup.layout.main.width * anchorX
        let dotCenterX = lineAnchorX + (0.5 - anchorX) * dotWidth * peakScale

        let nextTop = frames[nextIndex].y
        let centerY: Double
        if gap.anchor >= 0, frames.indices.contains(gap.anchor) {
            let previous = frames[gap.anchor]
            let previousBottom = previous.y + previous.height
            // Neighbouring rows can be on different spring tracks or still
            // collapsing accompaniment. Use the visible gap for this frame.
            centerY = (previousBottom + nextTop) / 2
        } else {
            centerY = introMarkerY ?? (nextTop - interludeSlotHeight / 2)
        }
        let layerPosition = CGPoint(x: dotCenterX, y: centerY)
        let layerAnchor = CGPoint(x: dotWidth / 2, y: dotHeight / 2)

        var draws: [ShapeDraw] = []
        draws.reserveCapacity(3)
        for i in 0..<3 {
            let local = CGRect(
                x: Double(i) * step,
                y: (dotHeight - size) / 2,
                width: size,
                height: size
            )
            let rect = CGRect(
                x: layerPosition.x + (local.minX - layerAnchor.x) * sample.scale,
                y: layerPosition.y + (local.minY - layerAnchor.y) * sample.scale,
                width: local.width * sample.scale,
                height: local.height * sample.scale
            )
            let walk = sample.walk.indices.contains(i) ? sample.walk[i] : 0
            let progress = Curves.clamp((walk - 0.25) / 0.75)
            let color = interpolateLyricsColor(
                palette.mainInactive,
                palette.mainActive,
                progress
            )
            draws.append(ShapeDraw(
                rect: rect,
                color: LyricsColorMath.straight(color),
                cornerRadius: Float(rect.width / 2),
                isCircle: true,
                opacity: Float(Curves.clamp(sample.opacity))
            ))
        }
        dotsDescription = draws
        return LyricsInterludeFrame(
            anchor: gap.anchor,
            range: gap.range,
            x: dotCenterX - dotWidth / 2,
            y: centerY,
            width: dotWidth,
            height: dotHeight,
            scale: sample.scale,
            opacity: sample.opacity,
            walk: sample.walk
        )
    }

    // MARK: - Hit testing

    public func groupIndex(at point: CGPoint) -> Int? {
        let now = previousHost ?? CACurrentMediaTime()
        // Rows move with the content during an outro exit, so hit-testing uses content coordinates.
        let local = CGPoint(x: point.x, y: point.y + currentExitOffset)
        if let group = groups.first(where: { group in
            guard group.presentationOpacity > 0.01 else { return false }
            let reveal = group.reveal.value(now)
            let height = group.layout.collapsedHeight
                + (group.layout.expandedHeight - group.layout.collapsedHeight) * reveal
            let y = group.y.value(now)
            return local.y >= y && local.y < y + height
        }) {
            return group.index
        }
        return lastFrame?.groups.first {
            $0.opacity > 0.01 && local.y >= $0.y && local.y < $0.y + $0.height
        }?.index
    }

    /// Keeps the content opaque through the first half of the exit travel, then fades it
    /// out as it crosses the top edge, so the movement carries the exit.
    private static func exitOpacityFactor(_ progress: Double) -> Double {
        let t = min(1, max(0, (progress - 0.45) / 0.5))
        return 1 - t * t * (3 - 2 * t)
    }

    private func lyricViewportContains(_ point: CGPoint) -> Bool {
        guard !isPointerInteractionSuppressed, bounds.contains(point) else { return false }
        #if os(macOS)
        if window != nil { return visibleRect.contains(point) }
        #endif
        return true
    }

    private func pointerRegionContains(_ point: CGPoint) -> Bool {
        guard lyricViewportContains(point) else { return false }
        return groupIndex(at: point) != nil
    }

    public func seekTime(forGroup index: Int) -> Double? {
        guard prepared.indices.contains(index) else { return nil }
        return TimingPolicy.seekTime(for: prepared[index].source, offset: configuration.resolvedSeekOffset)
    }

    private func makeLineTapEvent(forGroup index: Int) -> LyricsLineTapEvent? {
        guard prepared.indices.contains(index), let seekTime = seekTime(forGroup: index) else { return nil }
        let source = prepared[index].source
        return LyricsLineTapEvent(groupIndex: index, sourceID: source.main.sourceID, group: source, seekTime: seekTime)
    }

    private func makeLongPressEvent(forGroup index: Int) -> LyricsLongPressEvent? {
        guard prepared.indices.contains(index), let seekTime = seekTime(forGroup: index) else { return nil }
        let source = prepared[index].source
        return LyricsLongPressEvent(groupIndex: index, sourceID: source.main.sourceID, group: source, seekTime: seekTime)
    }

    private func makeMenuContext(at point: CGPoint) -> LyricsMenuContext {
        if pointerRegionContains(point),
           let index = groupIndex(at: point),
           prepared.indices.contains(index),
           let seekTime = seekTime(forGroup: index) {
            let source = prepared[index].source
            return LyricsMenuContext(groupIndex: index, sourceID: source.main.sourceID, group: source, seekTime: seekTime)
        }
        return LyricsMenuContext()
    }

    private var hasTranslationLayers: Bool {
        prepared.contains { group in
            [group.source.main, group.source.background].compactMap { $0 }.contains { line in
                line.translations.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            }
        }
    }

    private var hasRomanizationLayers: Bool {
        prepared.contains { group in
            [group.source.main, group.source.background].compactMap { $0 }.contains { line in
                line.romanizations.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    || line.words.contains { !$0.romanization.isEmpty }
            }
        }
    }

    private func setRowVisibility(translation: Bool? = nil, romanization: Bool? = nil) {
        var content = configuration.content
        if let translation { content.showsTranslation = translation }
        if let romanization { content.showsRomanization = romanization }
        guard content != configuration.content else { return }
        configuration.content = content
        onRowVisibilityChange?(
            LyricsRowVisibility(
                showsTranslation: content.showsTranslation,
                showsRomanization: content.showsRomanization
            )
        )
    }

    public func scroll(by delta: Double, hostTime: Double = CACurrentMediaTime()) {
        guard delta.isFinite else { return }
        #if os(iOS)
        touchScroll.cancelMotion()
        #endif
        browse(by: delta, hostTime: hostTime, elastic: false)
    }

    private func clampBrowseOffset() {
        interaction.offset = max(scrollBoundary.min, min(scrollBoundary.max, interaction.offset))
    }

    private func browse(by delta: Double, hostTime: Double, elastic: Bool) {
        setPointerInsideInternal(true, hostTime: hostTime)
        let oldOffset = interaction.offset
        interaction.scroll(delta, now: hostTime, timeline: timeline.snapshot)
        outroController.handleUserBrowse(now: hostTime, reduceMotion: effectiveReduceMotion)
        if !elastic { clampBrowseOffset() }
        let translation = oldOffset - interaction.offset
        for group in groups { group.y.translate(translation) }
        wake()
    }

    private func setPointerInsideInternal(_ inside: Bool, hostTime: Double = CACurrentMediaTime()) {
        let nextInside = inside && !isPointerInteractionSuppressed
        guard hoverInside != nextInside else { return }
        hoverInside = nextInside
        if nextInside {
            pointerExitClearUntil = -.infinity
        } else {
            pointerExitClearUntil = hostTime + configuration.resolvedPointerExitDelay
            hoveredIndex = nil
            interaction.pointerExited(now: hostTime)
        }
        wake()
    }

    func updatePointerLocation(_ point: CGPoint, hostTime: Double = CACurrentMediaTime()) {
        guard lyricViewportContains(point) else {
            setPointerInsideInternal(false, hostTime: hostTime)
            return
        }
        setPointerInsideInternal(true, hostTime: hostTime)
        let nextHovered = groupIndex(at: point)
        if hoveredIndex != nextHovered {
            hoveredIndex = nextHovered
            wake()
        }
    }

    // MARK: - Composite hosting

    /// `true` while another view owns the drawable and composites its own
    /// content underneath these lyrics (`MelismaStage`).
    public var isComposingIntoExternalSurface: Bool { surface?.isExternal == true }

    package var compositeDevice: MTLDevice? { surface?.device }

    /// Only MelismaStage supplies a backdrop pass. The encoder must return
    /// true only if it actually initialized the full target for a load pass.
    package func attachCheckedCompositeTarget(
        layer: CAMetalLayer,
        needsFrame: @escaping () -> Bool,
        encodeBackdrop: @escaping (MTLCommandBuffer, MTLTexture, Double) -> Bool
    ) {
        guard let surface, layer.device?.registryID == surface.device.registryID,
              layer.pixelFormat == LyricsMetalRenderer.colorPixelFormat else { return }
        compositeDemand = needsFrame
        surface.attach(layer: layer, encode: encodeBackdrop)
        requestCompositeFrame()
    }

    package func detachCompositeTarget() {
        compositeDemand = nil
        surface?.detach()
        if document == nil { stopDisplayLink() }
    }

    /// Controller bridge for hosts in another module (`MelismaStage`).
    /// Replaces the current source. A controller drives one surface at a
    /// time; moving it here clears the surface it previously drove.
    public func attach(controller: LyricsController) {
        controller.attach(self)
    }

    public func detach(controller: LyricsController) {
        controller.detach(self)
    }

    // MARK: - Metal capture

    /// Synchronously captures this view's local lyrics, blur, glow and
    /// configured backdrop color. A nil color leaves a transparent background.
    /// Does not capture Stage artwork or blending applied by a host view.
    /// Waits for pending glyphs and GPU readback; avoid calling per frame.
    public func snapshotImage(scale: Double = 2) -> CGImage? {
        surface?.capture(groups: groups, scale: scale)
    }

    #if os(macOS)
    // Package-only instrumentation for MelismaMetalBench.
    package func observePresentation(_ handler: @escaping @Sendable (Double) -> Void,
                                     completed: @escaping @Sendable (Double, Double, Int) -> Void) {
        guard let queue = renderQueue else { return }
        queue.sync {
            queue.onPresented = handler
            queue.onCompleted = completed
        }
    }

    package func makeBlurComparison() throws -> () -> (CGImage, CGImage, Int)? {
        let compare = try surface?.makeComparison()
        return { [weak self] in
            guard let self, self.window == nil else { return nil }
            return compare?(self.groups)
        }
    }

    package func measureMetalFrame(target: MTLTexture, backdrop: ((MTLCommandBuffer) -> Bool)?)
        -> (gpuMS: Double, encodeMS: Double, draws: Int, hits: Int, bytes: Int, glow: Int)? {
        guard window == nil else { return nil }
        return surface?.measure(target: target, backdrop: backdrop)
    }
    #endif

    #if os(macOS)
    // MARK: - macOS interaction

    public func setPointerInside(_ inside: Bool, hostTime: Double = CACurrentMediaTime()) {
        setPointerInsideInternal(inside, hostTime: hostTime)
    }

    public func setPointerInteractionSuppressed(_ suppressed: Bool, hostTime: Double = CACurrentMediaTime()) {
        guard isPointerInteractionSuppressed != suppressed else {
            if suppressed { setPointerInsideInternal(false, hostTime: hostTime) }
            return
        }
        isPointerInteractionSuppressed = suppressed
        if suppressed {
            setPointerInsideInternal(false, hostTime: hostTime)
        } else {
            reconcilePointerTracking(hostTime: hostTime)
        }
    }

    private func installMacGestures() {
        let press = NSPressGestureRecognizer(target: self, action: #selector(handleMacLongPress(_:)))
        press.minimumPressDuration = 0.45
        press.allowableMovement = 8
        press.buttonMask = 0x1
        press.delaysPrimaryMouseButtonEvents = false
        press.isEnabled = onLongPress != nil
        addGestureRecognizer(press)
        macLongPressRecognizer = press
    }

    @objc private func handleMacLongPress(_ recognizer: NSPressGestureRecognizer) {
        guard recognizer.state == .began, let onLongPress else { return }
        let point = recognizer.location(in: self)
        guard pointerRegionContains(point),
              let i = groupIndex(at: point),
              let event = makeLongPressEvent(forGroup: i) else { return }
        if configuration.resolvedTapHighlight {
            tapFlashIndex = i
            tapFlashStart = CACurrentMediaTime()
        }
        onLongPress(event)
        wake()
    }

    private func pointerIsInsideWindow(_ window: NSWindow) -> Bool {
        window.isVisible
            && !window.isMiniaturized
            && window.frame.contains(NSEvent.mouseLocation)
    }

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let window, event.window === window, pointerIsInsideWindow(window) else { return }
        updatePointerLocation(point)
        guard lyricViewportContains(point),
              let i = groupIndex(at: point),
              let tapEvent = makeLineTapEvent(forGroup: i) else { return }
        if configuration.resolvedTapHighlight, onLineTap != nil {
            tapFlashIndex = i
            tapFlashStart = CACurrentMediaTime()
        }
        interaction.resume()
        outroController.clearUserReveal()
        onLineTap?(tapEvent)
        wake()
        DispatchQueue.main.async { [weak self] in self?.reconcilePointerTracking() }
    }

    public override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        reconcilePointerTracking()
    }

    public override func scrollWheel(with event: NSEvent) {
        guard lyricViewportContains(convert(event.locationInWindow, from: nil)) else {
            setPointerInsideInternal(false)
            return
        }
        let now = CACurrentMediaTime()
        let delta = -event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 50)
        let phase = event.phase
        let momentum = event.momentumPhase

        // Legacy discrete wheel (both phases empty): emit complete began -> changed -> ended sequence.
        if phase.isEmpty && momentum.isEmpty {
            onUserScroll?(LyricsScrollEvent(phase: .began, delta: 0, offset: interaction.offset))
            scroll(by: delta, hostTime: now)
            onUserScroll?(LyricsScrollEvent(phase: .changed, delta: delta, offset: interaction.offset))
            onUserScroll?(LyricsScrollEvent(phase: .ended, delta: 0, offset: interaction.offset))
            return
        }

        if phase.contains(.began) || (!macScrollGestureActive && (phase.contains(.changed) || momentum.contains(.began))) {
            macScrollGestureActive = true
            onUserScroll?(LyricsScrollEvent(phase: .began, delta: 0, offset: interaction.offset))
        }

        if abs(delta) > 0.0001 || phase.contains(.changed) || momentum.contains(.changed) {
            scroll(by: delta, hostTime: now)
            onUserScroll?(LyricsScrollEvent(phase: .changed, delta: delta, offset: interaction.offset))
        }

        if momentum.contains(.ended) || momentum.contains(.cancelled) || (phase.contains(.cancelled)) {
            if macScrollGestureActive {
                macScrollGestureActive = false
                onUserScroll?(LyricsScrollEvent(phase: .ended, delta: 0, offset: interaction.offset))
            }
        } else if phase.contains(.ended) && !event.hasPreciseScrollingDeltas {
            if macScrollGestureActive {
                macScrollGestureActive = false
                onUserScroll?(LyricsScrollEvent(phase: .ended, delta: 0, offset: interaction.offset))
            }
        } else if phase.contains(.ended) && momentum.isEmpty {
            // Trackpad lift with no momentum phase following immediately: end gesture cleanly.
            if macScrollGestureActive {
                macScrollGestureActive = false
                onUserScroll?(LyricsScrollEvent(phase: .ended, delta: 0, offset: interaction.offset))
            }
        }
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInActiveApp, .mouseEnteredAndExited, .mouseMoved], owner: self))
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard lyricViewportContains(convert(point, from: superview)) else { return nil }
        return self
    }

    public override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    public override func mouseExited(with event: NSEvent) { setPointerInsideInternal(false) }

    public override func mouseMoved(with event: NSEvent) {
        guard let window, event.window === window, pointerIsInsideWindow(window) else {
            setPointerInsideInternal(false)
            return
        }
        updatePointerLocation(convert(event.locationInWindow, from: nil))
    }

    private func reconcilePointerTracking(hostTime: Double = CACurrentMediaTime()) {
        guard let window else { return }
        guard !isPointerInteractionSuppressed, NSApp.isActive, pointerIsInsideWindow(window) else {
            setPointerInsideInternal(false, hostTime: hostTime)
            return
        }
        updatePointerLocation(convert(window.mouseLocationOutsideOfEventStream, from: nil), hostTime: hostTime)
    }

    public override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard lyricViewportContains(point) else { return nil }
        let context = makeMenuContext(at: point)
        let menu = NSMenu()
        if let i = context.groupIndex {
            let item = menu.addItem(withTitle: copyLyricsMenuTitle, action: #selector(copyLyric(_:)), keyEquivalent: "")
            item.target = self
            item.tag = i
        }
        if showsRowVisibilityMenuItems {
            let hasTranslation = hasTranslationLayers
            let hasRomanization = hasRomanizationLayers
            if hasTranslation || hasRomanization {
                if !menu.items.isEmpty { menu.addItem(.separator()) }
                if hasTranslation {
                    let item = menu.addItem(withTitle: translationMenuTitle, action: #selector(toggleTranslationRows(_:)), keyEquivalent: "")
                    item.target = self
                    item.state = configuration.content.showsTranslation ? .on : .off
                }
                if hasRomanization {
                    let item = menu.addItem(withTitle: romanizationMenuTitle, action: #selector(toggleRomanizationRows(_:)), keyEquivalent: "")
                    item.target = self
                    item.state = configuration.content.showsRomanization ? .on : .off
                }
            }
        }
        let hostItems = contextMenuProvider?(context) ?? []
        if !hostItems.isEmpty {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            for item in hostItems { menu.addItem(item) }
        }
        return menu.items.isEmpty ? nil : menu
    }

    @objc private func toggleTranslationRows(_ sender: NSMenuItem) {
        setRowVisibility(translation: !configuration.content.showsTranslation)
    }

    @objc private func toggleRomanizationRows(_ sender: NSMenuItem) {
        setRowVisibility(romanization: !configuration.content.showsRomanization)
    }

    @objc private func copyLyric(_ sender: NSMenuItem) {
        guard prepared.indices.contains(sender.tag) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prepared[sender.tag].source.main.text, forType: .string)
    }
    #elseif os(iOS)
    // MARK: - iOS interaction

    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        lyricViewportContains(point)
    }

    private func reconcilePointerTracking(hostTime: Double = CACurrentMediaTime()) {}

    fileprivate func installTouchInteraction() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(handleHover(_:)))
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPress.minimumPressDuration = 0.45
        longPress.isEnabled = onLongPress != nil
        tap.require(toFail: longPress)
        longPressRecognizer = longPress
        addSubview(touchScroll)
        tap.require(toFail: touchScroll.panGestureRecognizer)
        addGestureRecognizer(tap); addGestureRecognizer(hover); addGestureRecognizer(longPress)
        touchScroll.onBegin = { [weak self] in
            guard let self else { return }
            pressedIndex = nil
            setPointerInsideInternal(true)
            onUserScroll?(LyricsScrollEvent(phase: .began, delta: 0, offset: interaction.offset))
        }
        touchScroll.onOffset = { [weak self] offset, dragging in
            guard let self, offset.isFinite else { return }
            let delta = offset - interaction.offset
            guard delta != 0 else { return }
            browse(by: delta, hostTime: CACurrentMediaTime(), elastic: true)
            if dragging {
                onUserScroll?(LyricsScrollEvent(phase: .changed, delta: delta, offset: interaction.offset))
            }
        }
        touchScroll.onRelease = { [weak self] in
            guard let self else { return }
            onUserScroll?(LyricsScrollEvent(phase: .ended, delta: 0, offset: interaction.offset))
        }
        touchScroll.onRest = { [weak self] in
            self?.setPointerInsideInternal(false)
            self?.wake()
        }
        contextMenuDelegate.view = self
        addInteraction(UIContextMenuInteraction(delegate: contextMenuDelegate))
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, let onLongPress else { return }
        let point = recognizer.location(in: self)
        guard pointerRegionContains(point),
              let i = groupIndex(at: point),
              let event = makeLongPressEvent(forGroup: i) else { return }
        touchScroll.cancelMotion()
        pressedIndex = nil
        if configuration.resolvedTapHighlight {
            tapFlashIndex = i
            tapFlashStart = CACurrentMediaTime()
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onLongPress(event)
        wake()
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        let point = recognizer.location(in: self)
        guard pointerRegionContains(point),
              let i = groupIndex(at: point),
              let tapEvent = makeLineTapEvent(forGroup: i)
        else { return }
        touchScroll.cancelMotion()
        pressedIndex = nil
        if configuration.resolvedTapHighlight, onLineTap != nil {
            tapFlashIndex = i
            tapFlashStart = CACurrentMediaTime()
        }
        interaction.resume()
        outroController.clearUserReveal()
        onLineTap?(tapEvent)
        wake()
    }

    @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
        let now = CACurrentMediaTime()
        switch recognizer.state {
        case .began, .changed:
            updatePointerLocation(recognizer.location(in: self), hostTime: now)
        default:
            if hoverInside { setPointerInsideInternal(false, hostTime: now) }
        }
    }

    fileprivate func copyableText(at point: CGPoint) -> String? {
        guard pointerRegionContains(point), let i = groupIndex(at: point), prepared.indices.contains(i) else { return nil }
        return prepared[i].source.main.text
    }

    fileprivate func contextMenuElements(at point: CGPoint) -> [UIMenuElement] {
        guard lyricViewportContains(point) else { return [] }
        let context = makeMenuContext(at: point)
        var elements: [UIMenuElement] = []
        if let text = copyableText(at: point) {
            elements.append(UIAction(title: copyLyricsMenuTitle, image: UIImage(systemName: "doc.on.doc")) { _ in UIPasteboard.general.string = text })
        }
        if showsRowVisibilityMenuItems {
            let toggles = rowVisibilityElements()
            if !toggles.isEmpty { elements.append(UIMenu(options: .displayInline, children: toggles)) }
        }
        let hostItems = contextMenuProvider?(context) ?? []
        if !hostItems.isEmpty { elements.append(UIMenu(options: .displayInline, children: hostItems)) }
        return elements
    }

    private func rowVisibilityElements() -> [UIMenuElement] {
        var elements: [UIMenuElement] = []
        if hasTranslationLayers {
            let isOn = configuration.content.showsTranslation
            elements.append(UIAction(
                title: translationMenuTitle,
                image: UIImage(systemName: "character.bubble"),
                state: isOn ? .on : .off
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.setRowVisibility(translation: !isOn) }
            })
        }
        if hasRomanizationLayers {
            let isOn = configuration.content.showsRomanization
            elements.append(UIAction(
                title: romanizationMenuTitle,
                image: UIImage(systemName: "textformat.abc"),
                state: isOn ? .on : .off
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.setRowVisibility(romanization: !isOn) }
            })
        }
        return elements
    }
    #endif
}
