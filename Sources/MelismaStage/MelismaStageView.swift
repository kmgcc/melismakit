// MelismaStage — backdrop and lyrics on one Metal canvas.

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
import CoreGraphics
import Foundation
import MelismaBackground
import MelismaKit
import Metal
import QuartzCore

#if os(macOS)
/// Shared stage surface: the animated backdrop and the lyrics are encoded into
/// one `CAMetalLayer` drawable with a single command buffer.
///
/// The stage owns the backdrop pass and the shared drawable; the embedded
/// `LyricsView` keeps ownership of the clock, layout and interaction, and hands
/// its per-frame snapshot to this surface. Because the lyrics view no longer
/// presents its own layer, there is exactly one drawable and one compositing
/// step per frame.
@MainActor
public final class MelismaStageView: NSView {
    public override var isFlipped: Bool { true }

    /// The lyrics surface. Attach a `LyricsController` or drive it directly.
    public let lyricsView = LyricsView(frame: .zero)

    private var backdropPass: BackdropRenderPass?
    private var configurationState = MelismaStageConfiguration()
    private var reduceMotionObserver: NSObjectProtocol?

    /// Overrides the system Reduce Motion setting for both the lyrics and backdrop passes.
    public var reduceMotionOverride: Bool? {
        didSet {
            guard reduceMotionOverride != oldValue else { return }
            lyricsView.reduceMotionOverride = reduceMotionOverride
            syncReduceMotion()
        }
    }

    private var systemReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var effectiveReduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    private func syncReduceMotion() {
        guard let pass = backdropPass, pass.isReduceMotionEnabled != effectiveReduceMotion else { return }
        pass.isReduceMotionEnabled = effectiveReduceMotion
        lyricsView.requestCompositeFrame()
    }

    deinit {
        if let reduceMotionObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(reduceMotionObserver)
        }
    }

    public var artwork: CGImage? {
        didSet {
            guard artwork !== oldValue else { return }
            backdropPass?.artwork = artwork
            lyricsView.requestCompositeFrame()
        }
    }

    public var stageConfiguration: MelismaStageConfiguration {
        get { configurationState }
        set {
            guard configurationState != newValue else { return }
            if configurationState.lyricsFrame != newValue.lyricsFrame { needsLayout = true }
            configurationState = newValue
            backdropPass?.configuration = .init(
                frameStride: newValue.backdropFrameStride,
                backdrop: newValue.backdrop
            )
            backdropPass?.isPlaying = newValue.isPlaying
            lyricsView.requestCompositeFrame()
        }
    }

    public var isPlaying: Bool {
        get { configurationState.isPlaying }
        set {
            guard configurationState.isPlaying != newValue else { return }
            configurationState.isPlaying = newValue
            backdropPass?.isPlaying = newValue
            lyricsView.requestCompositeFrame()
        }
    }

    public var audioEnergy: BackdropAudioEnergy = .zero {
        didSet { backdropPass?.audioEnergy = audioEnergy }
    }

    /// Sampled on the main thread before each frame so audio reactivity stays
    /// off the SwiftUI invalidation path.
    public var audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? {
        didSet {
            lyricsView.willRenderFrame = audioEnergyProvider.map { provider in
                { [weak self] in
                    guard let self,
                          !self.configurationState.backdrop.reduceMotionBehavior.isReduced(system: self.effectiveReduceMotion)
                    else { return }
                    let energy = provider()
                    self.audioEnergy = energy
                }
            }
        }
    }

    public override init(frame frameRect: CGRect) {
        super.init(frame: frameRect)
        configure()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    public override func makeBackingLayer() -> CALayer { CAMetalLayer() }

    private func configure() {
        wantsLayer = true
        guard let layer = self.layer as? CAMetalLayer else { return }
        layer.isOpaque = true
        layer.framebufferOnly = true
        layer.pixelFormat = melismaLyricsPixelFormat
        layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        layer.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2

        lyricsView.autoresizingMask = [.width, .height]
        addSubview(lyricsView)

        guard let device = lyricsView.compositeDevice else { return }
        layer.device = device
        guard let pass = try? BackdropRenderPass(device: device) else { return }
        pass.artwork = artwork
        pass.configuration = .init(
            frameStride: configurationState.backdropFrameStride,
            backdrop: configurationState.backdrop
        )
        pass.isPlaying = configurationState.isPlaying
        pass.audioEnergy = audioEnergy
        pass.isReduceMotionEnabled = effectiveReduceMotion
        backdropPass = pass
        reduceMotionObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.systemReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                self?.syncReduceMotion()
            }
        }
        lyricsView.attachCheckedCompositeTarget(layer: layer, needsFrame: { pass.needsFrame }) { commandBuffer, texture, hostTime in
            pass.encode(into: texture, commandBuffer: commandBuffer, hostTime: hostTime)
        }
    }

    public override func layout() {
        super.layout()
        let previousCanvas = lyricsView.compositeCanvasSize
        let previousFrame = lyricsView.frame
        lyricsView.compositeCanvasSize = configurationState.lyricsFrame == nil ? nil : bounds.size
        lyricsView.frame = configurationState.lyricsFrame ?? bounds
        if previousCanvas != lyricsView.compositeCanvasSize || previousFrame != lyricsView.frame {
            lyricsView.requestCompositeFrame()
        }
        lyricsView.layoutSubtreeIfNeeded()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            backdropPass?.releaseResources()
            return
        }
        needsLayout = true
    }

    /// Stops rendering and releases GPU resources. Call from `dismantleNSView`.
    public func releaseRenderingResources() {
        lyricsView.willRenderFrame = nil
        lyricsView.detachCompositeTarget()
        lyricsView.releaseRenderingResources()
        backdropPass?.releaseResources()
        backdropPass = nil
    }
}
#elseif os(iOS)
/// Shared stage surface: the animated backdrop and the lyrics are encoded into
/// one `CAMetalLayer` drawable with a single command buffer.
@MainActor
public final class MelismaStageView: UIView {
    /// The lyrics surface. Attach a `LyricsController` or drive it directly.
    public let lyricsView = LyricsView(frame: .zero)

