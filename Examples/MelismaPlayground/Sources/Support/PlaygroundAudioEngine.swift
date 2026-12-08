import Accelerate
import AVFoundation
import Foundation
import MelismaBackground
import QuartzCore
import os

/// Latest analyzed energy. Written on the audio render thread and read on the main thread
/// at draw time, so no main-actor hop sits between analysis and the backdrop.
final class PlaygroundAudioEnergyBox: @unchecked Sendable {
    private var lock = os_unfair_lock_s()
    private var value: BackdropAudioEnergy = .zero

    func store(_ energy: BackdropAudioEnergy) {
        os_unfair_lock_lock(&lock)
        value = energy
        os_unfair_lock_unlock(&lock)
    }

    func load() -> BackdropAudioEnergy {
        os_unfair_lock_lock(&lock)
        defer { os_unfair_lock_unlock(&lock) }
        return value
    }
}

/// Real-time 4-band FFT spectrum analyzer turning PCM buffers into dynamic `BackdropAudioEnergy`.
///
/// Analysis runs on a sliding 1024-sample Hann window that advances by one tap buffer
/// (512 samples, ~94 Hz at 48 kHz), so the estimate stays within ~11 ms of the newest sample.
private final class PlaygroundSpectrumAnalyzer: @unchecked Sendable {
    private let fftSize = 1024
    private let log2n: vDSP_Length = 10
    private let fftSetup: FFTSetup?
    private var window: [Float]
    private var real: [Float]
    private var imag: [Float]
    private var magnitudes: [Float]
    /// Ring buffer holding the newest `fftSize` mono samples.
    private var samples: [Float]
    private var writeIndex = 0
    private var windowed: [Float]

    // Adaptive slow-tracking noise floor / peak envelope per band so mastered loud tracks
    // and quiet acoustic tracks both show lively, rhythmic contrast.
    private var runningFloor: [Float] = [0.05, 0.05, 0.04, 0.03]
    private var runningPeak: [Float] = [0.25, 0.25, 0.20, 0.15]

    init() {
        fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        window = [Float](repeating: 0, count: fftSize)
        vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        real = [Float](repeating: 0, count: fftSize / 2)
        imag = [Float](repeating: 0, count: fftSize / 2)
        magnitudes = [Float](repeating: 0, count: fftSize / 2)
        samples = [Float](repeating: 0, count: fftSize)
        windowed = [Float](repeating: 0, count: fftSize)
    }

    deinit {
        if let fftSetup {
            vDSP_destroy_fftsetup(fftSetup)
        }
    }

    func analyze(buffer: AVAudioPCMBuffer) -> BackdropAudioEnergy {
        guard let fftSetup,
              let channelData = buffer.floatChannelData,
              buffer.frameLength > 0 else {
            return .zero
        }
        let frameCount = min(Int(buffer.frameLength), fftSize)
        let channels = Int(buffer.format.channelCount)
        let sampleRate = Float(buffer.format.sampleRate)
        guard sampleRate > 0 else { return .zero }

        // Mix down to mono into the ring buffer, keeping the newest `fftSize` samples.
        if channels >= 2 {
            let left = channelData[0]
            let right = channelData[1]
            for i in 0..<frameCount {
                samples[writeIndex] = (left[i] + right[i]) * 0.5
                writeIndex = (writeIndex + 1) % fftSize
            }
        } else {
            let src = channelData[0]
            for i in 0..<frameCount {
                samples[writeIndex] = src[i]
                writeIndex = (writeIndex + 1) % fftSize
            }
        }
        // Oldest sample first, with the Hann window applied.
        for i in 0..<fftSize {
            windowed[i] = samples[(writeIndex + i) % fftSize] * window[i]
        }

        let half = fftSize / 2
        real.withUnsafeMutableBufferPointer { realBuf in
            imag.withUnsafeMutableBufferPointer { imagBuf in
                var split = DSPSplitComplex(realp: realBuf.baseAddress!, imagp: imagBuf.baseAddress!)
                windowed.withUnsafeBufferPointer { monoBuf in
                    monoBuf.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) { complexPtr in
                        vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(fftSetup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(half))
            }
        }

        let binHz = sampleRate / Float(fftSize)
        let ranges: [(Float, Float)] = [
            (25, 160),      // bass
            (160, 550),     // lowMid
            (550, 2400),    // midHigh
            (2400, 12000),  // presence
        ]

        var normalized = [Float](repeating: 0, count: 4)
        for (band, (loHz, hiHz)) in ranges.enumerated() {
            let loBin = max(1, Int((loHz / binHz).rounded(.down)))
            let hiBin = min(half - 1, max(loBin, Int((hiHz / binHz).rounded(.up))))
            var sum: Float = 0
            for b in loBin...hiBin {
                sum += sqrtf(max(0, magnitudes[b]))
            }
            let avgMag = sum / Float(max(1, hiBin - loBin + 1)) / Float(fftSize)
            // Log compression (dB-like) preserves transient kick/snare punch.
            let logLevel = log1p(avgMag * 48.0) / log1p(48.0)

            // Slow adaptive floor/peak envelope to emphasize musical dynamics.
            runningFloor[band] = runningFloor[band] * 0.97 + min(runningFloor[band], logLevel) * 0.03
            let targetPeak = max(logLevel, runningPeak[band] * 0.992)
            runningPeak[band] = max(runningFloor[band] + 0.08, targetPeak)

            let span = max(0.08, runningPeak[band] - runningFloor[band])
            let dynamic = min(1, max(0, (logLevel - runningFloor[band] * 0.85) / span))
            normalized[band] = powf(dynamic, 1.35)
        }

        return BackdropAudioEnergy(
            bass: normalized[0],
            lowMid: normalized[1],
            midHigh: normalized[2],
            presence: normalized[3]
        )
    }

    func reset() {
        runningFloor = [0.05, 0.05, 0.04, 0.03]
        runningPeak = [0.25, 0.25, 0.20, 0.15]
        for i in 0..<fftSize { samples[i] = 0 }
        writeIndex = 0
    }
}

/// Sample-accurate `AVAudioEngine` playback engine with real 4-band FFT audio reactivity
/// and synthetic clock fallback when no local audio file is loaded.
@MainActor
final class PlaygroundAudioEngine: ObservableObject {
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 60
    @Published var playbackRate: Double = 1.0
    @Published var loadedAudioName: String?
    @Published var simulateBeat: Bool = true

