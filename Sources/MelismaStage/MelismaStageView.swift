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
    /// The lyrics surface. Attach a `LyricsController` or drive it directly.
    public let lyricsView = LyricsView(frame: .zero)

    private var backdropPass: BackdropRenderPass?
    private var stageLayer: CAMetalLayer?
    private var configurationState = MelismaStageConfiguration()

    public var artwork: CGImage? {
        didSet {
            guard artwork !== oldValue else { return }
            backdropPass?.artwork = artwork
        }
    }

    public var stageConfiguration: MelismaStageConfiguration {
        get { configurationState }
        set {
            configurationState = newValue
            backdropPass?.configuration = .init(
                frameStride: newValue.backdropFrameStride,
                backdrop: newValue.backdrop
            )
            backdropPass?.isPlaying = newValue.isPlaying
        }
    }

    public var isPlaying: Bool {
        get { configurationState.isPlaying }
        set {
            configurationState.isPlaying = newValue
            backdropPass?.isPlaying = newValue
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
                    guard let self else { return }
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
        stageLayer = layer

        lyricsView.autoresizingMask = [.width, .height]
        addSubview(lyricsView)

        guard let device = MTLCreateSystemDefaultDevice() else { return }
        layer.device = device
        guard let pass = try? BackdropRenderPass(device: device) else { return }
        pass.artwork = artwork
        pass.configuration = .init(
            frameStride: configurationState.backdropFrameStride,
            backdrop: configurationState.backdrop
        )
        pass.isPlaying = configurationState.isPlaying
        pass.audioEnergy = audioEnergy
        backdropPass = pass
        lyricsView.attachCompositeTarget(layer: layer) { commandBuffer, texture, hostTime in
            pass.encode(into: texture, commandBuffer: commandBuffer, hostTime: hostTime)
        }
    }

    public override func layout() {
        super.layout()
        lyricsView.frame = bounds
        if let stageLayer {
            let scale = window?.backingScaleFactor ?? 2
            stageLayer.contentsScale = scale
            let size = CGSize(
                width: max(1, (bounds.width * scale).rounded()),
                height: max(1, (bounds.height * scale).rounded())
            )
            if stageLayer.drawableSize != size {
                stageLayer.drawableSize = size
            }
        }
        lyricsView.needsLayout = true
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

    public var artwork: CGImage? {
        didSet {
            guard artwork !== oldValue else { return }
            backdropPass?.artwork = artwork
        }
    }

    public var stageConfiguration: MelismaStageConfiguration {
        get { configurationState }
        set {
            configurationState = newValue
            backdropPass?.configuration = .init(
                frameStride: newValue.backdropFrameStride,
                backdrop: newValue.backdrop
            )
            backdropPass?.isPlaying = newValue.isPlaying
        }
    }

    public var isPlaying: Bool {
        get { configurationState.isPlaying }
        set {
            configurationState.isPlaying = newValue
            backdropPass?.isPlaying = newValue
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
                    guard let self else { return }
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

        guard let device = MTLCreateSystemDefaultDevice() else { return }
        layer.device = device
        guard let pass = try? BackdropRenderPass(device: device) else { return }
        pass.artwork = artwork
        pass.configuration = .init(
            frameStride: configurationState.backdropFrameStride,
            backdrop: configurationState.backdrop
        )
        pass.isPlaying = configurationState.isPlaying
        pass.audioEnergy = audioEnergy
        backdropPass = pass
        lyricsView.attachCompositeTarget(layer: layer) { commandBuffer, texture, hostTime in
            pass.encode(into: texture, commandBuffer: commandBuffer, hostTime: hostTime)
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        lyricsView.frame = bounds
        if let layer = self.layer as? CAMetalLayer {
            let scale = window?.screen.scale ?? traitCollection.displayScale
            layer.contentsScale = scale
            let size = CGSize(
                width: max(1, (bounds.width * scale).rounded()),
                height: max(1, (bounds.height * scale).rounded())
            )
            if layer.drawableSize != size {
                layer.drawableSize = size
            }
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

    /// Stops rendering and releases GPU resources. Call from `dismantleUIView`.
    public func releaseRenderingResources() {
        lyricsView.detachCompositeTarget()
        lyricsView.releaseRenderingResources()
        backdropPass?.releaseResources()
        backdropPass = nil
    }
}
#endif

/// Backdrop options for a shared stage.
public struct MelismaStageConfiguration {
    public var backdrop: BackdropConfiguration
    /// Re-render the backdrop every `n`-th frame. `2` pairs 60 fps lyrics with a
    /// 30 fps backdrop, and 120 fps lyrics with a 60 fps backdrop.
    public var backdropFrameStride: Int
    public var isPlaying: Bool

    public init(
        backdrop: BackdropConfiguration = .standard,
        backdropFrameStride: Int = 2,
        isPlaying: Bool = true
    ) {
        self.backdrop = backdrop
        self.backdropFrameStride = max(1, backdropFrameStride)
        self.isPlaying = isPlaying
    }
}
