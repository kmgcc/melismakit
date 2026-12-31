#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
import CoreGraphics
import Foundation
import Metal
import MetalKit
import QuartzCore

#if os(macOS)
/// Native Metal silk-fold fluid artwork backdrop view.
///
/// Hosts an internal `MTKView` so callers do not need to import `MetalKit`.
/// Automatically smooths audio energy frame-rate-independently, crossfades between artworks,
/// pauses rendering when detached from a window, and sleeps cleanly once idle (`isPlaying == false`
/// and `configuration.pauseWhenIdle == true`).
@MainActor
public final class FluidBackdropView: NSView {
    private var mtkView: MTKView?
    private var renderer: FluidBackdropRenderer?
    private var delegateProxy: RenderDelegate?
    private var state = FluidBackdropState(isPlaying: true)
    private var lastFrameTimestamp: CFTimeInterval?
    private var storedArtwork: CGImage?
    private var hasInstalledInitialArtwork = false
    private var reduceMotionObserver: NSObjectProtocol?

    /// Overrides the system Reduce Motion setting when `configuration.reduceMotionBehavior` is `.system`.
    public var reduceMotionOverride: Bool? {
        didSet {
            guard reduceMotionOverride != oldValue else { return }
            state.markNeedsRefresh()
            updateRenderLoopState()
        }
    }

    private var systemReduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    var effectiveReduceMotion: Bool {
        configuration.reduceMotionBehavior.isReduced(system: reduceMotionOverride ?? systemReduceMotion)
    }

    deinit {
        if let reduceMotionObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(reduceMotionObserver)
        }
    }

    public var artwork: CGImage? {
        get { storedArtwork }
        set {
            guard newValue !== storedArtwork else { return }
            setArtwork(newValue, animated: hasInstalledInitialArtwork)
        }
    }

    public var configuration: BackdropConfiguration = .standard {
        didSet {
            guard configuration != oldValue else { return }
            mtkView?.preferredFramesPerSecond = configuration.preferredFramesPerSecond
            state.markNeedsRefresh()
            updateRenderLoopState()
        }
    }

    public var audioEnergy: BackdropAudioEnergy = .zero {
        didSet {
            let reduced = effectiveReduceMotion
            state.setTargetAudio(audioEnergy, reduceMotion: reduced)
            if !reduced { updateRenderLoopState() }
        }
    }

    /// Optional per-frame energy source. When set, it is sampled on every rendered frame
    /// instead of waiting for `audioEnergy` assignments, so a host can feed analysis results
    /// without a main-actor hop and a SwiftUI update per sample. The render loop still
    /// follows `isPlaying` and `configuration.pauseWhenIdle`.
    public var audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)?

    public var isPlaying: Bool = true {
        didSet {
            guard isPlaying != oldValue else { return }
            let reduced = effectiveReduceMotion
            state.setPlaying(isPlaying, reduceMotion: reduced)
            if !reduced { updateRenderLoopState() }
        }
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    public func setArtwork(_ image: CGImage?, animated: Bool = true) {
        storedArtwork = image
        let shouldAnimate = animated && hasInstalledInitialArtwork
        hasInstalledInitialArtwork = true
        ensureRendererIfPossible()
        renderer?.updateArtwork(image, animated: shouldAnimate)
        state.beginArtworkTransition(animated: shouldAnimate, duration: configuration.crossfadeDuration)
        updateRenderLoopState()
    }

    public func setArtwork(_ image: NSImage?, animated: Bool = true) {
        let cgImage = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        setArtwork(cgImage, animated: animated)
    }

    /// Renders a deterministic snapshot of the current backdrop state to an sRGB `CGImage`.
    public func renderSnapshot(size: CGSize) -> CGImage? {
        makeSnapshot(size: size)
    }

    public func releaseRenderingResources() {
        mtkView?.isPaused = true
        lastFrameTimestamp = nil
        renderer?.releaseAllTextures()
        renderer = nil
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            mtkView?.isPaused = true
            lastFrameTimestamp = nil
        } else {
            ensureRendererIfPossible()
            state.markNeedsRefresh()
            updateRenderLoopState()
        }
    }

    public override func layout() {
        super.layout()
        mtkView?.frame = bounds
    }
}
#elseif os(iOS)
/// Native Metal silk-fold fluid artwork backdrop view.
///
/// Hosts an internal `MTKView` so callers do not need to import `MetalKit`.
/// Automatically smooths audio energy frame-rate-independently, crossfades between artworks,
/// pauses rendering when detached from a window, and sleeps cleanly once idle (`isPlaying == false`
/// and `configuration.pauseWhenIdle == true`).
@MainActor
public final class FluidBackdropView: UIView {
    private var mtkView: MTKView?
    private var renderer: FluidBackdropRenderer?
    private var delegateProxy: RenderDelegate?
    private var state = FluidBackdropState(isPlaying: true)
    private var lastFrameTimestamp: CFTimeInterval?
    private var storedArtwork: CGImage?
    private var hasInstalledInitialArtwork = false
    private var reduceMotionObserver: NSObjectProtocol?