    /// Latest band energy, read by the backdrop view on every rendered frame.
    let energyBox = PlaygroundAudioEnergyBox()

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let analyzer = PlaygroundSpectrumAnalyzer()

    private var audioFile: AVAudioFile?
    private var fileSampleRate: Double = 44100
    private var fileFrameLength: AVAudioFramePosition = 0
    private var scheduledStartFrame: AVAudioFramePosition = 0
    private var engineConfigured = false
    private var tapInstalled = false

    private var anchorTime: Double = 0
    private var anchorHost: Double = CACurrentMediaTime()
    private var lastLyricSyncHost: Double = 0
    private var timer: Timer?

    var onTick: ((Double, Bool, Bool) -> Void)?

    init() {
        startTimer()
    }

    func loadAudio(from url: URL, notify: Bool = true) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        stopAudioNode()
        let file = try AVAudioFile(forReading: url)
        audioFile = file
        fileSampleRate = max(1, file.processingFormat.sampleRate)
        fileFrameLength = file.length
        loadedAudioName = url.lastPathComponent
        duration = max(1, Double(fileFrameLength) / fileSampleRate)
        analyzer.reset()

        try configureEngineIfNeeded(format: file.processingFormat)
        seek(to: 0, notify: notify)
    }

    func clearAudio() {
        stopAudioNode()
        audioFile = nil
        loadedAudioName = nil
        energyBox.store(.zero)
        analyzer.reset()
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

        if let file = audioFile {
            if playing {
                do {
                    try ensureEngineRunning(format: file.processingFormat)
                    scheduleFile(file, fromSeconds: current)
                    timePitch.rate = Float(playbackRate)
                    playerNode.play()
                } catch {
                    isPlaying = false
                }
            } else {
                playerNode.stop()
                energyBox.store(.zero)
            }
        } else if !playing {
            energyBox.store(.zero)
        }

        currentTime = current
        lastLyricSyncHost = now
        onTick?(current, isPlaying, false)
    }

    func seek(to time: Double, notify: Bool = true) {
        let clamped = min(max(0, time), max(1, duration))
        let now = CACurrentMediaTime()
        anchorTime = clamped
        anchorHost = now
        currentTime = clamped

        if let file = audioFile {
            let wasPlaying = isPlaying
            playerNode.stop()
            scheduledStartFrame = framePosition(for: clamped)
            if wasPlaying {
                do {
                    try ensureEngineRunning(format: file.processingFormat)
                    scheduleFile(file, fromSeconds: clamped)
                    timePitch.rate = Float(playbackRate)
                    playerNode.play()
                } catch {
                    isPlaying = false
                }
            }
        }

        lastLyricSyncHost = now
        if notify {
            onTick?(clamped, isPlaying, true)
        }
    }

