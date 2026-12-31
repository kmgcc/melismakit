#if canImport(SwiftUI)
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif
import CoreGraphics
import SwiftUI

/// SwiftUI bridge for `FluidBackdropView`.
@MainActor
public struct MelismaBackdropView {
    public var artwork: CGImage?
    public var configuration: BackdropConfiguration
    public var audioEnergy: BackdropAudioEnergy
    public var isPlaying: Bool
    /// Optional per-frame energy source sampled by the view on every rendered frame.
    /// See `FluidBackdropView.audioEnergyProvider`.
    public var audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)?
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    public init(
        artwork: CGImage? = nil,
        configuration: BackdropConfiguration = .standard,
        audioEnergy: BackdropAudioEnergy = .zero,
        isPlaying: Bool = true,
        audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? = nil
    ) {
        self.artwork = artwork
        self.configuration = configuration
        self.audioEnergy = audioEnergy
        self.isPlaying = isPlaying
        self.audioEnergyProvider = audioEnergyProvider
    }

    #if os(macOS)
    public init(
        artwork: NSImage,
        configuration: BackdropConfiguration = .standard,
        audioEnergy: BackdropAudioEnergy = .zero,
        isPlaying: Bool = true,
        audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? = nil
    ) {
        self.init(
            artwork: artwork.cgImage(forProposedRect: nil, context: nil, hints: nil),
            configuration: configuration,
            audioEnergy: audioEnergy,
            isPlaying: isPlaying,
            audioEnergyProvider: audioEnergyProvider
        )
    }

    public init(
        nsImage: NSImage?,
        configuration: BackdropConfiguration = .standard,
        audioEnergy: BackdropAudioEnergy = .zero,
        isPlaying: Bool = true,
        audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? = nil
    ) {
        self.init(
            artwork: nsImage?.cgImage(forProposedRect: nil, context: nil, hints: nil),
            configuration: configuration,
            audioEnergy: audioEnergy,
            isPlaying: isPlaying,
            audioEnergyProvider: audioEnergyProvider
        )
    }
    #elseif os(iOS)
    public init(
        artwork: UIImage,
        configuration: BackdropConfiguration = .standard,
        audioEnergy: BackdropAudioEnergy = .zero,
        isPlaying: Bool = true,
        audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? = nil
    ) {
        self.init(
            artwork: artwork.cgImage,
            configuration: configuration,
            audioEnergy: audioEnergy,
            isPlaying: isPlaying,
            audioEnergyProvider: audioEnergyProvider
        )
    }

    public init(
        uiImage: UIImage?,
        configuration: BackdropConfiguration = .standard,
        audioEnergy: BackdropAudioEnergy = .zero,
        isPlaying: Bool = true,
        audioEnergyProvider: (@MainActor () -> BackdropAudioEnergy)? = nil
    ) {
        self.init(
            artwork: uiImage?.cgImage,
            configuration: configuration,
            audioEnergy: audioEnergy,
            isPlaying: isPlaying,
            audioEnergyProvider: audioEnergyProvider
        )
    }
    #endif

    @MainActor
    public final class Coordinator {
        fileprivate var lastArtwork: CGImage?
        fileprivate var hasAppliedInitialArtwork = false
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    private func applyState(to view: FluidBackdropView, coordinator: Coordinator) {
        if view.configuration != configuration {
            view.configuration = configuration
        }
        view.reduceMotionOverride = accessibilityReduceMotion ? true : nil
        if view.isPlaying != isPlaying {
            view.isPlaying = isPlaying
        }
        if view.audioEnergy != audioEnergy {
            view.audioEnergy = audioEnergy
        }
        view.audioEnergyProvider = audioEnergyProvider
        if !coordinator.hasAppliedInitialArtwork || coordinator.lastArtwork !== artwork {
            let animate = coordinator.hasAppliedInitialArtwork
            coordinator.hasAppliedInitialArtwork = true
            coordinator.lastArtwork = artwork
            view.setArtwork(artwork, animated: animate)
        }
    }
}

#if os(macOS)
extension MelismaBackdropView: NSViewRepresentable {
    public typealias NSViewType = FluidBackdropView

    public func makeNSView(context: Context) -> FluidBackdropView {
        let view = FluidBackdropView(frame: .zero)
        applyState(to: view, coordinator: context.coordinator)
        return view
    }

    public func updateNSView(_ nsView: FluidBackdropView, context: Context) {
        applyState(to: nsView, coordinator: context.coordinator)
    }

    public static func dismantleNSView(_ nsView: FluidBackdropView, coordinator: Coordinator) {
        nsView.releaseRenderingResources()
    }
}
#elseif os(iOS)
extension MelismaBackdropView: UIViewRepresentable {
    public typealias UIViewType = FluidBackdropView

    public func makeUIView(context: Context) -> FluidBackdropView {
        let view = FluidBackdropView(frame: .zero)
        applyState(to: view, coordinator: context.coordinator)
        return view
    }

    public func updateUIView(_ uiView: FluidBackdropView, context: Context) {
        applyState(to: uiView, coordinator: context.coordinator)
    }

    public static func dismantleUIView(_ uiView: FluidBackdropView, coordinator: Coordinator) {
        uiView.releaseRenderingResources()
    }
}
#endif
#endif