    /// Overrides the system Reduce Motion setting when `configuration.reduceMotionBehavior` is `.system`.
    public var reduceMotionOverride: Bool? {
        didSet {
            guard reduceMotionOverride != oldValue else { return }
            state.markNeedsRefresh()
            updateRenderLoopState()
        }
    }

    private var systemReduceMotion = UIAccessibility.isReduceMotionEnabled

    var effectiveReduceMotion: Bool {
        configuration.reduceMotionBehavior.isReduced(system: reduceMotionOverride ?? systemReduceMotion)
    }

    deinit {
        if let reduceMotionObserver {
            NotificationCenter.default.removeObserver(reduceMotionObserver)
        }
    }

    public var artwork: CGImage? {
        get { storedArtwork }
        set {
            guard newValue !== storedArtwork else { return }
            setArtwork(newValue, animated: hasInstalledInitialArtwork)
        }
    }

    public var configuration: BackdropConfiguration = .standard {
        didSet {
            guard configuration != oldValue else { return }
            mtkView?.preferredFramesPerSecond = configuration.preferredFramesPerSecond
            state.markNeedsRefresh()
            updateRenderLoopState()
        }
    }

    public var audioEnergy: BackdropAudioEnergy = .zero {
        didSet {
            let reduced = effectiveReduceMotion
            state.setTargetAudio(audioEnergy, reduceMotion: reduced)
            if !reduced { updateRenderLoopState() }
        }
    }

    /// Optional per-frame energy source. When set, it is sampled on every rendered frame
    /// instead of waiting for `audioEnergy` assignments, so a host can feed analysis results
    /// without a main-actor hop and a SwiftUI update per sample. The render loop still
    /// follows `isPlaying` and `configuration.pauseWhenIdle`.
    public var audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)?

    public var isPlaying: Bool = true {
        didSet {
            guard isPlaying != oldValue else { return }
            let reduced = effectiveReduceMotion
            state.setPlaying(isPlaying, reduceMotion: reduced)
            if !reduced { updateRenderLoopState() }
        }
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    public func setArtwork(_ image: CGImage?, animated: Bool = true) {
        storedArtwork = image
        let shouldAnimate = animated && hasInstalledInitialArtwork
        hasInstalledInitialArtwork = true
        ensureRendererIfPossible()
        renderer?.updateArtwork(image, animated: shouldAnimate)
        state.beginArtworkTransition(animated: shouldAnimate, duration: configuration.crossfadeDuration)
        updateRenderLoopState()
    }

    public func setArtwork(_ image: UIImage?, animated: Bool = true) {
        setArtwork(image?.cgImage, animated: animated)
    }

    /// Renders a deterministic snapshot of the current backdrop state to an sRGB `CGImage`.
    public func renderSnapshot(size: CGSize) -> CGImage? {
        makeSnapshot(size: size)
    }

    public func releaseRenderingResources() {
        mtkView?.isPaused = true
        lastFrameTimestamp = nil
        renderer?.releaseAllTextures()
        renderer = nil
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            mtkView?.isPaused = true
            lastFrameTimestamp = nil
        } else {
            ensureRendererIfPossible()
            state.markNeedsRefresh()
            updateRenderLoopState()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        mtkView?.frame = bounds
    }
}
#endif

// MARK: - Shared Internal Setup & Render Loop

private extension FluidBackdropView {
    final class RenderDelegate: NSObject, MTKViewDelegate {
        weak var owner: FluidBackdropView?

        init(owner: FluidBackdropView) {
            self.owner = owner
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            MainActor.assumeIsolated {
                owner?.handleDrawableSizeChange(size)
            }
        }

        func draw(in view: MTKView) {
            MainActor.assumeIsolated {
                owner?.drawFrame(in: view)
            }
        }
    }

    func commonInit() {
        #if os(macOS)
        wantsLayer = true
        layer?.isOpaque = true
        #elseif os(iOS)
        isOpaque = true
        #endif

        guard let device = MTLCreateSystemDefaultDevice() else {
            return
        }

        let metalView = MTKView(frame: bounds, device: device)
        // Render directly into FP16 extended-sRGB (identical [0, 1] transfer curve to sRGB)
        // so smooth dark gradients never suffer 8-bit/10-bit quantization banding or dither grain.
        metalView.colorPixelFormat = .rgba16Float
        metalView.framebufferOnly = true
        metalView.clearColor = MTLClearColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1.0)
        metalView.preferredFramesPerSecond = configuration.preferredFramesPerSecond
        metalView.enableSetNeedsDisplay = false
        metalView.isPaused = true

