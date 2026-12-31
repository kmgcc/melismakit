import CoreGraphics
import Foundation
import QuartzCore

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// Native Core Animation Previous/Next skip button with a 120 Hz three-arrow vector relay.
///
/// The press/release scale springs animate `containerLayer` independently of the three
/// `CAShapeLayer` arrow paths, so rapid consecutive taps restart the relay smoothly without
/// freezing, dropping frames, or misaligning geometry.
@MainActor
public final class SkipButtonView: ControlPlatformView {
    private static let pressScaleKey = "press.scale"
    private static let pressOpacityKey = "press.opacity"
    private static let relayPathKey = "relay.path"
    private static let relayOpacityKey = "relay.opacity"
    private static let reducedPressScale: CGFloat = 0.85
    private static let reducedPressOpacity: CGFloat = 0.90

    internal let containerLayer = CALayer()
    /// `[standby, gliding, exiting]`
    internal let arrowLayers: [CAShapeLayer] = [CAShapeLayer(), CAShapeLayer(), CAShapeLayer()]

    internal private(set) var pressStateMachine = ControlPressStateMachine()
    internal let support: ControlButtonSupport

    private var relay: SkipRelayTransition?
    private var basePath: CGPath = CGMutablePath()
    private var anchors: [CGFloat] = SkipRelayGeometry.anchors(for: .next)
    private var lastStageSize: CGFloat = -1
    private var lastLayoutDirection: SkipDirection?

    #if os(iOS)
    private weak var activeTouch: UITouch?
    #endif

