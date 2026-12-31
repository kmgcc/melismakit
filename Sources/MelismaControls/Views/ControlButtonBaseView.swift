import CoreGraphics
import Foundation
import QuartzCore

#if os(macOS)
import AppKit
/// Platform native view type (`NSView` on macOS, `UIView` on iOS).
public typealias ControlPlatformView = NSView
#elseif os(iOS)
import UIKit
/// Platform native view type (`NSView` on macOS, `UIView` on iOS).
public typealias ControlPlatformView = UIView
#endif

/// Shared `@MainActor` infrastructure for native transport control buttons:
/// - Reduce Motion resolution and system notification observation
/// - Multi-tap-safe delayed action commit scheduling with cancel-on-disable/detach/deinit
/// - Platform haptic feedback
/// - `CALayer` presentation sampling and animated `fillColor` updates
@MainActor
internal final class ControlButtonSupport {
    private nonisolated(unsafe) var reduceMotionObserver: NSObjectProtocol?
    #if os(macOS)
    private nonisolated(unsafe) var windowResignObserver: NSObjectProtocol?
    #elseif os(iOS)
    private nonisolated(unsafe) var sceneBackgroundObserver: NSObjectProtocol?
    #endif
    private nonisolated(unsafe) var pendingActionCommits: [UUID: DispatchWorkItem] = [:]

    /// Optional Reduce Motion override pushed from SwiftUI `@Environment(\.accessibilityReduceMotion)`.
    var swiftUIReduceMotionOverride: Bool?

    /// Cached system Reduce Motion setting kept up to date via notifications.
    private(set) var systemReduceMotionEnabled: Bool = ControlButtonSupport.querySystemReduceMotion()

    /// Whether native AppKit `CALayer.compositingFilter` should be applied directly.
    /// SwiftUI wrappers disable this so `.blendMode(_:)` owns blending without double-application.
    var appliesNativeCompositingFilter: Bool = true

    #if os(iOS)
    private var lightImpactGenerator: UIImpactFeedbackGenerator?
    private var mediumImpactGenerator: UIImpactFeedbackGenerator?
    private var selectionGenerator: UISelectionFeedbackGenerator?
    #endif

