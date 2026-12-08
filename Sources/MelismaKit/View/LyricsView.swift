// Portions of this file are derived from AMLL (https://github.com/steve-xmh/applemusic-like-lyrics),
// licensed AGPL-3.0-only, and adapted for native Apple platforms. See NOTICE.

#if os(macOS)
import AppKit
import CoreImage
#elseif os(iOS)
import UIKit
#endif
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

/// Only lines with real word/ruby boundaries — or isolated single-word lines
/// inside an already word-timed document — use word-level sweep timing.
/// Line-timed documents and multi-word single-span lines stay on whole-line
/// highlighting instead of synthesizing pseudo word-by-word sweep.
func usesVisualWordTiming(_ line: LyricLine, document: LyricsDocument) -> Bool {
    if line.hasEffectiveWordTiming { return true }
    guard document.effectiveTimingMode == .word,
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

/// Reusable, layer-backed native lyrics surface for macOS (AppKit) and iOS (UIKit).
/// The host owns audio playback and seek execution.
@MainActor public final class LyricsView: MelismaPlatformView {
    public var configuration = LyricsConfiguration() {
        didSet {
            let dirty = configuration.diff(from: oldValue)
            guard !dirty.isEmpty else { return }
            if dirty.contains(.cache) {
                cache.budget = configuration.resolvedCacheBudgetBytes
            }
            if dirty.contains(.rasterReset) {
                groups.forEach { $0.disableRasterization() }
            }
            if dirty.contains(.timeline) {
                rebuildTimeline()
            }
            if dirty.contains(.outro) {
                recomputeOutroQualification()
            }
            if dirty.contains(.layout) {
                layoutDirty = true
                contentToggleReflowPending = dirty.contains(.contentToggle)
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
    public var automaticDisplayUpdates = true { didSet { wake() } }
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

    var diagnosticTimings: [LyricGroup] { prepared.map { LyricGroup(main: $0.main, background: $0.background) } }
    var preparedRuntimeLineIDs: [LyricRuntimeID] { prepared.map(\.mainID) }
    var preparedRuntimeWordIDs: [[LyricRuntimeID]] { prepared.map(\.mainWordIDs) }
    var reduceMotionOverride: Bool? {
        didSet { wake() }
    }
    var effectiveReduceMotion: Bool {
        if let override = reduceMotionOverride { return override }
        #if os(macOS)
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #elseif os(iOS)
        return UIAccessibility.isReduceMotionEnabled
        #else
        return false
        #endif
    }
    var resolvedIsDarkAppearance: Bool {
        #if os(macOS)
        let match = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        return match != .aqua
        #elseif os(iOS)
        return traitCollection.userInterfaceStyle != .light
        #else
        return true
        #endif
    }
    var resolvedPalette: LyricsPalette {
        configuration.resolvedPalette(isDarkAppearance: resolvedIsDarkAppearance)
    }

    var areInterludeDotLayersVisible: Bool {
        !dots.isHidden && dotLayers.count == 3 && dotLayers.allSatisfy { !$0.isHidden }
    }
    var glyphContentGroupIndices: [Int] {
        groups.filter { !$0.main.words.isEmpty }.map(\.index)
    }
    var blurBakedGroupIndices: [Int] {
        groups.filter { $0.isBlurBaked && !$0.active }.map(\.index)
    }
    var rasterizedGroupIndices: [Int] {
        groups.filter(\.isRasterized).map(\.index)
    }
    #if os(macOS)
    var isContentScaledFilterIsolationActive: Bool {
        contentScaledFilterIsolation
    }
    #endif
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

    /// When hosted inside SwiftUI `LyricsPlayer`, surface-level blending is applied
    /// directly via SwiftUI `.blendMode(...)` against the sibling backdrop view rather
    /// than per-row `CALayer.compositingFilter` (which cannot cross NSView boundaries).
    var defersSurfaceBlendToHost = false

    private var hostMediaDuration: Double?
    private var outroController = OutroController()
    private var prepared: [PreparedGroup] = []
    private var preparedIsDuet: [Bool] = []
    private var preparedBackgroundFirst: [Bool] = []
    private var timeline = LyricsTimeline(bounds: [], advanceStrategy: .adaptive)
    private var clock = LyricsClock()
    private var interaction = LyricsInteraction()
    private let layoutEngine = TextLayoutEngine(), cache = GlyphCache()
    #if os(macOS)
    private static let sharedImageContext = CIContext(options: [.cacheIntermediates: false])
    private let imageContext = LyricsView.sharedImageContext
    private var macLongPressRecognizer: NSPressGestureRecognizer?
    private var macScrollGestureActive = false
    private var suppressNextMouseDown = false
    #endif
    private var groups: [GroupLayers] = []
    private let content = CALayer(), dots = CALayer(), bottom = CATextLayer()
    private var dotLayers: [CALayer] = []
    private var displayLink: CADisplayLink?
    private let displayTarget = DisplayTarget()
    private var observations: [NSObjectProtocol] = []
    private var accessibilityObservations: [NSObjectProtocol] = []
    private var layoutDirty = true
    private var lastSize = CGSize.zero
    private var lastScale = 0.0
    private var pendingReflowIndices: [Int] = []
    private var pendingReflowCursor = 0
    private var reflowInProgress = false
    private var contentToggleReflowPending = false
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
    private var gapLastMedia = -Double.infinity
    private var lastFocus = -1
    private var lastFocusedInterlude = false
    private var postInterludeFocusIndex: Int?
    private var lastFocusTime: Double?
    private var pendingEntryAnimation: LyricsEntryAnimation?
    private var runningEntryAnimation: LyricsEntryAnimation?
    private var entryAnimationHandoffUntil = 0.0
    private var rendering = false
    private var scrollBoundary = (min: 0.0, max: 0.0)
    private var lastContentFrame: CGRect?
    private var lastBackdropColor: LyricsColor?
    private var hasAppliedBackdropColor = false
    private var lastContentOpacity: Double?
    #if os(macOS)
    private var contentScaledFilterIsolation = false
    private var lastContentRasterizationScale = CGFloat.nan
    #endif
    private var lastBottomText: String?
    private var lastBottomFontSize: CGFloat?
    private var lastBottomContentsScale: CGFloat?
    private var lastBottomColor: LyricsColor?
    private var lastBottomFrame: CGRect?
    private var dotsHidden: Bool?
    /// Upward offset currently applied to the content layer during an outro exit.
    private var currentExitOffset: Double = 0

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

    private var entryScaleSpring: SpringParameters {
        SpringParameters(mass: 1, damping: 24, stiffness: 150, isSoft: true)
    }

    public override init(frame frameRect: CGRect) { super.init(frame: frameRect); setUp() }
    public required init?(coder: NSCoder) { super.init(coder: coder); setUp() }
    private func setUp() {
        cache.budget = configuration.resolvedCacheBudgetBytes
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
        dots.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        for _ in 0..<3 { let dot = CALayer(); dot.backgroundColor = PlatformColor.white(); dots.addSublayer(dot); dotLayers.append(dot) }
        setDotsHidden(true)
        bottom.alignmentMode = .center
        bottom.foregroundColor = resolvedPalette.footer.cgColor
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
            self.groups.forEach { $0.disableRasterization() }
            self.wake()
        }
        #endif
    }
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
        #if os(macOS)
        accessibilityObservations.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        #else
        accessibilityObservations.forEach(NotificationCenter.default.removeObserver)
        #endif
        groups.forEach { $0.teardown() }
        groups.removeAll()
        cache.removeAll()
        layoutEngine.clear()
    }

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
        layoutEngine.beginInstall()
        self.document = document
        self.hostMediaDuration = sanitizeMediaDuration(mediaDuration)
        outroController.reset()
        recomputeOutroQualification()
        groups.forEach { $0.teardown() }; groups.removeAll()
        rebuildTimeline()
        interaction.resume()
        gapIdentity = nil; gapLastMedia = -Double.infinity
        lastFocus = -1; lastFocusedInterlude = false; postInterludeFocusIndex = nil
        pendingEntryAnimation = effectiveReduceMotion ? nil : .load
        runningEntryAnimation = nil
        entryAnimationHandoffUntil = 0
        pressedIndex = nil; tapFlashIndex = nil
        clock.synchronize(time: time, playing: playing, host: hostTime, force: true)
        previousHost = nil; layoutDirty = true; seekPending = true
        if bounds.width > 0 && bounds.height > 0 { render(at: hostTime) }
        wake()
    }

    /// Clear the current document while retaining clock readiness for a subsequent install.
    public func clear(time: Double = 0, playing: Bool = false, hostTime: Double = CACurrentMediaTime()) {
        document = nil
        hostMediaDuration = nil
        let previousOutro = outroController.state
        outroController.reset()
        prepared.removeAll()
        preparedIsDuet.removeAll()
        preparedBackgroundFirst.removeAll()
        timeline = LyricsTimeline(
            bounds: [],
            advanceStrategy: configuration.behavior.timing.advanceStrategy,
            preserveParallelHighlight: configuration.behavior.timing.preservesCompletedParallelHighlight
        )
        groups.forEach { $0.teardown() }; groups.removeAll()
        cache.removeAll()
        layoutEngine.clear()
        setDotsHidden(true)
        bottom.string = nil
        lastContentOpacity = nil
        content.opacity = Float(configuration.resolvedContentOpacity)
        clock.synchronize(time: time, playing: playing, host: hostTime, force: true)
        interaction.resume()
        gapIdentity = nil; gapLastMedia = -Double.infinity
        lastFocus = -1; lastFocusedInterlude = false; postInterludeFocusIndex = nil
        pendingEntryAnimation = nil
        runningEntryAnimation = nil
        entryAnimationHandoffUntil = 0
        previousHost = nil; layoutDirty = true; seekPending = true; lastFrame = nil
        pendingReflowIndices.removeAll(); pendingReflowCursor = 0; reflowInProgress = false
        stopDisplayLink()
        if outroController.state != previousOutro {
            onOutroStateChange?(outroController.state)
        }
    }

    /// Supplies or updates the real media duration asynchronously without reloading the document or invalidating layout.
    public func setMediaDuration(_ duration: Double?) {
        let sanitized = sanitizeMediaDuration(duration)
        guard sanitized != hostMediaDuration else { return }
        hostMediaDuration = sanitized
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
    public func synchronize(time: Double, playing: Bool, seek: Bool = false, motion: LyricsSeekMotion = .immediate, hostTime: Double = CACurrentMediaTime()) -> Double {
        guard time.isFinite else { return clock.time(at: hostTime) }
        let predicted = clock.time(at: hostTime)
        let playbackTransition = clock.isPlaying != playing
        let discontinuity = !playbackTransition && (
            abs(time - predicted) > 0.5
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
        let activeSeekCascade = !seek && discontinuity && hostTime < cascadeUntil
        if seek || (discontinuity && !activeSeekCascade) {
            seekPending = true; pendingSeekMotion = motion; interaction.resume()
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

    public func followCurrentLyrics() {
        followPending = interaction.suspended
        interaction.resume()
        outroController.clearUserReveal()
        wake()
    }

    public func prepareWakeEntryAnimation() {
        guard !effectiveReduceMotion,
              document != nil, !groups.isEmpty, lastFrame != nil,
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
        cache.prune(targetBytes: configuration.resolvedCacheBudgetBytes / 2)
        layoutEngine.clear()
        for group in groups where !group.isVisible {
            group.unbakeBlur()
            group.main.discardContent()
            group.background?.discardContent()
        }
    }

    private func rebuildTimeline() {
        guard let document else { return }
        prepared = TimingPolicy.prepare(document, configuration, mediaDurationOverride: hostMediaDuration)
        preparedIsDuet = prepared.map(\.main.isDuet)
        preparedBackgroundFirst = prepared.map(\.backgroundFirst)
        timeline = LyricsTimeline(
            bounds: prepared.map(\.range),
            advanceStrategy: configuration.behavior.timing.advanceStrategy,
            preserveParallelHighlight: configuration.behavior.timing.preservesCompletedParallelHighlight
        )
        seekPending = true; layoutDirty = true
    }

    #if os(macOS)
    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        groups.forEach { $0.disableRasterization() }
        wake()
    }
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
            wake()
        }
    }
    public override func viewDidHide() {
        super.viewDidHide()
        setPointerInsideInternal(false, hostTime: CACurrentMediaTime())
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
        let link = displayLink(target: displayTarget, selector: #selector(DisplayTarget.tick(_:)))
        configureDisplayLink(link)
        link.add(to: .main, forMode: .common); displayLink = link
    }
    private func configureDisplayLink(_ link: CADisplayLink) {
        let cap = configuration.performance.fpsCap
        if cap > 0 {
            let rate = Float(min(120, max(1, cap)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 1, maximum: rate, preferred: rate)
        } else {
            let rate = Float(window?.screen?.maximumFramesPerSecond ?? 60)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, rate), maximum: rate, preferred: rate)
        }
    }
    fileprivate func displayTick() {
        let now = CACurrentMediaTime()
        let wasSeeking = seekPending
        render(at: now)
        if !clock.isPlaying
            && !interaction.suspended
            && !layoutDirty
            && !reflowInProgress
            && !outroController.isAnimating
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
        setPointerInsideInternal(false, hostTime: CACurrentMediaTime())
        displayLink?.invalidate(); displayLink = nil
        observations.forEach(NotificationCenter.default.removeObserver); observations.removeAll()
        if let window {
            for name in [UIScene.didEnterBackgroundNotification, UIScene.willEnterForegroundNotification, UIScene.didActivateNotification] {
                observations.append(NotificationCenter.default.addObserver(forName: name, object: window.windowScene, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.wake() }
                })
            }
            prepareWakeEntryAnimation()
            layoutIfNeeded()
            if bounds.width > 0 && bounds.height > 0 && document != nil {
                render(at: CACurrentMediaTime())
            }
            wake()
        }
    }
    public override var isHidden: Bool {
        didSet {
            guard isHidden != oldValue else { return }
            if isHidden {
                setPointerInsideInternal(false, hostTime: CACurrentMediaTime())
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
        let cap = configuration.performance.fpsCap
        if cap > 0 {
            let rate = Float(min(120, max(1, cap)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 1, maximum: rate, preferred: rate)
        } else {
            let rate = Float(window?.screen.maximumFramesPerSecond ?? 60)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, rate), maximum: rate, preferred: rate)
        }
    }
    fileprivate func displayTick() {
        let now = CACurrentMediaTime()
        let wasSeeking = seekPending
        advanceFling(now)
        render(at: now)
        if !clock.isPlaying
            && !interaction.suspended
            && !layoutDirty
            && !reflowInProgress
            && !outroController.isAnimating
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
        let media = clock.time(at: now)
        let seekPreview = seek && seekMotion == .preview
        let reduceMotion = effectiveReduceMotion
        let springEnabled = configuration.motion.isSpringEnabled && !reduceMotion
        let scaleEnabled = configuration.effects.isScaleEnabled && !reduceMotion
        let palette = resolvedPalette
        let fontSize = effectiveFontSize
        let overscan = configuration.resolvedOverscan
        let footerText = configuration.resolvedFooterText

        let resumeDelay = configuration.resolvedBrowseResumeDelay
        if interaction.update(now: now, allowAutoResume: !hoverInside, resumeDelay: resumeDelay) {
            followPending = true
        }
        let snapshot = timeline.update(
            media,
            seek: seek,
            hasBottom: !footerText.isEmpty,
            mediaDuration: mediaDuration,
            outroRange: outroController.qualifyingOutroRange
        )
        let returning = followPending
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
        let displayColorSpace = platformDisplayColorSpace
        let widthChanged = abs(bounds.width - lastSize.width) > 0.5
        let heightOnlyChanged = !widthChanged && abs(bounds.height - lastSize.height) > 0.5
        let needsReflow = layoutDirty || widthChanged || scale != lastScale || groups.count != prepared.count
        let deferLiveResizeReflow = platformInLiveResize
        var reflowed = false
        if needsReflow && !deferLiveResizeReflow {
            reflowAnimatesContent = contentToggleReflowPending && springEnabled
                && groups.count == prepared.count && !widthChanged && scale == lastScale
            contentToggleReflowPending = false
            if groups.count != prepared.count {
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
            lastSize = bounds.size
            for group in groups {
                group.isReflowing = false
                group.reflowTarget = nil
            }
        } else if reflowInProgress {
            if seek {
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
        #if os(macOS)
        // Core Animation's macOS `CIGaussianBlur` filter snaps its expanded
        // offscreen extent to screen pixels, causing ±0.9 px sawtooth jitter
        // during radius ramps whenever an ancestor layer applies a non-unit
        // scale (e.g. SwiftUI `.scaleEffect` or zoomed preview containers).
        // Rasterizing `content` at native `backingScale` before the ancestor
        // transform executes every `CIGaussianBlur` in 1:1 backing space with
        // 0.00 px drift while leaving normal 1:1 windows untouched.
        let ancestorScale: Double = {
            guard hostLayer.superlayer != nil else { return 1.0 }
            let mapped = hostLayer.convert(CGRect(x: 0, y: 0, width: 100, height: 100), to: nil)
            let avg = (abs(Double(mapped.width)) + abs(Double(mapped.height))) * 0.005
            return (avg.isFinite && avg > 0.01) ? avg : 1.0
        }()
        let isolateScaledBlur = abs(ancestorScale - 1.0) > 0.005
        if contentScaledFilterIsolation != isolateScaledBlur {
            contentScaledFilterIsolation = isolateScaledBlur
            content.shouldRasterize = isolateScaledBlur
        }
        if isolateScaledBlur {
            let targetRasterScale = max(0.5, CGFloat(backingScale))
            if !lastContentRasterizationScale.isFinite || abs(lastContentRasterizationScale - targetRasterScale) > 0.0001 {
                content.rasterizationScale = targetRasterScale
                lastContentRasterizationScale = targetRasterScale
            }
        }
        #endif
        let backdropColor = configuration.appearance.backdropColor
        if !hasAppliedBackdropColor || lastBackdropColor != backdropColor {
            hostLayer.backgroundColor = backdropColor?.cgColor
            lastBackdropColor = backdropColor
            hasAppliedBackdropColor = true
        }
        let exitProgress = outroController.exitProgress
        // The exit is carried by its travel: rows stay opaque while they move and fade only
        // as they leave the viewport. Under Reduce Motion there is no movement, so the
        // `fadeDuration` curve stands in for it.
        let outroOpacity = reduceMotion
            ? outroController.opacity
            : Self.exitOpacityFactor(exitProgress)
        let effectiveContentOpacity = configuration.resolvedContentOpacity * outroOpacity
        if lastContentOpacity.map({ abs($0 - effectiveContentOpacity) > 0.0001 }) ?? true {
            content.opacity = Float(effectiveContentOpacity)
            lastContentOpacity = effectiveContentOpacity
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
        for (i, group) in groups.enumerated() {
            let active = snapshot.playing.contains(i)
            let presentationActive = active || snapshot.highlighted.contains(i)
            if seek {
                group.exitTime = nil; group.lastMedia = media; group.exitMedia = media
                group.isReflowing = false; group.reflowTarget = nil
            } else if group.active && !active { group.exitTime = now; group.exitMedia = media }
            else if !group.active && active { group.exitTime = nil }
            group.active = active
            let targetScale = scaleEnabled && clock.isPlaying && !presentationActive ? 0.97 : 1
            if springEnabled {
                group.scale.retarget(targetScale, at: now)
            } else {
                group.scale.snap(targetScale, at: now)
            }
            let expanded = presentationActive || !clock.isPlaying
            group.reveal.set(expanded ? 1 : 0, at: now, duration: reduceMotion ? 0 : configuration.resolvedBackgroundTransition)
            if seek || reduceMotion { group.reveal.snap(expanded ? 1 : 0) }
            group.scale.resolve(now)
            let reveal = group.reveal.value(now)
            let visualHeight = group.layout.collapsedHeight + (group.layout.expandedHeight - group.layout.collapsedHeight) * reveal
            heights.append(visualHeight)
            layoutHeights.append(
                springEnabled
                    ? (expanded ? group.layout.expandedHeight : group.layout.collapsedHeight)
                    : visualHeight
            )
        }
        var offsets = [0.0]; offsets.reserveCapacity(layoutHeights.count + 1); for height in layoutHeights { offsets.append(offsets.last! + height) }
        let gap = snapshot.interlude
        let introInterlude = gap?.anchor == -1
        let focusIndex = min(max(0, focus), groups.count)
        let interludeSlotsEmpty = snapshot.playing.isEmpty && snapshot.highlighted.isEmpty
        let focusInterludeSlot = configuration.motion.focusesInterludeSlot
        if seek || !interludeSlotsEmpty || !focusInterludeSlot {
            postInterludeFocusIndex = nil
        }
        let activeMidSongInterlude = focusInterludeSlot
            && gap != nil
            && !introInterlude
            && interludeSlotsEmpty
            && (gap!.anchor + 1) < offsets.count
        if activeMidSongInterlude {
            postInterludeFocusIndex = gap!.anchor + 1
        }
        let heldPostInterludeIndex: Int? = {
            guard focusInterludeSlot,
                  gap == nil,
                  interludeSlotsEmpty,
                  let next = postInterludeFocusIndex,
                  next < offsets.count else { return nil }
            return next
        }()
        let shouldInsertInterludeGap = gap != nil && (!focusInterludeSlot || introInterlude || activeMidSongInterlude)
        let gapHeight: Double = {
            guard shouldInsertInterludeGap else { return 0 }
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
        if shouldInsertInterludeGap, let gap {
            for i in offsets.indices where i >= gap.anchor + 1 { offsets[i] += gapHeight }
        }
        let focusOffset = configuration.resolvedFocusOffset
        let focusPosition = configuration.resolvedFocusPosition
        let focusInterlude = activeMidSongInterlude
        let effectiveAnchorIndex = heldPostInterludeIndex ?? focusIndex
        let focusInterludeChanged = (focusInterlude != lastFocusedInterlude)
        lastFocusedInterlude = focusInterlude
        let focusTransition = focusChanged || focusInterludeChanged
        if focusInterludeChanged { lastFocusTime = now }
        let interludeSlotTop = focusInterlude ? (offsets[gap!.anchor + 1] - gapHeight) : 0
        let anchorOffset = focusInterlude ? interludeSlotTop : offsets[effectiveAnchorIndex]
        let baseOrigin = bounds.height * focusPosition
            - anchorOffset
            + (introInterlude ? gapHeight : 0)
        scrollBoundary.min = min(0, -anchorOffset)
        scrollBoundary.max = max(0, scrollBoundary.min, baseOrigin + (offsets.last ?? 0) - bounds.height / 2)
        interaction.offset = max(scrollBoundary.min, min(scrollBoundary.max, interaction.offset))
        var origin = baseOrigin
        let anchorHeight = focusInterlude
            ? gapHeight
            : (effectiveAnchorIndex < layoutHeights.count ? layoutHeights[effectiveAnchorIndex] : fontSize * 2)
        if configuration.layout.focusAnchor == .center { origin -= anchorHeight / 2 }
        if configuration.layout.focusAnchor == .bottom { origin -= anchorHeight }
        origin -= interaction.offset + focusOffset
        let startingEntry = pendingEntryAnimation != nil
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
        let focusInterLineGap: Double? = {
            guard !seek, !returning,
                  let document,
                  effectiveAnchorIndex > 0,
                  effectiveAnchorIndex < document.groups.count else { return nil }
            let previousEnd = document.groups[effectiveAnchorIndex - 1].main.range.resolvedEnd
            let currentStart = document.groups[effectiveAnchorIndex].main.range.start
            guard previousEnd.isFinite, currentStart.isFinite else { return nil }
            return max(0, currentStart - previousEnd)
        }()
        let configuredSpring = configuration.effectivePositionSpring(interLineGap: focusInterLineGap)
        let position = seekPreview
            ? .nonBouncyPosition(from: configuredSpring)
            : configuredSpring
        let seekCascade = ((seek && seekMotion == .cascade) || returning) && !reflowed && springEnabled
        let immediateSeek = seek && seekMotion == .immediate
        if seekCascade { cascadeUntil = now + 1.0 }
        if immediateSeek { cascadeUntil = 0 }
        let firstCurrentVisible = groups.firstIndex { $0.y.value(now) + $0.layout.expandedHeight >= 0 }
        let lastCurrentVisible = groups.lastIndex { $0.y.value(now) <= bounds.height }
        let firstTargetVisible = groups.indices.first { origin + offsets[$0] + layoutHeights[$0] >= 0 }
        let lastTargetVisible = groups.indices.last { origin + offsets[$0] <= bounds.height }
        let focusCurrentY = groups.indices.contains(focusIndex) ? groups[focusIndex].y.value(now) : 0
        let focusTargetY = offsets.indices.contains(focusIndex) ? origin + offsets[focusIndex] : focusCurrentY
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
            ? (lastCurrentVisible ?? max(groups.count - 1, 0))
            : (lastTargetVisible ?? max(groups.count - 1, 0))
        let clickStagger = configuration.resolvedClickStagger
        let reverseCascadeStep = min(clickStagger, 0.03)
        let forwardExitStep = min(clickStagger * 0.35, 0.018)
        let forwardFocusBaseDelay = min(0.08, Double(max(0, focusIndex - forwardCascadeAnchor)) * forwardExitStep)
        let forwardExitSpring = SpringParameters.position(duration: 0.34, bounce: 0.20)
        var stagger = 0.0, baseDelay = reflowed ? 0 : 0.05
        let baseBlurRadius = configuration.resolvedBlurRadius
        let maxBlur = configuration.resolvedMaxBlurRadius
        let blurTransition = reduceMotion ? 0 : configuration.resolvedBlurTransition
        #if os(macOS)
        let deferBakeForFocus = focusTransition || (clock.isPlaying && lastFocusTime.map { (now - $0) < 0.06 } == true)
        var bakeBudget = (deferBakeForFocus || groups.contains(where: \.isBlurBakePending)) ? 0 : 1
        #elseif os(iOS)
        let deferBakeForFocus = focusTransition || (clock.isPlaying && lastFocusTime.map { (now - $0) < 0.06 } == true)
        var bakeBudget = (deferBakeForFocus || groups.contains(where: \.isBlurBakePending)) ? 0 : 1
        let bakeContentVariant = clock.isPlaying ? 1 : 0
        let bakeRadius = maxBlur
        let bakeScale = bakeRadius >= 1 ? 1.0 : backingScale
        let revealDuration = clock.isPlaying ? max(0.32, blurTransition) : 0
        #endif
        var frames: [LyricsGroupFrame] = []
        frames.reserveCapacity(groups.count)
        var leadingXs: [Double] = []
        leadingXs.reserveCapacity(groups.count)
        let pad = configuration.resolvedHorizontalPadding(for: bounds.width)
        let entryFocus = min(max(0, focus), max(0, groups.count - 1))
        for (i, group) in groups.enumerated() {
            let target = origin + offsets[i]
            let resizeTargetChanged = group.reflowTarget.map { abs($0 - target) > 0.5 } ?? false
            let entryMotionActive = runningEntryAnimation != nil || now < entryAnimationHandoffUntil
            if entryMotionActive {
                group.isReflowing = false; group.reflowTarget = nil
                let presentationActive = snapshot.playing.contains(i)
                    || snapshot.highlighted.contains(i)
                let remainingEntryDelay = max(0, group.entryDelayUntil - now)
                let normalScale = scaleEnabled && clock.isPlaying
                    && !presentationActive ? 0.97 : 1
                if springEnabled {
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
                    group.y.snap(target, at: now)
                    group.scale.snap(normalScale, at: now)
                }
            } else if group.isReflowing && !seek && !seekCascade && springEnabled && !focusChanged && !resizeTargetChanged {
                if group.reflowTarget == nil { group.reflowTarget = target }
                group.y.retarget(target, at: now, parameters: configuration.motion.resizeSpring, preserveVelocity: !reflowed)
                if group.y.settled(now) { group.isReflowing = false; group.reflowTarget = nil }
            } else if springEnabled && !immediateSeek && !interaction.suspended {
                group.isReflowing = false; group.reflowTarget = nil
                let delay: Double
                var rowSpring = position
                if seekCascade {
                    if isReverseSeekCascade {
                        delay = min(0.6, Double(max(0, reverseCascadeAnchor - i)) * reverseCascadeStep)
                    } else if i < focusIndex {
                        delay = min(0.07, Double(max(0, i - forwardCascadeAnchor)) * forwardExitStep)
                        rowSpring = forwardExitSpring
                    } else {
                        delay = min(0.55, forwardFocusBaseDelay + Double(i - focusIndex) * clickStagger)
                    }
                } else {
                    delay = focusTransition && !seekPreview ? stagger : 0
                }
                if seekCascade { group.cascadeStart = now + delay }
                let remainingDelay = now < cascadeUntil ? max(0, group.cascadeStart - now) : delay
                group.y.retarget(target, at: now, delay: remainingDelay, parameters: rowSpring)
            } else if interaction.suspended && springEnabled && !immediateSeek {
                group.isReflowing = false; group.reflowTarget = nil
                group.y.retarget(target, at: now, parameters: position)
            } else {
                group.isReflowing = false; group.reflowTarget = nil
                group.y.snap(target, at: now)
            }
            group.y.resolve(now)
            let y = group.y.value(now)
            let clear = hoverInside || interaction.suspended || now < clearUntil || seekPreview
            let parallelHighlight = snapshot.highlighted.contains(i) && !group.active && configuration.behavior.timing.preservesCompletedParallelHighlight
            var animationTime = media, floatTime = media, highlightHold = false
            var highlightCatchUpProgress: Double?, highlightFadeDuration: Double?
            if !group.active, let exit = group.exitTime {
                let wordEnd = max(group.main.mask.points.last?.time ?? 0, group.background?.mask.points.last?.time ?? 0)
                let remaining = max(0, wordEnd - group.exitMedia)
                let duration = max(configuration.resolvedCatchUpMinimum, min(configuration.resolvedCatchUpMaximum, remaining))
                let catchUpDuration = max(0.001, min(duration, remaining))
                let isLineTimedGroup = configuration.effects.forcesLineTiming
                    || (!group.main.layout.isDynamic && !(group.background?.layout.isDynamic ?? false))
                let discreteHighlight = configuration.usesDiscreteHighlight || isLineTimedGroup
                highlightFadeDuration = discreteHighlight ? nil : max(configuration.resolvedExitFade, duration * 1.5)
                if !discreteHighlight,
                   !parallelHighlight,
                   configuration.behavior.timing.advanceStrategy == .adaptive,
                   clock.isPlaying,
                   !seek,
                   remaining > 0.016 {
                    animationTime = exitCatchUpTime(start: group.exitMedia, end: wordEnd, elapsed: now - exit, duration: duration)
                    floatTime = group.exitMedia - (now - exit)
                    let catchUpComplete = animationTime >= wordEnd - 0.001
                    highlightHold = !catchUpComplete
                    if highlightHold {
                        highlightCatchUpProgress = min(1, max(0, (now - exit) / catchUpDuration))
                    }
                } else {
                    highlightHold = parallelHighlight
                }
            }
            let isFocus = snapshot.playing.contains(i) || snapshot.highlighted.contains(i)
            #if os(macOS)
            let distance = abs(Double(i - focus))
            let blurTarget = configuration.effects.isBlurEnabled && !clear && !isFocus && !highlightHold
                ? min(maxBlur, baseBlurRadius + distance * 0.45)
                : 0
            if seekPreview || highlightHold || reduceMotion {
                group.blur.snap(reduceMotion ? blurTarget : 0)
            } else {
                group.blur.set(blurTarget, at: now, duration: blurTransition)
            }
            #elseif os(iOS)
            let signedOffset = i - focus
            let tierFraction: Double = {
                switch signedOffset {
                case 0: return isFocus ? 0 : 0.82
                case 1: return 0.56
                case 2, -1: return 0.82
                default: return 1.0
                }
            }()
            let blurTarget = configuration.effects.isBlurEnabled && !clear && !isFocus && !highlightHold
                ? maxBlur * tierFraction
                : 0
            if seekPreview || highlightHold || immediateSeek || reduceMotion {
                group.blur.snap(blurTarget)
            } else {
                let currentBlur = group.blur.value(now)
                let duration = blurTarget < currentBlur
                    ? min(0.18, blurTransition)
                    : blurTransition
                group.blur.set(blurTarget, at: now, duration: duration)
            }
            #endif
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
            group.opacity.set(passed ? 0 : groupAlpha, at: now)
            let groupOpacity = Float(group.opacity.value(now))
            let groupBounds = CGRect(x: 0, y: 0, width: bounds.width, height: heights[i])
            group.updateCompositor(configuration, deferSurfaceBlend: defersSurfaceBlendToHost)
            let blur = group.blur.value(now)
            let duet = i < preparedIsDuet.count ? preparedIsDuet[i] : false
            let x = duet ? bounds.width - pad - group.layout.main.width : pad
            leadingXs.append(x)
            let bgFirst = (i < preparedBackgroundFirst.count ? preparedBackgroundFirst[i] : false) && !configuration.layout.alwaysPostpositionsBackground
            let reveal = group.reveal.value(now)
            let bgHeight = group.layout.background?.height ?? 0
            let bgFlowHeight = bgHeight + group.layout.gap
            let bs = scaleEnabled ? 0.9 + 0.1 * reveal : 1
            let mainY = group.layout.padding + (bgFirst ? bgFlowHeight * reveal : 0)
            let ms = group.scale.value(now)
            let prewarmEntryFocus = runningEntryAnimation != nil && i == entryFocus
            group.isVisible = prewarmEntryFocus
                || (y + heights[i] >= -overscan && y <= bounds.height + overscan)
            if group.isVisible {
                let mainAnchorInRoot = CGPoint(x: x + (duet ? group.layout.main.width : 0), y: mainY + group.layout.main.height / 2)
                group.main.setPresentation(
                    anchor: CGPoint(x: duet ? 1 : 0, y: 0.5),
                    position: mainAnchorInRoot,
                    scale: ms
                )
                #if os(iOS)
                group.setBlurScalePresentation(anchorInRoot: mainAnchorInRoot, scale: ms)
                #endif
            }
            let alphaTarget = Curves.clamp((ms - 0.97) / 0.03)
            group.alpha = alphaTarget
            group.lastMedia = media
            if group.isVisible {
                var pillOpacity: Float = 0
                if configuration.resolvedTapHighlight {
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
                if pillOpacity <= 0.001, configuration.behavior.interaction.showsHoverBackground, hoveredIndex == i {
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
                    position: CGPoint(x: 0, y: y),
                    opacity: groupOpacity,
                    bounds: groupBounds,
                    hidden: false,
                    hoverFrame: pillFrame,
                    hoverHidden: pillOpacity <= 0.001,
                    hoverOpacity: pillOpacity
                )
            } else {
                group.setHiddenOnly(true)
            }
            let active = group.active
            let presentationActive = snapshot.playing.contains(i) || snapshot.highlighted.contains(i)
            #if os(macOS)
            // Core Animation's `shouldRasterize` on a layer carrying a live
            // `CIGaussianBlur` filter shifts rendered pixels by
            // `-1 / rasterizationScale` points (nearly 2 px at low `renderScale`)
            // and alters blur luminance, causing visible jitter whenever rows
            // settle or focus advances. Only rasterize unblurred rows; settled
            // blurred rows are cached via off-main-thread blur baking instead.
            let canRasterize = blur <= 0.01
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
                && blur > 0.01
                && configuration.effects.bakesSettledBlur
                && !group.isHovered
                && group.bakedContentIsStatic(now)
            if !canBake { group.unbakeBlur() }
            let contentIsFrozenOnScreen = group.isBlurBaked || group.isRasterized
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
                && (group.isRasterized || group.settled(now))
            let deblurringActive = configuration.effects.isBlurEnabled
                && group.isVisible
                && group.hasBlurLadder
                && blur > 0.01
                && !seekPreview
                && !immediateSeek
                && !group.isReflowing
            let inactiveBlurEligible = configuration.effects.isBlurEnabled
                && group.isVisible
                && !active
                && !presentationActive
                && !highlightHold
                && !parallelHighlight
                && !group.isReflowing
                && (blur > 0.01 || blurTarget > 0.01)
            let keepBlurLadder = deblurringActive || inactiveBlurEligible
            if !keepBlurLadder {
                if group.isVisible && group.hasBlurLadder && group.matchesBlurContentVariant(bakeContentVariant) && !group.isReflowing {
                    group.hideBlurPresentation()
                } else {
                    group.unbakeBlur()
                }
            } else {
                group.updateBlurPresentation(radius: blur, now: now)
            }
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
                    group.main.ensureContent(cache: cache, scale: scale, config: configuration, now: now)
                    group.background?.ensureContent(cache: cache, scale: scale, config: configuration, now: now)
                    group.main.update(now: now, media: animationTime, floatTime: floatTime, active: group.active, alpha: group.alpha, background: prepared[i].main.isBackground, config: configuration, palette: palette, reduceMotion: reduceMotion, playing: clock.isPlaying, seek: seek, highlightHold: highlightHold, highlightCatchUpProgress: highlightCatchUpProgress, highlightFadeDuration: highlightFadeDuration, preserveHighlight: parallelHighlight)
                }
                if let background = group.background {
                    let mainHeight = group.layout.main.height
                    let mainTop = mainY + (mainHeight - mainHeight * ms) / 2
                    let mainBottom = mainTop + mainHeight * ms
                    let by = bgFirst
                        ? mainTop - group.layout.gap - background.layout.height * bs
                        : mainBottom + group.layout.gap
                    group.setBackgroundPresentation(position: CGPoint(x: x, y: by), opacity: Float(reveal))
                    background.setPresentation(
                        anchor: CGPoint(x: duet ? 1 : 0, y: 0),
                        position: CGPoint(x: duet ? background.layout.width : 0, y: 0),
                        scale: bs
                    )
                    background.setOpacity(1)
                    if !canReuseRasterizedContent {
                        background.update(now: now, media: animationTime, floatTime: floatTime, active: group.active, alpha: group.alpha, background: true, config: configuration, palette: palette, reduceMotion: reduceMotion, playing: clock.isPlaying, seek: seek, highlightHold: highlightHold, highlightCatchUpProgress: highlightCatchUpProgress, highlightFadeDuration: highlightFadeDuration, preserveHighlight: parallelHighlight)
                    }
                }
            } else {
                let prewarmBottom = bounds.height + overscan + max(180.0, fontSize * 6)
                if y + heights[i] < -overscan || y > prewarmBottom {
                    group.unbakeBlur()
                    group.main.discardContent()
                    group.background?.discardContent()
                }
            }
            #if os(macOS)
            if canBake, !builtContentThisFrame, bakeBudget > 0,
               group.bakeBlur(
                   radius: blur,
                   scale: backingScale,
                   renderScale: renderScale,
                   context: imageContext,
                   colorSpace: displayColorSpace,
                   tolerance: 0.12,
                   allowSynchronousSnapshot: !clock.isPlaying,
                   allowOffscreenGlyphDraw: !configuration.appearance.compositing.channelBlend.isExplicit
               ) {
                bakeBudget -= 1
            }
            if !group.isBlurBaked {
                let blurDelta = abs(blur - group.appliedBlur)
                let settledExact = group.blur.settled(now) && blurDelta > 0.001
                if blur > 0.01 && (blurDelta > 0.04 || group.appliedBlur <= 0.01 || settledExact) {
                    if group.blurFilter == nil { group.blurFilter = CIFilter(name: "CIGaussianBlur") }
                    group.blurFilter?.setValue(blur, forKey: kCIInputRadiusKey)
                    group.root.filters = group.blurFilter.map { [$0.copy() as! CIFilter] }
                    group.appliedBlur = blur
                } else if blur <= 0.01 && group.appliedBlur != 0 {
                    group.root.filters = nil
                    group.appliedBlur = 0
                }
            }
            let rasterizeEligible = canRasterize && !group.isBlurBaked && !isolateScaledBlur
            // Always rasterize unblurred rows at native `backingScale` rather
            // than `backingScale * renderScale`: glyph bitmaps are already
            // cached at `scale`, and rasterizing a settled row at a coarser
            // grid shifts position and softens text when toggling hover.
            group.setRasterized(rasterizeEligible, scale: backingScale)
            #elseif os(iOS)
            if inactiveBlurEligible,
               blurTarget > 0.01,
               !builtContentThisFrame,
               bakeBudget > 0,
               !group.hasValidBlurLadder(radius: bakeRadius, scale: bakeScale, tolerance: 0.3, contentVariant: bakeContentVariant),
               group.bakedContentIsStatic(now),
               group.bakeBlur(radius: bakeRadius, scale: bakeScale, renderScale: renderScale, colorSpace: displayColorSpace, tolerance: 0.3, animateRevealDuration: revealDuration, now: now, contentVariant: bakeContentVariant) {
                bakeBudget -= 1
            }
            let rasterizeEligible = canRasterize && !group.isBlurBaked
            // Always rasterize unblurred rows at native `backingScale` rather
            // than `backingScale * renderScale`: glyph bitmaps are already
            // cached at `scale`, and rasterizing a settled row at a coarser
            // grid shifts position and softens text when toggling hover.
            group.setRasterized(rasterizeEligible, scale: backingScale)
            #endif
            frames.append(.init(index: i, y: y, height: heights[i], scale: ms, backgroundScale: bs, backgroundSlide: 0, opacity: group.opacity.value(now), blur: blur, active: group.active, maskPosition: group.main.renderedCursor))
            if target + layoutHeights[i] >= 0 && !seekCascade { stagger += baseDelay; if i >= focus { baseDelay /= 1.05 } }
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
        let interludeFrame = shouldInsertInterludeGap
            ? updateDots(
                snapshot,
                media: media,
                now: now,
                frames: frames,
                leadingXs: leadingXs,
                introMarkerY: introMarkerY,
                palette: palette,
                reduceMotion: reduceMotion
            )
            : {
                if let identity = gapIdentity, !identity.range.contains(media) {
                    gapIdentity = nil
                    gapLastMedia = -Double.infinity
                }
                setDotsHidden(true)
                return nil
            }()
        if lastBottomText != footerText {
            bottom.string = footerText
            lastBottomText = footerText
        }
        if lastBottomColor != palette.footer {
            bottom.foregroundColor = palette.footer.cgColor
            lastBottomColor = palette.footer
        }
        let bottomFontSize = CGFloat(max(10, fontSize * 0.5))
        if lastBottomFontSize != bottomFontSize {
            bottom.fontSize = bottomFontSize
            lastBottomFontSize = bottomFontSize
        }
        if lastBottomContentsScale != scale {
            bottom.contentsScale = scale
            lastBottomContentsScale = scale
        }
        if footerText.isEmpty {
            lastBottomFrame = nil
        } else {
            let bottomFrame = CGRect(
                x: 20,
                y: origin + (offsets.last ?? 0) + fontSize,
                width: max(0, bounds.width - 40),
                height: fontSize * 2
            )
            if lastBottomFrame != bottomFrame {
                bottom.frame = bottomFrame
                lastBottomFrame = bottomFrame
            }
        }
        let contentBottom = (frames.last.map { $0.y + $0.height } ?? 0) + (footerText.isEmpty ? 0 : fontSize * 3)
        let exitOffset = exitProgress * max(bounds.height, contentBottom)
        let contentFrame = bounds.offsetBy(dx: 0, dy: -exitOffset)
        if lastContentFrame != contentFrame {
            content.frame = contentFrame
            lastContentFrame = contentFrame
        }
        currentExitOffset = exitOffset
        CATransaction.commit()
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
            renderMilliseconds: (CACurrentMediaTime() - started) * 1000
        )
        lastFrame = result; onFrame?(result); return result
    }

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
        let scaleEnabled = configuration.effects.isScaleEnabled
        let fontSize = effectiveFontSize

        switch pending {
        case .load:
            let initialScale = scaleEnabled ? 0.94 : 1
            let entryStartY = max(1, bounds.height * 2)
            for (i, group) in groups.enumerated() {
                group.y.snap(entryStartY, at: now)
                group.entryDelayUntil = now + min(0.28, Double(max(0, i - entryFocus)) * 0.04)
                group.scale.snap(initialScale, at: now)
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
                    && !presentationActive ? 0.97 : 1
                groups[i].scale.snap(scaleEnabled ? min(normalScale, 0.97) : normalScale, at: now)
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
        groups[index].main.ensureContent(cache: cache, scale: scale, config: configuration, now: now)
        groups[index].background?.ensureContent(cache: cache, scale: scale, config: configuration, now: now)
    }

    private func prewarmUpcomingContent(focus: Int, origin: Double, offsets: [Double], now: Double, scale: Double) {
        let overscanBottom = bounds.height + configuration.resolvedOverscan
        let prewarmBottom = overscanBottom + max(180, effectiveFontSize * 6)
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
        cache.budget = configuration.resolvedCacheBudgetBytes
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
        introMarkerY: Double?,
        palette: LyricsPalette,
        reduceMotion: Bool
    ) -> LyricsInterludeFrame? {
        guard !frames.isEmpty else {
            setDotsHidden(true)
            return nil
        }
        guard let gap = snapshot.interlude else {
            if let identity = gapIdentity, !identity.range.contains(media) {
                gapIdentity = nil
                gapLastMedia = -Double.infinity
            }
            setDotsHidden(true)
            return nil
        }
        guard configuration.effectiveRenderPass != .highlight,
              !interaction.dotsHidden(now)
        else {
            setDotsHidden(true)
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
        setDotsHidden(false)
        dots.opacity = Float(Curves.clamp(sample.opacity))

        let nextIndex = min(frames.count - 1, max(0, gap.anchor + 1))
        let leadingX = leadingXs.indices.contains(nextIndex)
            ? leadingXs[nextIndex]
            : configuration.resolvedHorizontalPadding(for: bounds.width)
        let nextLineIsDuet = prepared.indices.contains(nextIndex)
            && prepared[nextIndex].main.isDuet
        let dotWidth = size + step * 2
        let dotHeight = interludeMarkerHeight
        let peakScale = 0.7 * 1.05
        let pad = configuration.resolvedHorizontalPadding(for: bounds.width)
        let alignmentEdgeX = nextLineIsDuet ? bounds.width - pad : leadingX
        let dotX = nextLineIsDuet
            ? alignmentEdgeX - dotWidth * (1 + peakScale) / 2
            : alignmentEdgeX + dotWidth * (peakScale - 1) / 2

        let nextTop = frames[nextIndex].y
        let previousBottom: Double
        if gap.anchor >= 0, frames.indices.contains(gap.anchor) {
            previousBottom = frames[gap.anchor].y + frames[gap.anchor].height
        } else {
            previousBottom = nextTop - interludeSlotHeight
        }
        let centerY = gap.anchor == -1 && introMarkerY != nil
            ? introMarkerY!
            : previousBottom + interludeMarkerMargin + dotHeight / 2
        dots.bounds = CGRect(x: 0, y: 0, width: dotWidth, height: dotHeight)
        dots.position = CGPoint(x: dotX + dotWidth / 2, y: centerY)
        dots.transform = CATransform3DMakeScale(sample.scale, sample.scale, 1)
        for i in 0..<3 {
            dotLayers[i].frame = CGRect(
                x: Double(i) * step,
                y: (dotHeight - size) / 2,
                width: size,
                height: size
            )
            dotLayers[i].cornerRadius = size / 2
            let walk = sample.walk.indices.contains(i) ? sample.walk[i] : 0
            let progress = Curves.clamp((walk - 0.25) / 0.75)
            dotLayers[i].backgroundColor = interpolateLyricsColor(
                palette.mainInactive,
                palette.mainActive,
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
        // Rows move with the content layer during an outro exit, so hit-testing uses content coordinates.
        let local = CGPoint(x: point.x, y: point.y + currentExitOffset)
        if let group = groups.first(where: { group in
            guard group.opacity.value(now) > 0.01 else { return false }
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
        guard !isPointerInteractionSuppressed,
              bounds.contains(point)
        else { return false }
        return true
    }

    private func pointerRegionContains(_ point: CGPoint) -> Bool {
        guard lyricViewportContains(point) else { return false }
        return groupIndex(at: point) != nil
    }

    public func seekTime(forGroup index: Int) -> Double? {
        guard prepared.indices.contains(index) else { return nil }
        return max(0, prepared[index].source.main.range.start + configuration.resolvedSeekOffset)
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
        setPointerInsideInternal(true, hostTime: hostTime)
        let oldOffset = interaction.offset
        interaction.scroll(delta, now: hostTime, timeline: timeline.snapshot)
        outroController.handleUserBrowse(now: hostTime, reduceMotion: effectiveReduceMotion)
        clearUntil = hostTime + configuration.resolvedPointerExitDelay
        interaction.offset = max(scrollBoundary.min, min(scrollBoundary.max, interaction.offset))
        let translation = oldOffset - interaction.offset
        for group in groups { group.y.translate(translation) }
        wake()
    }

    private func setPointerInsideInternal(_ inside: Bool, hostTime: Double = CACurrentMediaTime()) {
        let nextInside = inside && !isPointerInteractionSuppressed
        hoverInside = nextInside
        if !nextInside {
            clearUntil = hostTime + configuration.resolvedPointerExitDelay
            hoveredIndex = nil
            interaction.pointerExited(now: hostTime)
        }
        wake()
    }

    #if os(macOS)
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
        suppressNextMouseDown = true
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
        suppressNextMouseDown = false
        let point = convert(event.locationInWindow, from: nil)
        guard let window, event.window === window,
              pointerIsInsideWindow(window),
              pointerRegionContains(point),
              let i = groupIndex(at: point),
              let tapEvent = makeLineTapEvent(forGroup: i)
        else {
            setPointerInsideInternal(false)
            return
        }
        setPointerInsideInternal(true)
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
        suppressNextMouseDown = false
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
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeInActiveApp, .mouseEnteredAndExited, .mouseMoved], owner: self))
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        guard lyricViewportContains(point) else { return nil }
        return self
    }

    public override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    public override func mouseExited(with event: NSEvent) { setPointerInsideInternal(false) }

    public override func mouseMoved(with event: NSEvent) {
        guard let window, event.window === window, pointerIsInsideWindow(window) else {
            setPointerInsideInternal(false)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard pointerRegionContains(point) else {
            setPointerInsideInternal(false)
            return
        }
        setPointerInsideInternal(true)
        hoveredIndex = groupIndex(at: point)
    }

    private func reconcilePointerTracking(hostTime: Double = CACurrentMediaTime()) {
        guard let window else { return }
        guard !isPointerInteractionSuppressed,
              pointerIsInsideWindow(window)
        else {
            if hoverInside { setPointerInsideInternal(false, hostTime: hostTime) }
            return
        }
        let pointInWindow = window.convertPoint(fromScreen: NSEvent.mouseLocation)
        let point = convert(pointInWindow, from: nil)
        if pointerRegionContains(point) {
            if !hoverInside { setPointerInsideInternal(true, hostTime: hostTime) }
            hoveredIndex = groupIndex(at: point)
        } else if hoverInside {
            setPointerInsideInternal(false, hostTime: hostTime)
        }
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

    public func snapshotImage(scale: Double = 2) -> CGImage? {
        layoutSubtreeIfNeeded(); CATransaction.flush()
        let w = max(1, Int(bounds.width * scale)), h = max(1, Int(bounds.height * scale))
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let pixelBounds = CGRect(x: 0, y: 0, width: w, height: h)
        let backdrop = configuration.appearance.backdropColor ?? LyricsColor(0.055, 0.075, 0.12)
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
            guard let bitmap = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            bitmap.scaleBy(x: scale, y: scale); bitmap.translateBy(x: 0, y: bounds.height); bitmap.scaleBy(x: 1, y: -1)
            hostLayer.render(in: bitmap); return bitmap.makeImage()
        }
        for group in visible {
            group.root.isHidden = false
            if let image = capture() {
                let radius = group.blur.value(previousHost ?? 0) * scale
                let filtered = radius > 0.01 ? imageContext.createCGImage(CIImage(cgImage: image).applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius]), from: pixelBounds) : image
                if let filtered { context.draw(filtered, in: pixelBounds) }
            }
            group.root.isHidden = true
        }
        dots.isHidden = dotsHidden; bottom.isHidden = bottomHidden
        if let image = capture() { context.draw(image, in: pixelBounds) }
        return context.makeImage()
    }
    #elseif os(iOS)
    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        lyricViewportContains(point)
    }

    private func reconcilePointerTracking(hostTime: Double = CACurrentMediaTime()) {}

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
              let event = makeLongPressEvent(forGroup: i) else { return }
        stopFling()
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
        stopFling()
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

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        let now = CACurrentMediaTime()
        switch recognizer.state {
        case .began:
            pressedIndex = nil
            stopFling(exitPointer: false)
            panTranslation = 0
            setPointerInsideInternal(true, hostTime: now)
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
                setPointerInsideInternal(false, hostTime: now)
            }
        default: break
        }
    }

    @objc private func handleHover(_ recognizer: UIHoverGestureRecognizer) {
        let now = CACurrentMediaTime()
        switch recognizer.state {
        case .began, .changed:
            let point = recognizer.location(in: self)
            if pointerRegionContains(point) {
                if !hoverInside { setPointerInsideInternal(true, hostTime: now) }
                hoveredIndex = groupIndex(at: point)
            } else if hoverInside {
                setPointerInsideInternal(false, hostTime: now)
            }
        default:
            if hoverInside { setPointerInsideInternal(false, hostTime: now) }
        }
    }

    fileprivate func advanceFling(_ now: Double) {
        guard flingVelocity != 0, let last = flingLastHost else { return }
        let dt = min(0.05, max(0, now - last))
        flingLastHost = now
        let before = interaction.offset
        scroll(by: flingVelocity * dt, hostTime: now)
        flingVelocity *= pow(0.998, dt * 1000)
        if abs(flingVelocity) < 20 || (dt > 0 && abs(interaction.offset - before) < 0.01) {
            stopFling()
        }
    }

    private func stopFling(exitPointer: Bool = true) {
        guard flingVelocity != 0 else { return }
        flingVelocity = 0; flingLastHost = nil
        if exitPointer { setPointerInsideInternal(false) }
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

    public func snapshotImage(scale: Double = 2) -> CGImage? {
        layoutIfNeeded()
        CATransaction.flush()
        let w = max(1, Int(bounds.width * scale)), h = max(1, Int(bounds.height * scale))
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let pixelBounds = CGRect(x: 0, y: 0, width: w, height: h)
        let backdrop = configuration.appearance.backdropColor ?? LyricsColor(0.055, 0.075, 0.12)
        context.setFillColor(backdrop.cgColor); context.fill(pixelBounds)
        let visible = groups.filter { !$0.root.isHidden }
        let dotsHidden = dots.isHidden, bottomHidden = bottom.isHidden
        let hostBackground = hostLayer.backgroundColor
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer {
            visible.forEach { $0.root.isHidden = false }; dots.isHidden = dotsHidden; bottom.isHidden = bottomHidden
            hostLayer.backgroundColor = hostBackground
            CATransaction.commit()
        }
        groups.forEach { $0.root.isHidden = true }; dots.isHidden = true; bottom.isHidden = true
        hostLayer.backgroundColor = nil
        func capture() -> CGImage? {
            guard let bitmap = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            bitmap.scaleBy(x: scale, y: scale); bitmap.translateBy(x: 0, y: bounds.height); bitmap.scaleBy(x: 1, y: -1)
            hostLayer.render(in: bitmap); return bitmap.makeImage()
        }
        for group in visible {
            group.root.isHidden = false
            if let image = capture() {
                let radius = group.isBlurBaked ? 0 : group.blur.value(previousHost ?? 0) * scale
                let filtered = radius > 0.01 ? GroupLayers.gaussianApproximation(image, sigma: radius) : image
                if let filtered { context.draw(filtered, in: pixelBounds) }
            }
            group.root.isHidden = true
        }
        dots.isHidden = dotsHidden; bottom.isHidden = bottomHidden
        if let image = capture() { context.draw(image, in: pixelBounds) }
        return context.makeImage()
    }
    #endif
}