    private var backdropPass: BackdropRenderPass?
    private var configurationState = MelismaStageConfiguration()
    private var reduceMotionObserver: NSObjectProtocol?

    /// Overrides the system Reduce Motion setting for both the lyrics and backdrop passes.
    public var reduceMotionOverride: Bool? {
        didSet {
            guard reduceMotionOverride != oldValue else { return }
            lyricsView.reduceMotionOverride = reduceMotionOverride
            syncReduceMotion()
        }
    }

    private var systemReduceMotion = UIAccessibility.isReduceMotionEnabled
    private var effectiveReduceMotion: Bool { reduceMotionOverride ?? systemReduceMotion }

    private func syncReduceMotion() {
        guard let pass = backdropPass, pass.isReduceMotionEnabled != effectiveReduceMotion else { return }
        pass.isReduceMotionEnabled = effectiveReduceMotion
        lyricsView.requestCompositeFrame()
    }

    deinit {
        if let reduceMotionObserver {
            NotificationCenter.default.removeObserver(reduceMotionObserver)
        }
    }

    public var artwork: CGImage? {
        didSet {
            guard artwork !== oldValue else { return }
            backdropPass?.artwork = artwork
            lyricsView.requestCompositeFrame()
        }
    }

    public var stageConfiguration: MelismaStageConfiguration {
        get { configurationState }
        set {
            guard configurationState != newValue else { return }
            if configurationState.lyricsFrame != newValue.lyricsFrame { setNeedsLayout() }
            configurationState = newValue
            backdropPass?.configuration = .init(
                frameStride: newValue.backdropFrameStride,
                backdrop: newValue.backdrop
            )
            backdropPass?.isPlaying = newValue.isPlaying
            lyricsView.requestCompositeFrame()
        }
    }

    public var isPlaying: Bool {
        get { configurationState.isPlaying }
        set {
            guard configurationState.isPlaying != newValue else { return }
            configurationState.isPlaying = newValue
            backdropPass?.isPlaying = newValue
            lyricsView.requestCompositeFrame()
        }
    }

