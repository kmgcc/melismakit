import CoreGraphics
import MelismaBackground
import MelismaControls
import MelismaKit
import SwiftUI

/// Isolated leaf view that observes `PlaygroundAudioEngine` ONLY for `isPlaying`.
/// Band energy reaches `MelismaBackdropView` through its per-frame provider, which reads
/// the spectrum at the playback position, so audio frames never invalidate any SwiftUI view.
struct LiveFluidBackdropLeaf: View {
    let artwork: CGImage?
    let configuration: BackdropConfiguration
    @ObservedObject var audioEngine: PlaygroundAudioEngine
    var overrideIsPlaying: Bool? = nil
    var useSimulatedBeat: Bool = true
    var manualEnergy: BackdropAudioEnergy = .zero

    init(
        artwork: CGImage?,
        configuration: BackdropConfiguration,
        audioEngine: PlaygroundAudioEngine,
        overrideIsPlaying: Bool? = nil,
        useSimulatedBeat: Bool = true,
        manualEnergy: BackdropAudioEnergy = .zero
    ) {
        self.artwork = artwork
        self.configuration = configuration
        self._audioEngine = ObservedObject(wrappedValue: audioEngine)
        self.overrideIsPlaying = overrideIsPlaying
        self.useSimulatedBeat = useSimulatedBeat
        self.manualEnergy = manualEnergy
    }

    var body: some View {
        MelismaBackdropView(
            artwork: artwork,
            configuration: configuration,
            audioEnergy: useSimulatedBeat ? .zero : manualEnergy,
            isPlaying: overrideIsPlaying ?? audioEngine.isPlaying,
            audioEnergyProvider: energyProvider
        )
    }

    private var energyProvider: (@MainActor () -> BackdropAudioEnergy)? {
        guard useSimulatedBeat else { return nil }
        let engine = audioEngine
        return { engine.currentEnergy() }
    }
}

/// Keep transport updates local to this shared Lyrics and Background footer.
struct LiveTransportFooter: View {
    let state: PlaygroundState
    @ObservedObject var audioEngine: PlaygroundAudioEngine
    let showsLyricsFollow: Bool

    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0

    var body: some View {
        HStack(spacing: 12) {
            PlayPauseButton(
                isPlaying: audioEngine.isPlaying,
                configuration: ControlConfiguration(metrics: .compact),
                action: { audioEngine.togglePlayPause() }
            )

            Text(formatTime(isScrubbing ? scrubTime : audioEngine.currentTime))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)

            Slider(
                value: Binding(
                    get: { isScrubbing ? scrubTime : audioEngine.currentTime },
                    set: { newValue in
                        scrubTime = newValue
                        state.seek(to: newValue, motion: .immediate)
                    }
                ),
                in: 0...max(1, audioEngine.duration),
                onEditingChanged: { editing in
                    isScrubbing = editing
                    if !editing {
                        state.seek(to: scrubTime, motion: .immediate)
                    }
                }
            )

            Text(formatTime(audioEngine.duration))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)

            Menu {
                ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { rate in
                    Button(String(format: "%.3g×", rate)) {
                        audioEngine.setPlaybackRate(rate)
                    }
                }
            } label: {
                Text(String(format: "%.3g×", audioEngine.playbackRate))
                    .font(.caption.monospacedDigit())
                    .frame(minWidth: 32)
            }
            .controlSize(.small)

            if showsLyricsFollow {
                HStack(spacing: 4) {
                    Button("跟随当前") {
                        state.lyricsController.followCurrentLyrics()
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .help("手动滚动歌词后，回到正在播放的这一行并恢复自动跟随。")
                    ParameterInfoBadge(text: "手动滚动歌词后，回到正在播放的这一行并恢复自动跟随。不会改变播放进度。")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func formatTime(_ seconds: Double) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}

/// Isolated leaf view for `NowPlayingPage` progress bar and transport controls.
struct LiveNowPlayingDeckControls: View {
    let state: PlaygroundState
    @ObservedObject var audioEngine: PlaygroundAudioEngine
    let metrics: ControlMetrics

    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Slider(
                    value: Binding(
                        get: { isScrubbing ? scrubTime : audioEngine.currentTime },
                        set: { newValue in
                            scrubTime = newValue
                            state.seek(to: newValue, motion: .immediate)
                        }
                    ),
                    in: 0...max(1, audioEngine.duration),
                    onEditingChanged: { editing in
                        isScrubbing = editing
                        if !editing {
                            state.seek(to: scrubTime, motion: .immediate)
                        }
                    }
                )
                .tint(.white)

                HStack {
                    Text(formatTime(isScrubbing ? scrubTime : audioEngine.currentTime))
                    Spacer()
                    Text(formatTime(audioEngine.duration))
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.white.opacity(0.68))
            }

            TransportControls(
                isPlaying: audioEngine.isPlaying,
                canSkipPrevious: true,
                canSkipNext: true,
                configuration: ControlConfiguration(
                    metrics: metrics,
                    style: ControlStyle(tintColor: .white(1, alpha: 0.96))
                ),
                onPrevious: { state.switchActiveTrack(offset: -1) },
                onPlayPause: { audioEngine.togglePlayPause() },
                onNext: { state.switchActiveTrack(offset: 1) }
            )
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let clamped = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}