        let extendedSRGB = CGColorSpace(name: CGColorSpace.extendedSRGB)
        #if os(macOS)
        metalView.colorspace = extendedSRGB
        metalView.wantsLayer = true
        metalView.layer?.isOpaque = true
        metalView.autoresizingMask = [.width, .height]
        #elseif os(iOS)
        (metalView.layer as? CAMetalLayer)?.colorspace = extendedSRGB
        metalView.isOpaque = true
        metalView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        #endif

        let proxy = RenderDelegate(owner: self)
        metalView.delegate = proxy

        addSubview(metalView)
        self.mtkView = metalView
        self.delegateProxy = proxy

        #if os(macOS)
        reduceMotionObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemReduceMotionChanged(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) }
        }
        #elseif os(iOS)
        reduceMotionObserver = NotificationCenter.default.addObserver(
            forName: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemReduceMotionChanged(UIAccessibility.isReduceMotionEnabled) }
        }
        #endif

        if effectiveReduceMotion {
            state.motionVelocity = 0
        }
        state.randomizeMeshVariant()
        ensureRendererIfPossible()
    }

    func ensureRendererIfPossible() {
        guard renderer == nil, let device = mtkView?.device else { return }
        if let created = try? FluidBackdropRenderer(device: device) {
            renderer = created
            if hasInstalledInitialArtwork {
                created.updateArtwork(storedArtwork, animated: false)
            }
        }
    }

    func makeSnapshot(size: CGSize) -> CGImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        ensureRendererIfPossible()
        guard let renderer else { return nil }
        let reduceMotion = effectiveReduceMotion
        guard let texture = renderer.renderOffscreen(
            size: size,
            time: state.simulationTime,
            morphProgress: state.morphProgress,
            foldIntensity: configuration.foldIntensity,
            pauseRelax: reduceMotion ? 1.0 : state.pauseRelax,
            crossfadeProgress: state.easedCrossfade,
            audioEnergy: reduceMotion ? .zero : state.shapedAudio,
            configuration: configuration,
            pixelFormat: .rgba8Unorm,
            meshVariant: state.activeMeshVariant
        ) else {
            return nil
        }
        return renderer.makeCGImage(from: texture)
    }

    func handleDrawableSizeChange(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        state.markNeedsRefresh()
        updateRenderLoopState()
    }

    func systemReduceMotionChanged(_ value: Bool) {
        let previous = effectiveReduceMotion
        systemReduceMotion = value
        guard previous != effectiveReduceMotion else { return }
        state.markNeedsRefresh()
        updateRenderLoopState()
    }

    func updateRenderLoopState() {
        guard let mtkView else { return }
        guard window != nil else {
            mtkView.isPaused = true
            lastFrameTimestamp = nil
            return
        }

        if state.shouldKeepRendering(configuration: configuration, reduceMotion: effectiveReduceMotion) {
            if mtkView.isPaused {
                lastFrameTimestamp = CACurrentMediaTime()
                mtkView.isPaused = false
            }
        } else {
            mtkView.isPaused = true
            lastFrameTimestamp = nil
        }
    }

    func drawFrame(in view: MTKView) {
        guard window != nil else {
            view.isPaused = true
            lastFrameTimestamp = nil
            return
        }

        ensureRendererIfPossible()
        guard let renderer else {
            view.isPaused = true
            return
        }

        guard let drawable = view.currentDrawable else {
            return
        }

        let now = CACurrentMediaTime()
        let dt: Double
        if let last = lastFrameTimestamp {
            dt = max(0, min(now - last, 0.1))
        } else {
            dt = 0
        }
        lastFrameTimestamp = now

        let reduceMotion = effectiveReduceMotion
        if !reduceMotion, let audioEnergyProvider {
            state.setTargetAudio(audioEnergyProvider())
        }
        let keepRunning = state.step(deltaTime: dt, configuration: configuration, reduceMotion: reduceMotion)

        renderer.render(
            to: drawable.texture,
            drawable: drawable,
            time: state.simulationTime,
            morphProgress: state.morphProgress,
            foldIntensity: configuration.foldIntensity,
            pauseRelax: state.pauseRelax,
            crossfadeProgress: state.easedCrossfade,
            audioEnergy: state.shapedAudio,
            configuration: configuration,
            meshVariant: state.activeMeshVariant
        )

        if !keepRunning {
            view.isPaused = true
            lastFrameTimestamp = nil
        }
    }
}