    public var audioEnergy: BackdropAudioEnergy = .zero {
        didSet { backdropPass?.audioEnergy = audioEnergy }
    }

    /// Sampled on the main thread before each frame so audio reactivity stays
    /// off the SwiftUI invalidation path.
    public var audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? {
        didSet {
            lyricsView.willRenderFrame = audioEnergyProvider.map { provider in
                { [weak self] in
                    guard let self,
                          !self.configurationState.backdrop.reduceMotionBehavior.isReduced(system: self.effectiveReduceMotion)
                    else { return }
                    let energy = provider()
                    self.audioEnergy = energy
                }
            }
        }
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    public override class var layerClass: AnyClass { CAMetalLayer.self }

    private func configure() {
        isOpaque = true
        backgroundColor = .black
        guard let layer = self.layer as? CAMetalLayer else { return }
        layer.isOpaque = true
        layer.framebufferOnly = true
        layer.pixelFormat = melismaLyricsPixelFormat
        layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        layer.contentsScale = traitCollection.displayScale

        lyricsView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(lyricsView)

        guard let device = lyricsView.compositeDevice else { return }
        layer.device = device
        guard let pass = try? BackdropRenderPass(device: device) else { return }
        pass.artwork = artwork
        pass.configuration = .init(
            frameStride: configurationState.backdropFrameStride,
            backdrop: configurationState.backdrop
        )
        pass.isPlaying = configurationState.isPlaying
        pass.audioEnergy = audioEnergy
        pass.isReduceMotionEnabled = effectiveReduceMotion
        backdropPass = pass
        reduceMotionObserver = NotificationCenter.default.addObserver(
            forName: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.systemReduceMotion = UIAccessibility.isReduceMotionEnabled
                self?.syncReduceMotion()
            }
        }
        lyricsView.attachCheckedCompositeTarget(layer: layer, needsFrame: { pass.needsFrame }) { commandBuffer, texture, hostTime in
            pass.encode(into: texture, commandBuffer: commandBuffer, hostTime: hostTime)
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let previousCanvas = lyricsView.compositeCanvasSize
        let previousFrame = lyricsView.frame
        lyricsView.compositeCanvasSize = configurationState.lyricsFrame == nil ? nil : bounds.size
        lyricsView.frame = configurationState.lyricsFrame ?? bounds
        if previousCanvas != lyricsView.compositeCanvasSize || previousFrame != lyricsView.frame {
            lyricsView.requestCompositeFrame()
        }
        lyricsView.setNeedsLayout()
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            backdropPass?.releaseResources()
            return
        }
        setNeedsLayout()
    }

    public override var isHidden: Bool {
        didSet {
            if oldValue != isHidden { lyricsView.requestCompositeFrame() }
        }
    }

    /// Stops rendering and releases GPU resources. Call from `dismantleUIView`.
    public func releaseRenderingResources() {
        lyricsView.willRenderFrame = nil
        lyricsView.detachCompositeTarget()
        lyricsView.releaseRenderingResources()
        backdropPass?.releaseResources()
        backdropPass = nil
    }
}
#endif

/// Backdrop options for a shared stage.
public struct MelismaStageConfiguration: Equatable, Sendable {
    public var backdrop: BackdropConfiguration
    /// Re-render the backdrop every `n`-th frame. `2` pairs 60 fps lyrics with a
    /// 30 fps backdrop, and 120 fps lyrics with a 60 fps backdrop.
    public var backdropFrameStride: Int
    public var isPlaying: Bool
    /// Lyrics layout and hit-testing area in top-left stage points. The
    /// backdrop always covers the stage. Defaults to the full stage.
    public var lyricsFrame: CGRect?

    public init(
        backdrop: BackdropConfiguration = .standard,
        backdropFrameStride: Int = 2,
        isPlaying: Bool = true,
        lyricsFrame: CGRect? = nil
    ) {
        self.backdrop = backdrop
        self.backdropFrameStride = max(1, backdropFrameStride)
        self.isPlaying = isPlaying
        self.lyricsFrame = lyricsFrame
    }
}
