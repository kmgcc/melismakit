import AVFoundation
import Foundation
import MelismaBackground
import QuartzCore

/// Lightweight playback clock + optional local `AVAudioPlayer` + simulated beat energy driver.
@MainActor
final class PlaygroundAudioEngine: ObservableObject {
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 60
    @Published var playbackRate: Double = 1.0
    @Published var loadedAudioName: String?
    @Published var audioEnergy: BackdropAudioEnergy = .zero
    @Published var simulateBeat: Bool = true

    private var player: AVAudioPlayer?
    private var anchorTime: Double = 0
    private var anchorHost: Double = CACurrentMediaTime()
    private var timer: Timer?

    var onTick: ((Double, Bool, Bool) -> Void)?

    init() {
        startTimer()
    }

    func loadAudio(from url: URL, notify: Bool = true) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let audioPlayer = try AVAudioPlayer(contentsOf: url)
        audioPlayer.isMeteringEnabled = true
        audioPlayer.enableRate = true
        audioPlayer.rate = Float(playbackRate)
        audioPlayer.prepareToPlay()
        player?.stop()
        player = audioPlayer
        loadedAudioName = url.lastPathComponent
        duration = max(1, audioPlayer.duration)
        seek(to: 0, notify: notify)
    }

    func clearAudio() {
        player?.stop()
        player = nil
        loadedAudioName = nil
    }

    func togglePlayPause() {
        setPlaying(!isPlaying)
    }

    func setPlaying(_ playing: Bool) {
        let now = CACurrentMediaTime()
        let current = sampledTime(at: now)
        anchorTime = current
        anchorHost = now
        isPlaying = playing
        if let player {
            player.rate = Float(playbackRate)
            if playing {
                player.currentTime = min(current, player.duration)
                player.play()
            } else {
                player.pause()
            }
        }
        currentTime = current
        onTick?(current, playing, false)
    }

    func seek(to time: Double, notify: Bool = true) {
        let clamped = min(max(0, time), max(1, duration))
        let now = CACurrentMediaTime()
        anchorTime = clamped
        anchorHost = now
        currentTime = clamped
        if let player {
            player.currentTime = min(clamped, player.duration)
        }
        if notify {
            onTick?(clamped, isPlaying, true)
        }
    }

    func setPlaybackRate(_ rate: Double) {
        let now = CACurrentMediaTime()
        anchorTime = sampledTime(at: now)
        anchorHost = now
        playbackRate = rate
        player?.rate = Float(rate)
    }

    func sampledTime(at host: Double = CACurrentMediaTime()) -> Double {
        if let player, isPlaying {
            return player.currentTime
        }
        if isPlaying {
            let advanced = anchorTime + max(0, host - anchorHost) * playbackRate
            if advanced >= duration {
                return duration
            }
            return advanced
        }
        return anchorTime
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let t = sampledTime(at: now)
        if isPlaying {
            currentTime = t
            if t >= duration - 0.02 {
                setPlaying(false)
            } else {
                onTick?(t, true, false)
            }
            if simulateBeat {
                if let player {
                    player.updateMeters()
                    let avg = player.averagePower(forChannel: 0)
                    let peak = player.peakPower(forChannel: 0)
                    let normAvg = Float(min(1, max(0, (avg + 42.0) / 42.0)))
                    let normPeak = Float(min(1, max(0, (peak + 36.0) / 36.0)))
                    audioEnergy = BackdropAudioEnergy(
                        bass: min(1, normPeak * 0.95),
                        lowMid: min(1, normAvg * 0.92),
                        midHigh: min(1, normAvg * 0.78),
                        presence: min(1, normPeak * 0.65)
                    )
                } else {
                    let phase = now * 2.15 * .pi
                    let kick = pow(max(0, sin(phase)), 4)
                    let mid = 0.28 + 0.32 * (0.5 + 0.5 * sin(phase * 0.5 + 0.9))
                    audioEnergy = BackdropAudioEnergy(
                        bass: Float(min(1, 0.25 + 0.70 * kick)),
                        lowMid: Float(mid),
                        midHigh: Float(0.22 + 0.30 * (0.5 + 0.5 * cos(phase * 0.75))),
                        presence: Float(0.18 + 0.25 * (0.5 + 0.5 * sin(phase * 1.3)))
                    )
                }
            }
        } else if simulateBeat {
            audioEnergy = .zero
        }
    }
}