    func setPlaybackRate(_ rate: Double) {
        let now = CACurrentMediaTime()
        anchorTime = sampledTime(at: now)
        anchorHost = now
        playbackRate = rate
        timePitch.rate = Float(rate)
        lastLyricSyncHost = now
        onTick?(anchorTime, isPlaying, false)
    }

    func sampledTime(at host: Double = CACurrentMediaTime()) -> Double {
        if audioFile != nil, isPlaying,
           let nodeTime = playerNode.lastRenderTime,
           let playerTime = playerNode.playerTime(forNodeTime: nodeTime) {
            let frame = scheduledStartFrame + playerTime.sampleTime
            let seconds = Double(max(0, frame)) / max(1, playerTime.sampleRate)
            return min(duration, max(0, seconds))
        }
        if isPlaying {
            let advanced = anchorTime + max(0, host - anchorHost) * playbackRate
            return min(duration, max(0, advanced))
        }
        return anchorTime
    }

    // MARK: - AVAudioEngine Setup

    private func configureEngineIfNeeded(format: AVAudioFormat) throws {
        if !engineConfigured {
            engine.attach(playerNode)
            engine.attach(timePitch)
            engineConfigured = true
        }
        engine.disconnectNodeOutput(playerNode)
        engine.disconnectNodeOutput(timePitch)
        engine.connect(playerNode, to: timePitch, format: format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: format)

        if !tapInstalled {
            let mixer = engine.mainMixerNode
            let tapFormat = mixer.outputFormat(forBus: 0)
            let analyzerRef = analyzer
            let box = energyBox
            // 512-frame taps (~94 Hz at 48 kHz) feed the 1024-sample sliding analysis window.
            // The result goes straight into the box the backdrop view reads at draw time.
            mixer.installTap(onBus: 0, bufferSize: 512, format: tapFormat) { buffer, _ in
                box.store(analyzerRef.analyze(buffer: buffer))
            }
            tapInstalled = true
        }

        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
    }

    private func ensureEngineRunning(format: AVAudioFormat) throws {
        if !engineConfigured || !engine.isRunning {
            try configureEngineIfNeeded(format: format)
        }
    }

    private func scheduleFile(_ file: AVAudioFile, fromSeconds seconds: Double) {
        let startFrame = framePosition(for: seconds)
        scheduledStartFrame = startFrame
        let remaining = max(0, fileFrameLength - startFrame)
        guard remaining > 0 else { return }
        playerNode.stop()
        playerNode.scheduleSegment(
            file,
            startingFrame: startFrame,
            frameCount: AVAudioFrameCount(min(remaining, AVAudioFramePosition(UInt32.max))),
            at: nil
        )
    }

    private func framePosition(for seconds: Double) -> AVAudioFramePosition {
        let clamped = min(max(0, seconds), duration)
        return min(fileFrameLength, AVAudioFramePosition((clamped * fileSampleRate).rounded()))
    }

    private func stopAudioNode() {
        playerNode.stop()
    }

    // MARK: - Periodic UI Clock & Periodic Drift Resync

    private func startTimer() {
        timer?.invalidate()
        // 6 Hz keeps the transport slider smooth and drift resync timely while
        // avoiding unnecessary 15 Hz AppKit window/toolbar layout passes.
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 6.0, repeats: true) { [weak self] _ in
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
            if t >= duration - 0.03 {
                setPlaying(false)
                return
            }
            // Resync LyricsController only every 0.5s during steady playback so LyricsClock
            // glides purely on 120Hz CACurrentMediaTime() without periodic audio-buffer jitter.
            if now - lastLyricSyncHost >= 0.5 {
                lastLyricSyncHost = now
                onTick?(t, true, false)
            }
            if simulateBeat && audioFile == nil {
                let phase = now * 2.15 * .pi
                let kick = pow(max(0, sin(phase)), 4)
                let mid = 0.28 + 0.32 * (0.5 + 0.5 * sin(phase * 0.5 + 0.9))
                energyBox.store(BackdropAudioEnergy(
                    bass: Float(min(1, 0.25 + 0.70 * kick)),
                    lowMid: Float(mid),
                    midHigh: Float(0.22 + 0.30 * (0.5 + 0.5 * cos(phase * 0.75))),
                    presence: Float(0.18 + 0.25 * (0.5 + 0.5 * sin(phase * 1.3)))
                ))
            }
        } else if energyBox.load() != .zero {
            energyBox.store(.zero)
        }
    }
}