    public var direction: SkipDirection {
        didSet {
            guard direction != oldValue else { return }
            layoutStage(forceRebuildGeometry: true)
            updateAccessibility()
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

    public var onTrigger: (() -> Void)?

    public init(
        direction: SkipDirection,
        isEnabled: Bool = true,
        configuration: ControlConfiguration = .standard,
        onTrigger: (() -> Void)? = nil
    ) {
        self.direction = direction
        self.isEnabled = isEnabled
        self._configuration = configuration
        self.onTrigger = onTrigger
        self.support = ControlButtonSupport()

        let initialSize = configuration.metrics.hitSize
        super.init(frame: CGRect(x: 0, y: 0, width: initialSize, height: initialSize))

        configureViewAndLayers()
        layoutStage(forceRebuildGeometry: true)
        applyColor(animated: false)
        applyBlendMode()
        updateAccessibility()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var intrinsicContentSize: CGSize {
        let side = configuration.metrics.hitSize
        return CGSize(width: side, height: side)
    }

    /// Plays one three-arrow vector relay animation without invoking `onTrigger`.
    ///
    /// When Reduce Motion is active, the path relay is skipped per accessibility guidelines.
    public func triggerRelayAnimation() {
        guard isEnabled, !isReduceMotionActive else { return }
        let stageBounds = containerLayer.bounds
        guard stageBounds.width > 0 else { return }

        let spring = ControlSpring(parameters: configuration.motion.skipRelay)
        let stageSize = stageBounds.width
        let now = containerLayer.convertTime(CACurrentMediaTime(), from: nil)
        let next = SkipRelayTransition(spring: spring, size: stageSize, direction: direction,
                                       at: now, interrupting: relay?.sample(at: now))
        relay = next
        let sampledPoses = next.frames
        let duration = next.duration

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for (index, arrowLayer) in arrowLayers.enumerated() {
            let anchor = SkipRelayGeometry.centerAnchorRatio
            let pathValues: [CGPath] = sampledPoses.map { framePoses in
                SkipRelayGeometry.transformedPath(
                    basePath: basePath,
                    pose: framePoses[index],
                    anchorRatio: anchor,
                    stageBounds: stageBounds
                )
            }
            let opacityValues: [Float] = sampledPoses.map { framePoses in
                Float(framePoses[index].opacity)
            }

            arrowLayer.path = pathValues.last
            arrowLayer.opacity = opacityValues.last ?? 0

            let pathAnimation = CAKeyframeAnimation(keyPath: "path")
            pathAnimation.beginTime = now
            pathAnimation.values = pathValues
            pathAnimation.duration = duration
            pathAnimation.calculationMode = .linear
            pathAnimation.isRemovedOnCompletion = true
            arrowLayer.add(pathAnimation, forKey: Self.relayPathKey)

            let opacityAnimation = CAKeyframeAnimation(keyPath: "opacity")
            opacityAnimation.beginTime = now
            opacityAnimation.values = opacityValues
            opacityAnimation.duration = duration
            opacityAnimation.calculationMode = .linear
            opacityAnimation.isRemovedOnCompletion = true
            arrowLayer.add(opacityAnimation, forKey: Self.relayOpacityKey)
        }

        CATransaction.commit()
    }

    /// Plays a one-shot press/rebound and three-arrow relay feedback animation without invoking `onTrigger`.
    ///
    /// Intended for user-initiated external commands (keyboard media keys, Control Center, remotes).
    /// Do not call this for automatic track changes (such as advancing when a track finishes naturally).
    /// When `includesHighlight` is `nil`, follows `configuration.style.showsExternalPressHighlight` (default `false`).
    public func triggerPressFeedback(includesHighlight: Bool? = nil) {
        guard isEnabled else { return }
        if pressStateMachine.isPressing {
            // Keep the physical press envelope while acknowledging the independent skip event.
            triggerRelayAnimation()
            return
        }
        let reduced = isReduceMotionActive
        let shouldHighlight = includesHighlight ?? configuration.style.showsExternalPressHighlight
        if shouldHighlight {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            support.ensureHighlightLayer(behind: containerLayer, configuration: configuration, color: resolvedFillColor)
            CATransaction.commit()
            let pressSpring = configuration.motion.skipPress ?? configuration.motion.press
            support.pulseHighlight(
                pressSpring: pressSpring,
                releaseSpring: configuration.motion.skipRelease,
                reduced: reduced
            )
        }

        if reduced {
            ControlButtonSupport.pulseOpacity(
                on: containerLayer,
                key: Self.pressOpacityKey,
                targetOpacity: Float(Self.reducedPressOpacity),
                duration: configuration.motion.skipRelease.reducedMotionParameters().duration
            )
        } else {
            settleContainer(
                scale: 1,
                opacity: 1,
                springParameters: configuration.motion.skipRelease,
                reboundFrom: configuration.motion.skipPressScale
            )
            triggerRelayAnimation()
        }
    }

    // MARK: - Platform Lifecycle & Events

    #if os(macOS)
    public override var isFlipped: Bool { true }
    public override var isOpaque: Bool { false }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    public override func layout() {
        super.layout()
        layoutStage(forceRebuildGeometry: false)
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
        layoutStage(forceRebuildGeometry: false)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        support.observeBackground(for: window?.windowScene) { [weak self] in
            self?.activeTouch = nil
            self?.cancelActiveInteraction(cancelPendingActions: true)
        }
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

    // MARK: - Internal SwiftUI & Test Hooks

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
        direction: SkipDirection,
        isEnabled: Bool,
        configuration: ControlConfiguration,
        reduceMotion: Bool,
        colorAnimated: Bool
    ) {
        let hadNativeFilter = support.appliesNativeCompositingFilter
        support.appliesNativeCompositingFilter = false
        support.swiftUIReduceMotionOverride = reduceMotion
        if hadNativeFilter {
            applyBlendMode()
        }

        if direction != self.direction {
            self.direction = direction
        }

        let previousConfiguration = _configuration
        if configuration != previousConfiguration {
            _configuration = configuration
            applyConfigurationChange(from: previousConfiguration, colorAnimated: colorAnimated)
        }

        if isEnabled != self.isEnabled {
            self.isEnabled = isEnabled
        }
    }

    internal func prepareForDismantle() {
        onTrigger = nil
        cancelActiveInteraction(cancelPendingActions: true)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        containerLayer.removeAllAnimations()
        for arrow in arrowLayers {
            arrow.removeAllAnimations()
        }
        CATransaction.commit()
    }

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
        case .none, .beginPress:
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
        isExclusiveTouch = false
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

        containerLayer.masksToBounds = false
        for arrow in arrowLayers {
            containerLayer.addSublayer(arrow)
        }

        #if os(macOS)
        layer?.addSublayer(containerLayer)
        #elseif os(iOS)
        layer.addSublayer(containerLayer)
        #endif

        updateContentsScale()
    }

    private func layoutStage(forceRebuildGeometry: Bool) {
        let stageSize = configuration.metrics.skipSymbolSize
        let stageBounds = CGRect(x: 0, y: 0, width: stageSize, height: stageSize)
        let center: CGPoint
        if bounds.width > 0 && bounds.height > 0 {
            center = CGPoint(x: bounds.midX, y: bounds.midY)
        } else {
            let half = configuration.metrics.hitSize / 2
            center = CGPoint(x: half, y: half)
        }

        let geometryChanged = forceRebuildGeometry ||
            stageSize != lastStageSize ||
            direction != lastLayoutDirection

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        containerLayer.bounds = stageBounds
        containerLayer.position = center
        support.layoutHighlight(behind: containerLayer, configuration: configuration, color: resolvedFillColor)

        if geometryChanged {
            relay = nil
            lastStageSize = stageSize
            lastLayoutDirection = direction
            basePath = ControlSymbols.skipArrowPath(in: stageBounds, mirrored: direction == .previous)
            anchors = SkipRelayGeometry.anchors(for: direction)

            for arrow in arrowLayers {
                arrow.removeAnimation(forKey: Self.relayPathKey)
                arrow.removeAnimation(forKey: Self.relayOpacityKey)
                arrow.frame = stageBounds
            }
            let restPoses = SkipRelayGeometry.poses(
                progress: 1,
                stageSize: stageSize,
                direction: direction
            )
            applyPoses(restPoses)
        }
        CATransaction.commit()
    }

    private func applyPoses(_ poses: [SkipArrowPose]) {
        let stageBounds = containerLayer.bounds
        for (index, arrowLayer) in arrowLayers.enumerated() {
            arrowLayer.path = SkipRelayGeometry.transformedPath(
                basePath: basePath,
                pose: poses[index],
                anchorRatio: anchors[index],
                stageBounds: stageBounds
            )
            arrowLayer.opacity = Float(poses[index].opacity)
        }
    }

    private func updateContentsScale() {
        #if os(macOS)
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        #elseif os(iOS)
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        #endif
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        containerLayer.contentsScale = scale
        for arrow in arrowLayers {
            arrow.contentsScale = scale
        }
        CATransaction.commit()
    }

    private func applyConfigurationChange(
        from oldConfiguration: ControlConfiguration,
        colorAnimated: Bool
    ) {
        if configuration.metrics != oldConfiguration.metrics {
            invalidateIntrinsicContentSize()
            layoutStage(forceRebuildGeometry: true)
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
        support.layoutHighlight(behind: containerLayer, configuration: configuration, color: resolvedFillColor)
        CATransaction.commit()
        ControlButtonSupport.applyFillColor(
            resolvedFillColor,
            to: arrowLayers,
            animated: animated,
            duration: configuration.style.colorTransitionDuration
        )
    }

    private func applyBlendMode() {
        ControlButtonSupport.applyNativeBlendMode(
            configuration.style.blendMode,
            isEnabled: isEnabled,
            appliesNativeFilter: support.appliesNativeCompositingFilter,
            to: containerLayer
        )
    }

    private func updateAccessibility() {
        let labels = configuration.accessibilityLabels
        let label = direction == .previous ? labels.previous : labels.next
        #if os(macOS)
        setAccessibilityLabel(label)
        setAccessibilityEnabled(isEnabled)
        #elseif os(iOS)
        accessibilityLabel = label
        accessibilityTraits = isEnabled ? [.button] : [.button, .notEnabled]
        #endif
    }

    // MARK: - Container Press/Release Springs

    private func settleContainer(
        scale: CGFloat,
        opacity: CGFloat,
        springParameters: ControlSpringParameters,
        reboundFrom pressedScale: CGFloat? = nil
    ) {
        let spring = ControlSpring(parameters: springParameters)
        let fromScale = ControlButtonSupport.presentedScale(of: containerLayer)
        let fromOpacity = ControlButtonSupport.presentedOpacity(of: containerLayer)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        containerLayer.transform = CATransform3DMakeScale(scale, scale, 1)
        containerLayer.opacity = Float(opacity)

        let scaleAnimation: CAAnimation
        if let pressedScale {
            scaleAnimation = spring.skipRebound(from: Double(fromScale), pressedScale: Double(pressedScale))
        } else {
            scaleAnimation = spring.makeCoreAnimation(
                keyPath: "transform.scale", fromValue: Double(fromScale), toValue: Double(scale)
            )
        }
        let opacityAnimation = spring.makeCoreAnimation(
            keyPath: "opacity",
            fromValue: fromOpacity,
            toValue: Float(opacity)
        )

        containerLayer.add(scaleAnimation, forKey: Self.pressScaleKey)
        containerLayer.add(opacityAnimation, forKey: Self.pressOpacityKey)

        CATransaction.commit()
    }

    private func handlePressBegin() {
        let spring = configuration.motion.skipPress ?? configuration.motion.press
        if configuration.style.showsPressHighlight {
            support.setHighlighted(true, spring: spring, reduced: isReduceMotionActive)
        }
        let reduced = isReduceMotionActive
        let targetScale = reduced ? Self.reducedPressScale : configuration.motion.skipPressScale
        let targetOpacity = reduced ? Self.reducedPressOpacity : configuration.motion.pressOpacity
        let params = reduced
            ? spring.reducedMotionParameters()
            : spring
        settleContainer(scale: targetScale, opacity: targetOpacity, springParameters: params)
    }

    private func handlePressCancel() {
        let spring = configuration.motion.skipCancel ?? configuration.motion.cancel
        if configuration.style.showsPressHighlight {
            support.setHighlighted(false, spring: spring, reduced: isReduceMotionActive)
        }
        let reduced = isReduceMotionActive
        let params = reduced
            ? spring.reducedMotionParameters()
            : spring
        settleContainer(scale: 1, opacity: 1, springParameters: params)
    }

    private func handleCommitRelease() {
        if configuration.style.showsPressHighlight {
            support.setHighlighted(false, spring: configuration.motion.skipRelease, reduced: isReduceMotionActive)
        }
        let reduced = isReduceMotionActive
        let params = reduced
            ? configuration.motion.skipRelease.reducedMotionParameters()
            : configuration.motion.skipRelease
        settleContainer(scale: 1, opacity: 1, springParameters: params,
                        reboundFrom: reduced ? nil : configuration.motion.skipPressScale)

        if !reduced {
            triggerRelayAnimation()
        }

        support.triggerHaptics(for: configuration.style.hapticFeedback)

        support.scheduleActionCommit(delay: configuration.motion.actionCommitDelay) { [weak self] in
            guard let self, self.isEnabled else { return }
            self.onTrigger?()
        }
    }

    private func cancelActiveInteraction(cancelPendingActions: Bool) {
        if cancelPendingActions {
            #if os(iOS)
            activeTouch = nil
            #endif
            support.cancelPendingActionCommits()
            _ = pressStateMachine.cancel()
            relay = nil
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            containerLayer.removeAnimation(forKey: Self.pressScaleKey)
            containerLayer.removeAnimation(forKey: Self.pressOpacityKey)
            containerLayer.transform = CATransform3DIdentity
            containerLayer.opacity = 1
            support.resetHighlight()
            for arrow in arrowLayers {
                arrow.removeAnimation(forKey: Self.relayPathKey)
                arrow.removeAnimation(forKey: Self.relayOpacityKey)
            }
            applyPoses(SkipRelayGeometry.poses(progress: 1, stageSize: lastStageSize, direction: direction))
            CATransaction.commit()
            return
        }
        let effect = pressStateMachine.cancel()
        if effect == .cancelPress {
            handlePressCancel()
        }
    }
}

#if os(iOS)
extension SkipButtonView: UIPointerInteractionDelegate {
    public func pointerInteraction(
        _ interaction: UIPointerInteraction,
        styleFor region: UIPointerRegion
    ) -> UIPointerStyle? {
        guard isEnabled, window != nil else { return nil }
        return UIPointerStyle(effect: .highlight(UITargetedPreview(view: self)))
    }
}
#endif
