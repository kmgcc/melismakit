import CoreGraphics
import Foundation
import QuartzCore

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Native Core Animation Play/Pause morphing button (`NSView` on macOS, `UIView` on iOS).
///
/// Renders dual `CAShapeLayer` symbols (play triangle and pause bars) inside a transparent
/// stage with zero background chrome. Release transitions commit both outgoing exit and
/// delayed incoming entry (`beginTime + symbolHandoffDelay`, `fillMode = .backwards`) in
/// a single `CATransaction` so animations run uninterrupted on the Render Server.
@MainActor
public final class PlayPauseButtonView: ControlPlatformView {
    private static let scaleAnimationKey = "symbol.scale"
    private static let opacityAnimationKey = "symbol.opacity"
    private static let hiddenScale: CGFloat = 0.001
    private static let enterInitialScale: CGFloat = 0.05
    private static let reducedPressScale: CGFloat = 0.85
    private static let reducedPressOpacity: CGFloat = 0.90
    private static let reducedCrossfadeDuration: Double = 0.16

    internal let stageLayer = CALayer()
    internal let playLayer = CAShapeLayer()
    internal let pauseLayer = CAShapeLayer()

    internal private(set) var syncState: ControlPlayPauseSyncState
    internal private(set) var pressStateMachine = ControlPressStateMachine()
    internal let support: ControlButtonSupport

    private nonisolated(unsafe) var settleWorkItem: DispatchWorkItem?
    private var lastStageSymbolSize: CGFloat = -1

    #if os(iOS)
    private weak var activeTouch: UITouch?
    #endif

    /// External source-of-truth playing state (`true` shows pause bars, `false` shows play triangle).
    public var isPlaying: Bool {
        get { syncState.externalIsPlaying }
        set { setPlaying(newValue, animated: false) }
    }

    /// Synchronizes external playback state, optionally running the symbol handoff animation.
    public func setPlaying(_ isPlaying: Bool, animated: Bool) {
        let action = syncState.applyExternalState(isPlaying, animated: animated)
        switch action {
        case .ignore:
            break
        case let .updateImmediate(targetIsPlaying):
            cancelSettleTimer()
            applyRestPose(isPlaying: targetIsPlaying)
            updateAccessibility()
        case let .transitionAnimated(fromIsPlaying, toIsPlaying, generation):
            if configuration.style.showsExternalPressHighlight {
                support.pulseHighlight(
                    pressSpring: configuration.motion.press,
                    releaseSpring: configuration.motion.symbolEnter,
                    reduced: isReduceMotionActive
                )
            }
            runSymbolTransition(
                fromIsPlaying: fromIsPlaying,
                toIsPlaying: toIsPlaying,
                generation: generation
            )
            updateAccessibility()
        }
    }

    /// Plays a one-shot press/rebound feedback animation without invoking `onToggle` or changing `isPlaying`.
    ///
    /// Intended for user-initiated external commands (keyboard media keys, Control Center, remotes).
    /// When `includesHighlight` is `nil`, follows `configuration.style.showsExternalPressHighlight` (default `false`).
    public func triggerPressFeedback(includesHighlight: Bool? = nil) {
        guard isEnabled, !syncState.isPressing else { return }
        let reduced = isReduceMotionActive
        let shouldHighlight = includesHighlight ?? configuration.style.showsExternalPressHighlight
        if shouldHighlight {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            support.ensureHighlightLayer(behind: stageLayer, configuration: configuration, color: resolvedFillColor)
            CATransaction.commit()
            support.pulseHighlight(
                pressSpring: configuration.motion.press,
                releaseSpring: configuration.motion.symbolEnter,
                reduced: reduced
            )
        }

        // If a symbol handoff transition is already running (e.g. triggered by a simultaneous
        // `setPlaying(_:animated: true)`), avoid stomping on the active morph animation.
        guard !syncState.isLocallyAnimating else { return }
        let active = activeLayer(for: syncState.displayedIsPlaying)
        if reduced {
            ControlButtonSupport.pulseOpacity(
                on: active,
                key: Self.opacityAnimationKey,
                targetOpacity: Float(Self.reducedPressOpacity),
                duration: Self.reducedCrossfadeDuration
            )
        } else {
            let fromScale = ControlButtonSupport.presentedScale(of: active)
            let spring = ControlSpring(parameters: configuration.motion.symbolEnter)
            let rebound = spring.skipRebound(
                from: Double(fromScale),
                pressedScale: Double(configuration.motion.playPausePressScale)
            )
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            active.transform = CATransform3DIdentity
            active.add(rebound, forKey: Self.scaleAnimationKey)
            CATransaction.commit()
        }
    }

