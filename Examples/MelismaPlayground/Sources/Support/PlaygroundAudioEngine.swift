import Accelerate
import AVFoundation
import Foundation
import MelismaBackground
import QuartzCore
import os

/// Four hops per centered Hann window. Keep bins near 22 Hz even on high-rate files.
private final class PlaygroundSpectrumAnalyzer {
    static func hop(for sampleRate: Double) -> Int {
        1 << min(12, max(7, Int(log2(sampleRate / 90).rounded())))
    }
    let hop: Int
    private let fftSize: Int
    private let log2n: vDSP_Length
    private let fftSetup: FFTSetup?
    private var window: [Float]
    private var real: [Float]
    private var imag: [Float]
    private var magnitudes: [Float]
    /// Ring buffer holding the newest `fftSize` mono samples.
    private var samples: [Float]
    private var writeIndex = 0
    private var windowed: [Float]

    private var bassBaseline: Float = 0

    // Adaptive slow-tracking noise floor / peak envelope per band so mastered loud tracks
    // and quiet acoustic tracks both show lively, rhythmic contrast.
    private var runningFloor: [Float] = [0.05, 0.05, 0.04, 0.03]
    private var runningPeak: [Float] = [0.25, 0.25, 0.20, 0.15]

    init(sampleRate: Double) {
        hop = Self.hop(for: sampleRate)
        fftSize = hop * 4
        log2n = vDSP_Length(fftSize.trailingZeroBitCount)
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
        // Measure bass dominance before per-band normalization. Otherwise even
        // faint vocal leakage eventually becomes a full-strength kick.
        var bassPower: Float = 0
        var lowerPower: Float = 0
        for b in 1...min(half - 1, max(1, Int(500 / binHz))) {
            let hz = Float(b) * binHz
            let weight = min(1, max(0, (115 - hz) / 35)) * min(1, hz / 32)
            lowerPower += magnitudes[b]
            bassPower += magnitudes[b] * weight
        }
        let dominance = bassPower / max(lowerPower, 1e-12)
        // Bass need not dominate a dense mix. Fade in above the leakage
        // floor, reaching full response at 25% of lower-band power.
        let confidence = sqrtf(min(1, max(0, (dominance - 0.06) / 0.19)))
        // Preserve headroom on bass-heavy tracks. Measure the onset against
        // recent linear amplitude, before log compression flattens the beat.
        let bassAmplitude = sqrtf(bassPower) / Float(fftSize)
        let rise = max(0, bassAmplitude - bassBaseline)
        let onset = min(1, rise / max(0.005, bassBaseline * 0.7))
        let alpha = 1 - expf(-Float(hop) / (sampleRate * 0.20))
        bassBaseline += alpha * (bassAmplitude - bassBaseline)
        let ranges: [(Float, Float)] = [(0, 115), (115, 550), (550, 2400), (2400, 12000)]
        var normalized = [Float](repeating: 0, count: 4)
        for (band, (loHz, hiHz)) in ranges.enumerated() {
            let avgMag: Float
            if band == 0 {
                avgMag = bassAmplitude * 0.4
            } else {
                let lo = max(1, Int(ceil(loHz / binHz)))
                let end = min(half, Int(ceil(hiHz / binHz)))
                guard lo < end else { continue }
                var sum: Float = 0
                for b in lo..<end { sum += sqrtf(magnitudes[b]) }
                avgMag = sum / Float(end - lo) / Float(fftSize)
            }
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
            bass: normalized[0] * confidence * (0.52 + 0.48 * onset),
            lowMid: normalized[1],
            midHigh: normalized[2],
            presence: normalized[3]
        )
    }

}