    init(onReduceMotionChanged: @escaping @MainActor () -> Void = {}) {
        #if os(macOS)
        reduceMotionObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let updated = Self.querySystemReduceMotion()
                if updated != self.systemReduceMotionEnabled {
                    self.systemReduceMotionEnabled = updated
                    onReduceMotionChanged()
                }
            }
        }
        #elseif os(iOS)
        reduceMotionObserver = NotificationCenter.default.addObserver(
            forName: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let updated = Self.querySystemReduceMotion()
                if updated != self.systemReduceMotionEnabled {
                    self.systemReduceMotionEnabled = updated
                    onReduceMotionChanged()
                }
            }
        }
        #endif
    }

    deinit {
        if let observer = reduceMotionObserver {
            #if os(macOS)
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            #elseif os(iOS)
            NotificationCenter.default.removeObserver(observer)
            #endif
        }
        #if os(macOS)
        if let observer = windowResignObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        #elseif os(iOS)
        if let observer = sceneBackgroundObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        #endif
        for workItem in pendingActionCommits.values {
            workItem.cancel()
        }
        pendingActionCommits.removeAll()
    }

    // MARK: - Reduce Motion

    static func querySystemReduceMotion() -> Bool {
        #if os(macOS)
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #elseif os(iOS)
        return UIAccessibility.isReduceMotionEnabled
        #else
        return false
        #endif
    }

    func isReduceMotionActive(for behavior: ControlReduceMotionBehavior) -> Bool {
        switch behavior {
        case .system:
            if let swiftUIOverride = swiftUIReduceMotionOverride {
                return swiftUIOverride || systemReduceMotionEnabled
            }
            return systemReduceMotionEnabled
        case .forceReduced:
            return true
        case .ignore:
            return false
        }
    }

    // MARK: - macOS Window Resign Observation

    #if os(macOS)
    func observeWindowResignKey(
        for window: NSWindow?,
        onResign: @escaping @MainActor () -> Void
    ) {
        if let observer = windowResignObserver {
            NotificationCenter.default.removeObserver(observer)
            windowResignObserver = nil
        }
        guard let window else { return }
        windowResignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: window,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                onResign()
            }
        }
    }
    #elseif os(iOS)
    func observeBackground(for scene: UIWindowScene?, onBackground: @escaping @MainActor () -> Void) {
        if let observer = sceneBackgroundObserver {
            NotificationCenter.default.removeObserver(observer)
            sceneBackgroundObserver = nil
        }
        guard let scene else { return }
        sceneBackgroundObserver = NotificationCenter.default.addObserver(
            forName: UIScene.didEnterBackgroundNotification, object: scene, queue: .main
        ) { _ in
            MainActor.assumeIsolated { onBackground() }
        }
    }
    #endif

    // MARK: - Action Commit Scheduling

    func scheduleActionCommit(
        delay: TimeInterval,
        action: @escaping @MainActor () -> Void
    ) {
        guard delay > 0 else {
            action()
            return
        }

        let token = UUID()
        let workItem = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pendingActionCommits.removeValue(forKey: token)
                action()
            }
        }
        pendingActionCommits[token] = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    func cancelPendingActionCommits() {
        for workItem in pendingActionCommits.values {
            workItem.cancel()
        }
        pendingActionCommits.removeAll()
    }

    var pendingActionCommitCount: Int {
        pendingActionCommits.count
    }

    // MARK: - Haptic Feedback

    func prepareHaptics(for feedback: ControlHapticFeedback) {
        #if os(iOS)
        switch resolvedHaptic(feedback) {
        case .none:
            break
        case .light:
            let generator = lightImpactGenerator ?? UIImpactFeedbackGenerator(style: .light)
            lightImpactGenerator = generator
            generator.prepare()
        case .medium:
            let generator = mediumImpactGenerator ?? UIImpactFeedbackGenerator(style: .medium)
            mediumImpactGenerator = generator
            generator.prepare()
        case .selection:
            let generator = selectionGenerator ?? UISelectionFeedbackGenerator()
            selectionGenerator = generator
            generator.prepare()
        case .automatic:
            break
        }
        #endif
    }

    func triggerHaptics(for feedback: ControlHapticFeedback) {
        let resolved = resolvedHaptic(feedback)
        #if os(macOS)
        switch resolved {
        case .none, .automatic:
            break
        case .light, .selection:
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        case .medium:
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        #elseif os(iOS)
        switch resolved {
        case .none, .automatic:
            break
        case .light:
            let generator = lightImpactGenerator ?? UIImpactFeedbackGenerator(style: .light)
            lightImpactGenerator = generator
            generator.impactOccurred()
        case .medium:
            let generator = mediumImpactGenerator ?? UIImpactFeedbackGenerator(style: .medium)
            mediumImpactGenerator = generator
            generator.impactOccurred()
        case .selection:
            let generator = selectionGenerator ?? UISelectionFeedbackGenerator()
            selectionGenerator = generator
            generator.selectionChanged()
        }
        #endif
    }

    private func resolvedHaptic(_ feedback: ControlHapticFeedback) -> ControlHapticFeedback {
        guard feedback == .automatic else { return feedback }
        #if os(iOS)
        return .light
        #else
        return .none
        #endif
    }

    // MARK: - Press feedback

    // A sibling of the symbol so compression and the skip relay never distort the circle.
    private(set) var highlightLayer: CALayer?

    func layoutHighlight(behind symbol: CALayer, configuration: ControlConfiguration, color: CGColor) {
        guard configuration.style.createsPressHighlightLayer else {
            highlightLayer?.removeFromSuperlayer()
            highlightLayer = nil
            return
        }
        ensureHighlightLayer(behind: symbol, configuration: configuration, color: color)
    }

    func ensureHighlightLayer(behind symbol: CALayer, configuration: ControlConfiguration, color: CGColor) {
        let circle = highlightLayer ?? CALayer()
        if highlightLayer == nil {
            circle.opacity = 0
            symbol.superlayer?.insertSublayer(circle, below: symbol)
            highlightLayer = circle
        }
        let metrics = configuration.metrics
        let diameter = metrics.hitSize
        circle.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        circle.position = symbol.position
        circle.cornerRadius = diameter / 2
        circle.backgroundColor = color.copy(alpha: color.alpha * 0.10)
    }

    func pulseHighlight(
        pressSpring: ControlSpringParameters,
        releaseSpring: ControlSpringParameters,
        reduced: Bool
    ) {
        guard let circle = highlightLayer else { return }
        let current = circle.presentation()?.opacity ?? circle.opacity
        let attackParams = reduced
            ? pressSpring.reducedMotionParameters()
            : pressSpring
        let decayParams = reduced
            ? releaseSpring.reducedMotionParameters()
            : ControlSpringParameters(duration: releaseSpring.duration * 1.65, bounce: 0)

        let attackDuration = min(max(attackParams.duration * 0.55, 0.05), 0.16)
        let decayDuration = ControlSpring(parameters: decayParams).coreAnimationSettlingDuration()
        let totalDuration = attackDuration + decayDuration
        let peakTime = attackDuration / totalDuration

        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [current, Float(1.0), Float(0.0)]
        animation.keyTimes = [0, NSNumber(value: peakTime), 1]
        animation.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
        ]
        animation.duration = totalDuration
        animation.isRemovedOnCompletion = true

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        circle.opacity = 0
        circle.add(animation, forKey: "press.opacity")
        CATransaction.commit()
    }

    static func pulseOpacity(
        on layer: CALayer,
        key: String,
        targetOpacity: Float,
        duration: TimeInterval
    ) {
        let safeDuration = max(0.08, duration)
        let current = presentedOpacity(of: layer)
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [current, min(1, max(0, targetOpacity)), Float(1.0)]
        animation.keyTimes = [0, 0.3, 1]
        animation.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .easeInEaseOut)
        ]
        animation.duration = safeDuration
        animation.isRemovedOnCompletion = true

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = 1
        layer.add(animation, forKey: key)
        CATransaction.commit()
    }

    func setHighlighted(_ highlighted: Bool, spring: ControlSpringParameters, reduced: Bool) {
        guard let circle = highlightLayer else { return }
        let target: Float = highlighted ? 1 : 0
        let current = circle.presentation()?.opacity ?? circle.opacity
        // A bouncing opacity crosses zero early and can flash again on the rebound.
        // Keep the release tied to the button timing with a longer, critically damped tail.
        let parameters: ControlSpringParameters
        if reduced {
            parameters = spring.reducedMotionParameters()
        } else if highlighted {
            parameters = spring
        } else {
            parameters = ControlSpringParameters(duration: spring.duration * 1.65, bounce: 0)
        }
        let animation = ControlSpring(parameters: parameters).makeCoreAnimation(
            keyPath: "opacity", fromValue: current, toValue: target
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        circle.opacity = target
        circle.add(animation, forKey: "press.opacity")
        CATransaction.commit()
    }

    func resetHighlight() {
        guard let circle = highlightLayer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        circle.removeAllAnimations()
        circle.opacity = 0
        CATransaction.commit()
    }

    // MARK: - Core Animation Helpers

    static func presentedScale(of layer: CALayer) -> CGFloat {
        let source = layer.presentation() ?? layer
        if let value = source.value(forKeyPath: "transform.scale") as? NSNumber {
            let scale = CGFloat(value.doubleValue)
            if scale.isFinite {
                return max(0.001, scale)
            }
        }
        return 1
    }

    static func presentedOpacity(of layer: CALayer) -> Float {
        let source = layer.presentation() ?? layer
        let opacity = source.opacity
        return opacity.isFinite ? min(1, max(0, opacity)) : 1
    }

    static func applyFillColor(
        _ targetColor: CGColor,
        to layers: [CAShapeLayer],
        animated: Bool,
        duration: TimeInterval
    ) {
        let shouldAnimate = animated && duration > 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in layers {
            let currentColor = layer.presentation()?.fillColor ?? layer.fillColor
            layer.removeAnimation(forKey: "color.fillColor")
            layer.fillColor = targetColor
            if shouldAnimate, let currentColor {
                let animation = CABasicAnimation(keyPath: "fillColor")
                animation.fromValue = currentColor
                animation.toValue = targetColor
                animation.duration = duration
                animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                animation.isRemovedOnCompletion = true
                layer.add(animation, forKey: "color.fillColor")
            }
        }
        CATransaction.commit()
    }

    static func applyNativeBlendMode(
        _ mode: ControlBlendMode,
        isEnabled: Bool,
        appliesNativeFilter: Bool,
        to layer: CALayer
    ) {
        #if os(macOS)
        let filter: Any?
        if appliesNativeFilter && isEnabled {
            filter = mode.makeCoreImageFilter()
        } else {
            filter = nil
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.compositingFilter = filter
        CATransaction.commit()
        #else
        // On iOS, CALayer.compositingFilter is intentionally never touched.
        _ = (mode, isEnabled, appliesNativeFilter, layer)
        #endif
    }
}