    public var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            if !isEnabled {
                cancelActiveInteraction(cancelPendingActions: true)
            }
            applyColor(animated: false)
            applyBlendMode()
            updateAccessibility()
        }
    }

    private var _configuration: ControlConfiguration

    public var configuration: ControlConfiguration {
        get { _configuration }
        set {
            let oldValue = _configuration
            guard newValue != oldValue else { return }
            _configuration = newValue
            applyConfigurationChange(from: oldValue, colorAnimated: false)
        }
    }

    public var onToggle: (() -> Void)?

    public init(
        isPlaying: Bool = false,
        isEnabled: Bool = true,
        configuration: ControlConfiguration = .standard,
        onToggle: (() -> Void)? = nil
    ) {
        self.syncState = ControlPlayPauseSyncState(isPlaying: isPlaying)
        self.isEnabled = isEnabled
        self._configuration = configuration
        self.onToggle = onToggle
        self.support = ControlButtonSupport()

        let initialSize = configuration.metrics.hitSize
        super.init(frame: CGRect(x: 0, y: 0, width: initialSize, height: initialSize))

        configureViewAndLayers()
        layoutStage(forceRebuildPaths: true)
        applyRestPose(isPlaying: isPlaying)
        applyColor(animated: false)
        applyBlendMode()
        updateAccessibility()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        settleWorkItem?.cancel()
        settleWorkItem = nil
    }

    public override var intrinsicContentSize: CGSize {
        let side = configuration.metrics.hitSize
        return CGSize(width: side, height: side)
    }

    // MARK: - Platform Setup & Lifecycle

    #if os(macOS)
    public override var isFlipped: Bool { true }
    public override var isOpaque: Bool { false }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    public override func layout() {
        super.layout()
        layoutStage(forceRebuildPaths: false)
    }

    public override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            cancelActiveInteraction(cancelPendingActions: true)
        }
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateContentsScale()
        support.observeWindowResignKey(for: window) { [weak self] in
            self?.cancelActiveInteraction(cancelPendingActions: false)
        }
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateContentsScale()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColor(animated: false)
    }

    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        simulatePointerDown(at: point)
    }

    public override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        simulatePointerMoved(to: point)
    }

    public override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        simulatePointerUp(at: point)
    }

    public override func accessibilityPerformPress() -> Bool {
        triggerAccessibleActivation()
    }
    #elseif os(iOS)
    public override func layoutSubviews() {
        super.layoutSubviews()
        layoutStage(forceRebuildPaths: false)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            activeTouch = nil
            cancelActiveInteraction(cancelPendingActions: true)
        } else {
            updateContentsScale()
            applyColor(animated: false)
        }
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isEnabled, activeTouch == nil, let touch = touches.first else { return }
        let point = touch.location(in: self)
        if simulatePointerDown(at: point) == .beginPress {
            activeTouch = touch
        }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        simulatePointerMoved(to: touch.location(in: self))
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        activeTouch = nil
        simulatePointerUp(at: touch.location(in: self))
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) || touches.isEmpty else { return }
        activeTouch = nil
        simulatePointerCancel()
    }

    public override func accessibilityActivate() -> Bool {
        triggerAccessibleActivation()
    }
    #endif

    // MARK: - Internal Configuration & SwiftUI Bridge Hooks

    internal var isReduceMotionActive: Bool {
        support.isReduceMotionActive(for: configuration.motion.reduceMotionBehavior)
    }

    internal var resolvedFillColor: CGColor {
        if isEnabled {
            #if os(macOS)
            return configuration.style.tintColor.resolvedCGColor(for: effectiveAppearance)
            #elseif os(iOS)
            return configuration.style.tintColor.resolvedCGColor(for: traitCollection)
            #endif
        }
        if let explicitDisabled = configuration.style.disabledColor {
            #if os(macOS)
            return explicitDisabled.resolvedCGColor(for: effectiveAppearance)
            #elseif os(iOS)
            return explicitDisabled.resolvedCGColor(for: traitCollection)
            #endif
        }
        #if os(macOS)
        let base = configuration.style.tintColor.resolvedCGColor(for: effectiveAppearance)
        #elseif os(iOS)
        let base = configuration.style.tintColor.resolvedCGColor(for: traitCollection)
        #endif
        return base.copy(alpha: base.alpha * CGFloat(configuration.style.disabledOpacity)) ?? base
    }

    internal func updateFromSwiftUI(
        isPlaying: Bool,
        isEnabled: Bool,
        configuration: ControlConfiguration,
        reduceMotion: Bool,
        colorAnimated: Bool,
        animateStateChange: Bool = false
    ) {
        let hadNativeFilter = support.appliesNativeCompositingFilter
        support.appliesNativeCompositingFilter = false
        support.swiftUIReduceMotionOverride = reduceMotion
        if hadNativeFilter {
            applyBlendMode()
        }

        let previousConfiguration = _configuration
        if configuration != previousConfiguration {
            _configuration = configuration
            applyConfigurationChange(from: previousConfiguration, colorAnimated: colorAnimated)
        }

        if isEnabled != self.isEnabled {
            self.isEnabled = isEnabled
        }

        if isPlaying != self.isPlaying {
            setPlaying(isPlaying, animated: animateStateChange)
        }
    }

    internal func prepareForDismantle() {
        support.resetHighlight()
        onToggle = nil
        cancelSettleTimer()
        support.cancelPendingActionCommits()
        _ = pressStateMachine.cancel()
        syncState.resetToExternalTruth()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playLayer.removeAllAnimations()
        pauseLayer.removeAllAnimations()
        CATransaction.commit()
    }

    // MARK: - Pointer & Accessibility Interaction

    @discardableResult
    internal func simulatePointerDown(at point: CGPoint) -> ControlPressEffect {
        let effect = pressStateMachine.pointerDown(at: point, in: bounds, isEnabled: isEnabled)
        if effect == .beginPress {
            support.prepareHaptics(for: configuration.style.hapticFeedback)
            handlePressBegin()
        }
        return effect
    }

    @discardableResult
    internal func simulatePointerMoved(to point: CGPoint) -> ControlPressEffect {
        let effect = pressStateMachine.pointerMoved(
            to: point,
            in: bounds,
            hitSlop: configuration.metrics.hitSlop
        )
        if effect == .cancelPress {
            handlePressCancel()
        }
        return effect
    }

    @discardableResult
    internal func simulatePointerUp(at point: CGPoint) -> ControlPressEffect {
        let effect = pressStateMachine.pointerUp(
            at: point,
            in: bounds,
            hitSlop: configuration.metrics.hitSlop,
            isEnabled: isEnabled
        )
        switch effect {
        case .none:
            break
        case .beginPress:
            break
        case .cancelPress:
            handlePressCancel()
        case .commitAction:
            handleCommitRelease()
        }
        return effect
    }

    @discardableResult
    internal func simulatePointerCancel() -> ControlPressEffect {
        let effect = pressStateMachine.cancel()
        if effect == .cancelPress {
            handlePressCancel()
        }
        return effect
    }

    @discardableResult
    internal func triggerAccessibleActivation() -> Bool {
        guard isEnabled else { return false }
        _ = pressStateMachine.cancel()
        handleCommitRelease()
        return true
    }

    // MARK: - Private Setup & Layout

    private func configureViewAndLayers() {
        #if os(macOS)
        wantsLayer = true
        layer?.backgroundColor = nil
        layer?.masksToBounds = false
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        #elseif os(iOS)
        isOpaque = false
        backgroundColor = .clear
        isExclusiveTouch = true
        isMultipleTouchEnabled = false
        layer.masksToBounds = false
        isAccessibilityElement = true
        addInteraction(UIPointerInteraction(delegate: self))
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self,
            UITraitAccessibilityContrast.self,
            UITraitDisplayScale.self
        ]) { (view: Self, _) in
            view.updateContentsScale()
            view.applyColor(animated: false)
        }
        #endif

        stageLayer.masksToBounds = false
        playLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        pauseLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        stageLayer.addSublayer(playLayer)
        stageLayer.addSublayer(pauseLayer)

        #if os(macOS)
        layer?.addSublayer(stageLayer)
        #elseif os(iOS)
        layer.addSublayer(stageLayer)
        #endif

        updateContentsScale()
    }

    private func layoutStage(forceRebuildPaths: Bool) {
        let symbolSize = configuration.metrics.playSymbolSize
        let stageBounds = CGRect(x: 0, y: 0, width: symbolSize, height: symbolSize)
        let center: CGPoint
        if bounds.width > 0 && bounds.height > 0 {
            center = CGPoint(x: bounds.midX, y: bounds.midY)
        } else {
            let half = configuration.metrics.hitSize / 2
            center = CGPoint(x: half, y: half)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stageLayer.bounds = stageBounds
        stageLayer.position = center
        support.layoutHighlight(behind: stageLayer, configuration: configuration, color: resolvedFillColor)

        if forceRebuildPaths || symbolSize != lastStageSymbolSize {
            lastStageSymbolSize = symbolSize
            let stageMid = CGPoint(x: stageBounds.midX, y: stageBounds.midY)
            playLayer.bounds = stageBounds
            playLayer.position = stageMid
            playLayer.path = ControlSymbols.playPath(in: stageBounds)

            pauseLayer.bounds = stageBounds
            pauseLayer.position = stageMid
            pauseLayer.path = ControlSymbols.pausePath(in: stageBounds)
        }
        CATransaction.commit()
    }

    private func updateContentsScale() {
        #if os(macOS)
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        #elseif os(iOS)
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        #endif
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stageLayer.contentsScale = scale
        playLayer.contentsScale = scale
        pauseLayer.contentsScale = scale
        CATransaction.commit()
    }

    private func applyConfigurationChange(
        from oldConfiguration: ControlConfiguration,
        colorAnimated: Bool
    ) {
        if configuration.metrics != oldConfiguration.metrics {
            invalidateIntrinsicContentSize()
            layoutStage(forceRebuildPaths: true)
        }

        if configuration.style.showsPressHighlight != oldConfiguration.style.showsPressHighlight ||
           configuration.style.showsExternalPressHighlight != oldConfiguration.style.showsExternalPressHighlight ||
           configuration.style.tintColor != oldConfiguration.style.tintColor ||
           configuration.style.disabledColor != oldConfiguration.style.disabledColor ||
           configuration.style.disabledOpacity != oldConfiguration.style.disabledOpacity {
            applyColor(animated: colorAnimated)
        }

        if configuration.style.blendMode != oldConfiguration.style.blendMode {
            applyBlendMode()
        }

        if configuration.accessibilityLabels != oldConfiguration.accessibilityLabels {
            updateAccessibility()
        }
    }

    private func applyColor(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        support.layoutHighlight(behind: stageLayer, configuration: configuration, color: resolvedFillColor)
        CATransaction.commit()
        ControlButtonSupport.applyFillColor(
            resolvedFillColor,
            to: [playLayer, pauseLayer],
            animated: animated,
            duration: configuration.style.colorTransitionDuration
        )
    }

    private func applyBlendMode() {
        ControlButtonSupport.applyNativeBlendMode(
            configuration.style.blendMode,
            isEnabled: isEnabled,
            appliesNativeFilter: support.appliesNativeCompositingFilter,
            to: stageLayer
        )
    }

    private func updateAccessibility() {
        let labels = configuration.accessibilityLabels
        let label = syncState.displayedIsPlaying ? labels.pause : labels.play
        #if os(macOS)
        setAccessibilityLabel(label)
        setAccessibilityEnabled(isEnabled)
        #elseif os(iOS)
        accessibilityLabel = label
        accessibilityTraits = isEnabled ? [.button] : [.button, .notEnabled]
        #endif
    }

    // MARK: - Core Animation Phases

    private func activeLayer(for isPlaying: Bool) -> CAShapeLayer {
        isPlaying ? pauseLayer : playLayer
    }

    private func inactiveLayer(for isPlaying: Bool) -> CAShapeLayer {
        isPlaying ? playLayer : pauseLayer
    }

    private func applyRestPose(isPlaying: Bool) {
        let active = activeLayer(for: isPlaying)
        let inactive = inactiveLayer(for: isPlaying)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        active.removeAnimation(forKey: Self.scaleAnimationKey)
        active.removeAnimation(forKey: Self.opacityAnimationKey)
        inactive.removeAnimation(forKey: Self.scaleAnimationKey)
        inactive.removeAnimation(forKey: Self.opacityAnimationKey)

        active.transform = CATransform3DIdentity
        active.opacity = 1
        inactive.transform = CATransform3DMakeScale(Self.hiddenScale, Self.hiddenScale, 1)
        inactive.opacity = 0
        CATransaction.commit()
    }

    private func handlePressBegin() {
        if configuration.style.showsPressHighlight {
            support.setHighlighted(true, spring: configuration.motion.press, reduced: isReduceMotionActive)
        }
        cancelSettleTimer()
        let (_, interruptedLocalAnimation) = syncState.beginPress()

        let active = activeLayer(for: syncState.displayedIsPlaying)
        let inactive = inactiveLayer(for: syncState.displayedIsPlaying)

        let reduced = isReduceMotionActive
        let targetScale = reduced ? Self.reducedPressScale : configuration.motion.playPausePressScale
        let targetOpacity = Float(reduced ? Self.reducedPressOpacity : configuration.motion.pressOpacity)
        let springParams = reduced
            ? configuration.motion.press.reducedMotionParameters()
            : configuration.motion.press
        let spring = ControlSpring(parameters: springParams)

        let rawScale = ControlButtonSupport.presentedScale(of: active)
        let rawOpacity = ControlButtonSupport.presentedOpacity(of: active)

        // Scenario B: caught during the 40ms handoff window while the incoming layer is still
        // held invisible by `fillMode = .backwards`. Strip `.backwards` and press cleanly
        // without jumping back to 0.05.
        let fromScale: CGFloat
        let fromOpacity: Float
        if interruptedLocalAnimation && rawOpacity < 0.05 {
            fromScale = max(rawScale, 0.35)
            fromOpacity = targetOpacity
        } else {
            fromScale = rawScale
            fromOpacity = rawOpacity
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        active.removeAnimation(forKey: Self.scaleAnimationKey)
        active.removeAnimation(forKey: Self.opacityAnimationKey)
        inactive.removeAnimation(forKey: Self.scaleAnimationKey)
        inactive.removeAnimation(forKey: Self.opacityAnimationKey)

        inactive.transform = CATransform3DMakeScale(Self.hiddenScale, Self.hiddenScale, 1)
        inactive.opacity = 0

        active.transform = CATransform3DMakeScale(targetScale, targetScale, 1)
        active.opacity = targetOpacity

        let scaleAnimation = spring.makeCoreAnimation(
            keyPath: "transform.scale",
            fromValue: Double(fromScale),
            toValue: Double(targetScale)
        )
        let opacityAnimation = spring.makeCoreAnimation(
            keyPath: "opacity",
            fromValue: fromOpacity,
            toValue: targetOpacity
        )
        active.add(scaleAnimation, forKey: Self.scaleAnimationKey)
        active.add(opacityAnimation, forKey: Self.opacityAnimationKey)

        CATransaction.commit()
    }

    private func handlePressCancel() {
        if configuration.style.showsPressHighlight {
            support.setHighlighted(false, spring: configuration.motion.cancel, reduced: isReduceMotionActive)
        }
        cancelSettleTimer()
        let (targetIsPlaying, syncedToExternal) = syncState.cancelPress()

        let active = activeLayer(for: targetIsPlaying)
        let inactive = inactiveLayer(for: targetIsPlaying)

        let reduced = isReduceMotionActive
        let springParams = reduced
            ? configuration.motion.cancel.reducedMotionParameters()
            : configuration.motion.cancel
        let spring = ControlSpring(parameters: springParams)

        let fromScale: CGFloat = syncedToExternal ? Self.reducedPressScale : ControlButtonSupport.presentedScale(of: active)
        let fromOpacity: Float = syncedToExternal ? Float(Self.reducedPressOpacity) : ControlButtonSupport.presentedOpacity(of: active)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        active.removeAnimation(forKey: Self.scaleAnimationKey)
        active.removeAnimation(forKey: Self.opacityAnimationKey)
        inactive.removeAnimation(forKey: Self.scaleAnimationKey)
        inactive.removeAnimation(forKey: Self.opacityAnimationKey)

        inactive.transform = CATransform3DMakeScale(Self.hiddenScale, Self.hiddenScale, 1)
        inactive.opacity = 0

        active.transform = CATransform3DIdentity
        active.opacity = 1

        let scaleAnimation = spring.makeCoreAnimation(
            keyPath: "transform.scale",
            fromValue: Double(fromScale),
            toValue: 1.0
        )
        let opacityAnimation = spring.makeCoreAnimation(
            keyPath: "opacity",
            fromValue: fromOpacity,
            toValue: Float(1.0)
        )
        active.add(scaleAnimation, forKey: Self.scaleAnimationKey)
        active.add(opacityAnimation, forKey: Self.opacityAnimationKey)

        CATransaction.commit()
        updateAccessibility()
    }

    private func handleCommitRelease() {
        if configuration.style.showsPressHighlight {
            support.setHighlighted(false, spring: configuration.motion.symbolEnter, reduced: isReduceMotionActive)
        }
        let (generation, fromIsPlaying, toIsPlaying) = syncState.commitLocalToggle()

        runSymbolTransition(
            fromIsPlaying: fromIsPlaying,
            toIsPlaying: toIsPlaying,
            generation: generation
        )
        updateAccessibility()
        support.triggerHaptics(for: configuration.style.hapticFeedback)

        support.scheduleActionCommit(delay: configuration.motion.actionCommitDelay) { [weak self] in
            guard let self, self.isEnabled else { return }
            self.onToggle?()
        }
    }

    private func runSymbolTransition(
        fromIsPlaying: Bool,
        toIsPlaying: Bool,
        generation: UInt64
    ) {
        cancelSettleTimer()

        let exitingLayer = activeLayer(for: fromIsPlaying)
        let enteringLayer = activeLayer(for: toIsPlaying)

        let exitFromScale = ControlButtonSupport.presentedScale(of: exitingLayer)
        let exitFromOpacity = ControlButtonSupport.presentedOpacity(of: exitingLayer)

        let reduced = isReduceMotionActive
        let settleDelay: TimeInterval

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        exitingLayer.removeAnimation(forKey: Self.scaleAnimationKey)
        exitingLayer.removeAnimation(forKey: Self.opacityAnimationKey)
        enteringLayer.removeAnimation(forKey: Self.scaleAnimationKey)
        enteringLayer.removeAnimation(forKey: Self.opacityAnimationKey)

        if reduced {
            // Reduce Motion: direct zero-bounce crossfade without 40ms gap or 0.05 scale pop.
            let crossfadeSpring = ControlSpring(
                parameters: ControlSpringParameters(duration: Self.reducedCrossfadeDuration, bounce: 0)
            )

            exitingLayer.transform = CATransform3DIdentity
            exitingLayer.opacity = 0
            enteringLayer.transform = CATransform3DIdentity
            enteringLayer.opacity = 1

            let exitScale = crossfadeSpring.makeCoreAnimation(
                keyPath: "transform.scale",
                fromValue: Double(exitFromScale),
                toValue: 1.0
            )
            let exitOpacity = crossfadeSpring.makeCoreAnimation(
                keyPath: "opacity",
                fromValue: exitFromOpacity,
                toValue: Float(0)
            )
            exitingLayer.add(exitScale, forKey: Self.scaleAnimationKey)
            exitingLayer.add(exitOpacity, forKey: Self.opacityAnimationKey)

            let enterOpacity = crossfadeSpring.makeCoreAnimation(
                keyPath: "opacity",
                fromValue: Float(0),
                toValue: Float(1)
            )
            enteringLayer.add(enterOpacity, forKey: Self.opacityAnimationKey)

            settleDelay = enterOpacity.duration
        } else {
            // Full Motion: single CATransaction handing off exiting layer -> entering layer + 40ms.
            let exitSpring = ControlSpring(parameters: configuration.motion.symbolExit)
            let enterSpring = ControlSpring(parameters: configuration.motion.symbolEnter)
            let handoffDelay = configuration.motion.symbolHandoffDelay

            exitingLayer.transform = CATransform3DMakeScale(Self.hiddenScale, Self.hiddenScale, 1)
            exitingLayer.opacity = 0
            enteringLayer.transform = CATransform3DIdentity
            enteringLayer.opacity = 1

            let exitScale = exitSpring.makeCoreAnimation(
                keyPath: "transform.scale",
                fromValue: Double(exitFromScale),
                toValue: Double(Self.hiddenScale)
            )
            let exitOpacity = exitSpring.makeCoreAnimation(
                keyPath: "opacity",
                fromValue: exitFromOpacity,
                toValue: Float(0)
            )
            exitingLayer.add(exitScale, forKey: Self.scaleAnimationKey)
            exitingLayer.add(exitOpacity, forKey: Self.opacityAnimationKey)

            let enterScale = enterSpring.makeCoreAnimation(
                keyPath: "transform.scale",
                fromValue: Double(Self.enterInitialScale),
                toValue: 1.0
            )
            let enterOpacity = enterSpring.makeCoreAnimation(
                keyPath: "opacity",
                fromValue: Float(0),
                toValue: Float(1)
            )

            if handoffDelay > 0 {
                let beginTime = enteringLayer.convertTime(CACurrentMediaTime(), from: nil) + handoffDelay
                enterScale.beginTime = beginTime
                enterScale.fillMode = .backwards
                enterOpacity.beginTime = beginTime
                enterOpacity.fillMode = .backwards
            }

            enteringLayer.add(enterScale, forKey: Self.scaleAnimationKey)
            enteringLayer.add(enterOpacity, forKey: Self.opacityAnimationKey)

            settleDelay = handoffDelay + max(enterScale.duration, exitScale.duration)
        }

        CATransaction.commit()
        scheduleSettleCheck(after: settleDelay, generation: generation)
    }

    private func scheduleSettleCheck(after delay: TimeInterval, generation: UInt64) {
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.settleWorkItem = nil
                if let reconciledIsPlaying = self.syncState.finishLocalAnimation(generation: generation) {
                    self.applyReconciledCrossfade(to: reconciledIsPlaying)
                }
            }
        }
        settleWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, delay), execute: item)
    }

    private func cancelSettleTimer() {
        settleWorkItem?.cancel()
        settleWorkItem = nil
    }

    private func applyReconciledCrossfade(to targetIsPlaying: Bool) {
        let active = activeLayer(for: targetIsPlaying)
        let inactive = inactiveLayer(for: targetIsPlaying)
        let spring = ControlSpring(
            parameters: ControlSpringParameters(duration: Self.reducedCrossfadeDuration, bounce: 0)
        )

        let activeFromOpacity = ControlButtonSupport.presentedOpacity(of: active)
        let inactiveFromOpacity = ControlButtonSupport.presentedOpacity(of: inactive)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        active.removeAnimation(forKey: Self.scaleAnimationKey)
        active.removeAnimation(forKey: Self.opacityAnimationKey)
        inactive.removeAnimation(forKey: Self.scaleAnimationKey)
        inactive.removeAnimation(forKey: Self.opacityAnimationKey)

        active.transform = CATransform3DIdentity
        active.opacity = 1
        inactive.transform = CATransform3DMakeScale(Self.hiddenScale, Self.hiddenScale, 1)
        inactive.opacity = 0

        let fadeIn = spring.makeCoreAnimation(
            keyPath: "opacity",
            fromValue: activeFromOpacity,
            toValue: Float(1)
        )
        let fadeOut = spring.makeCoreAnimation(
            keyPath: "opacity",
            fromValue: inactiveFromOpacity,
            toValue: Float(0)
        )
        active.add(fadeIn, forKey: Self.opacityAnimationKey)
        inactive.add(fadeOut, forKey: Self.opacityAnimationKey)

        CATransaction.commit()
        updateAccessibility()
    }

    private func cancelActiveInteraction(cancelPendingActions: Bool) {
        if cancelPendingActions {
            support.cancelPendingActionCommits()
        }
        let effect = pressStateMachine.cancel()
        if effect == .cancelPress {
            handlePressCancel()
        }
    }
}

#if os(iOS)
extension PlayPauseButtonView: UIPointerInteractionDelegate {
    public func pointerInteraction(
        _ interaction: UIPointerInteraction,
        styleFor region: UIPointerRegion
    ) -> UIPointerStyle? {
        guard isEnabled, window != nil else { return nil }
        return UIPointerStyle(effect: .highlight(UITargetedPreview(view: self)))
    }
}
#endif