/// Local files are decoded independently, ahead of playback. Never wait for
/// the mixer's tap callback or do disk I/O on the audio or display thread.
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

    private var spectrumHop = 512
    private var spectrum: [BackdropAudioEnergy] = []
    private var analysisTask: Task<Void, Never>?

    func currentEnergy() -> BackdropAudioEnergy {
        guard isPlaying else { return .zero }
        let now = CACurrentMediaTime()
        if audioFile != nil {
            // Compensate only the visual attack, in wall-clock seconds.
            let time = sampledTime(at: now) + 0.020 * playbackRate
            let index = Int((time * fileSampleRate / Double(spectrumHop)).rounded())
            return spectrum.indices.contains(index) ? spectrum[index] : .zero
        }
        guard simulateBeat else { return .zero }
        let phase = now * 2.15 * .pi
        let kick = pow(max(0, sin(phase)), 4)
        return BackdropAudioEnergy(
            bass: Float(min(1, 0.25 + 0.70 * kick)),
            lowMid: Float(0.28 + 0.32 * (0.5 + 0.5 * sin(phase * 0.5 + 0.9))),
            midHigh: Float(0.22 + 0.30 * (0.5 + 0.5 * cos(phase * 0.75))),
            presence: Float(0.18 + 0.25 * (0.5 + 0.5 * sin(phase * 1.3)))
        )
    }

    private func analyzeFile(_ url: URL) {
        analysisTask?.cancel()
        spectrum.removeAll()
        spectrumHop = PlaygroundSpectrumAnalyzer.hop(for: fileSampleRate)
        let accessed = url.startAccessingSecurityScopedResource()
        analysisTask = Task.detached(priority: .utility) { [weak self] in
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                let file = try AVAudioFile(forReading: url)
                let analyzer = PlaygroundSpectrumAnalyzer(sampleRate: file.processingFormat.sampleRate)
                guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                    frameCapacity: AVAudioFrameCount(analyzer.hop)) else { return }

                var batch: [BackdropAudioEnergy] = []
                // After two hops the window is centered at sample zero. Pad
                // the final hop and flush the tail to preserve seek alignment.
                let count = Int(ceil(Double(file.length) / Double(analyzer.hop)))
                for i in 0...count {
                    guard !Task.isCancelled else { return }
                    if i < count { try file.read(into: buffer) }
                    else { buffer.frameLength = 0 }
                    let read = Int(buffer.frameLength)
                    if read < analyzer.hop, let data = buffer.floatChannelData {
                        buffer.frameLength = buffer.frameCapacity
                        for channel in 0..<Int(buffer.format.channelCount) {
                            data[channel].advanced(by: read).update(repeating: 0, count: analyzer.hop - read)
                        }
                    }
                    let frame = analyzer.analyze(buffer: buffer)
                    if i == 0 { continue }
                    batch.append(frame)
                    if batch.count == 64 {
                        await self?.appendSpectrum(batch)
                        batch.removeAll(keepingCapacity: true)
                    }
                }
                await self?.appendSpectrum(batch)
            } catch {
                Logger().error("Backdrop analysis failed: \(error.localizedDescription)")
            }
        }
    }

    private func appendSpectrum(_ batch: [BackdropAudioEnergy]) {
        guard !Task.isCancelled else { return }
        spectrum.append(contentsOf: batch)
    }

    deinit { analysisTask?.cancel() }

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()

    private var audioFile: AVAudioFile?
    private var fileSampleRate: Double = 44100
    private var fileFrameLength: AVAudioFramePosition = 0
    private var scheduledStartFrame: AVAudioFramePosition = 0
    private var engineConfigured = false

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
        analyzeFile(url)

        try configureEngineIfNeeded(format: file.processingFormat)
        seek(to: 0, notify: notify)
    }

    func clearAudio() {
        stopAudioNode()
        audioFile = nil
        loadedAudioName = nil
        analysisTask?.cancel()
        analysisTask = nil
        spectrum.removeAll()
        spectrumHop = PlaygroundSpectrumAnalyzer.hop(for: fileSampleRate)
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
            }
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
        // Avoid rendering a partially reconnected graph when channel counts change.
        if engine.isRunning { engine.stop() }
        engine.disconnectNodeOutput(playerNode)
        engine.disconnectNodeOutput(timePitch)
        engine.connect(playerNode, to: timePitch, format: format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: format)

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
        }
    }
}
