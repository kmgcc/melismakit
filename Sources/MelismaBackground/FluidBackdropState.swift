import Foundation

/// Pure-Swift, deterministic animation, 3-stage musical audio envelope, crossfade, and idle-power state machine.
internal struct FluidBackdropState: Equatable, Sendable {
    /// Rolling 4-sample window interval (~66.7ms) to reject single-buffer FFT spikes frame-rate-independently.
    static let audioSampleInterval: Double = 1.0 / 60.0
    /// Leaky peak-hold decay time constants (seconds) per musical band.
    /// Short enough that consecutive beats read as separate pulses.
    static let bassDecayTau: Double = 0.5
    static let lowMidDecayTau: Double = 0.9
    static let midHighDecayTau: Double = 2.5
    static let presenceDecayTau: Double = 0.9
    /// Fast decay while idle-paused so audio energy settles cleanly within ~1.2s.
    static let pauseAudioDecayTau: Double = 0.28
    /// Follower time constants (seconds). A short attack brings a hit to the screen within
    /// a couple of frames; the longer release keeps the fall silky instead of twitchy.
    static let audioAttackTau: Double = 0.022
    static let audioReleaseTau: Double = 0.12
    /// Motion velocity smoothing time constants (seconds) for smooth ~1.0s exhale/inhale on pause/resume.
    static let motionAccelerateTau: Double = 0.28
    static let motionDecelerateTau: Double = 0.45
    /// Threshold below which idle energy and velocity are considered settled.
    static let settleThreshold: Float = 0.001

    /// Accumulated simulation time (seconds), smoothly decelerating when paused.
    var simulationTime: Double = 0
    /// Current playback motion scale in `0...1` (`1.0` playing, `0.0` settled pause).
    var motionVelocity: Float = 1.0
    /// Stage 1 rolling average buffer (up to 4 samples) for spike rejection.
    private var recentAudio: [BackdropAudioEnergy] = [.zero, .zero, .zero, .zero]
    private var audioSampleAccumulator: Double = 0
    /// Stage 2 leaky peak-hold audio envelope.
    var heldAudio: BackdropAudioEnergy = .zero
    /// Stage 3 smooth follower before quintic shaping.
    var smoothedAudio: BackdropAudioEnergy = .zero
    /// Raw crossfade progress `0...1` (linear elapsed fraction).
    var crossfadeLinear: Double = 1.0
    /// Crossfade duration for the currently active transition.
    var activeCrossfadeDuration: Double = 0.8
    /// Whether playback is currently active.
    var isPlaying: Bool = true
    /// Active curated pinch-wave mesh variant (`0..<SilkFoldMeshGenerator.variantCount`).
    var activeMeshVariant: Int = 0
    /// Tracks breathing trough cycles so `activeMeshVariant` switches seamlessly at `morphProgress ≈ 0`.
    private var lastMorphCycleIndex: Int = 0
    /// Target unsmoothed audio energy provided by host.
    var targetAudio: BackdropAudioEnergy = .zero
    /// Indicates at least one frame needs rendering even if settled (e.g., config/size change).
    var needsVisualRefresh: Bool = true
    /// Tracks whether the final settled frame has already been rendered during idle pause.
    var hasRenderedSettledFrame: Bool = false

    init(isPlaying: Bool = true) {
        self.isPlaying = isPlaying
        self.motionVelocity = isPlaying ? 1.0 : 0.0
    }

    /// Ease-out cubic crossfade factor in `0...1`.
    var easedCrossfade: Float {
        let t = Float(min(max(crossfadeLinear, 0), 1))
        let u = 1.0 - t
        return 1.0 - u * u * u
    }

    /// Whether an artwork crossfade is currently in progress.
    var isCrossfading: Bool {
        crossfadeLinear < 1.0 - 1e-6
    }

    /// Full `[0.0, 1.0]` harmonic breathing cycle (~22s) between misty diffusion and sculpted focal silk crests.
    /// Starts at ~0.86 (`sin(0.8)`) so initial frames immediately present the sculpted wave.
    var morphProgress: Float {
        Float(0.5 * (sin(simulationTime * 0.285 + 0.8) + 1.0))
    }

    /// Pause relaxation factor in `0...1` (`0.0` active playback, `1.0` unfolded/softened idle pause).
    var pauseRelax: Float {
        min(max(1.0 - motionVelocity, 0), 1)
    }

    /// Final shaped audio energy with Ken Perlin quintic smootherstep applied so quiet passages stay
    /// completely serene while sustained hits bloom outward smoothly.
    var shapedAudio: BackdropAudioEnergy {
        BackdropAudioEnergy(
            bass: Self.quinticSmootherstep(smoothedAudio.bass),
            lowMid: Self.quinticSmootherstep(smoothedAudio.lowMid),
            midHigh: Self.quinticSmootherstep(smoothedAudio.midHigh),
            presence: Self.quinticSmootherstep(smoothedAudio.presence)
        )
    }

    /// Begins a new artwork transition.
    mutating func beginArtworkTransition(animated: Bool, duration: Double) {
        let safeDuration = duration.isFinite ? max(duration, 0) : 0
        if animated && safeDuration > 0.001 {
            crossfadeLinear = 0
            activeCrossfadeDuration = safeDuration
        } else {
            crossfadeLinear = 1
            activeCrossfadeDuration = 0
        }
        needsVisualRefresh = true
        hasRenderedSettledFrame = false
    }

    /// Marks state dirty so at least one frame renders (e.g., configuration or resize change).
    mutating func markNeedsRefresh() {
        needsVisualRefresh = true
        hasRenderedSettledFrame = false
    }

    /// Updates playback state, switches variant seamlessly if resuming from settled pause, and wakes rendering.
    mutating func setPlaying(_ playing: Bool) {
        guard isPlaying != playing else { return }
        if !isPlaying && playing && motionVelocity < 0.02 {
            randomizeMeshVariant()
        }
        isPlaying = playing
        needsVisualRefresh = true
        hasRenderedSettledFrame = false
    }

    /// Picks a random variant distinct from `activeMeshVariant` (zero-pop when called at `state A` / trough / pause).
    mutating func randomizeMeshVariant() {
        activeMeshVariant = Self.pickNextVariant(excluding: activeMeshVariant)
    }

    /// Updates target audio energy and wakes rendering if energy changes meaningfully.
    mutating func setTargetAudio(_ energy: BackdropAudioEnergy) {
        let sanitized = energy.sanitized
        guard sanitized != targetAudio else { return }
        targetAudio = sanitized
        if sanitized.peak >= Self.settleThreshold ||
            heldAudio.peak >= Self.settleThreshold ||
            smoothedAudio.peak >= Self.settleThreshold {
            needsVisualRefresh = true
            hasRenderedSettledFrame = false
        }
    }

    /// Advances simulation by `deltaTime` seconds (frame-rate independent).
    /// Returns `true` if the display loop should remain active after rendering this frame,
    /// or `false` if this frame is the final settled idle frame and the loop can pause.
    @discardableResult
    mutating func step(deltaTime rawDelta: Double, configuration: BackdropConfiguration) -> Bool {
        let dt = rawDelta.isFinite ? min(max(rawDelta, 0), 0.1) : 0

        // 1. Frame-rate-independent motion velocity smoothing (~1s pause exhale)
        let targetVelocity: Float = (isPlaying || !configuration.pauseWhenIdle) ? 1.0 : 0.0
        let velocityTau = targetVelocity > motionVelocity ? Self.motionAccelerateTau : Self.motionDecelerateTau
        motionVelocity = Self.smoothStep(current: motionVelocity, target: targetVelocity, dt: dt, tau: velocityTau)
        if abs(motionVelocity - targetVelocity) < Self.settleThreshold {
            motionVelocity = targetVelocity
        }

        // 2. Advance simulation time & seamlessly cycle mesh variant at every breathing trough (morphProgress == 0)
        let safeFlowSpeed = configuration.flowSpeed.isFinite ? max(configuration.flowSpeed, 0) : 1.0
        simulationTime += dt * Double(motionVelocity) * Double(safeFlowSpeed)
        let cycleIndex = Self.morphCycleIndex(at: simulationTime)
        if cycleIndex != lastMorphCycleIndex {
            lastMorphCycleIndex = cycleIndex
            randomizeMeshVariant()
        }

        // 3. 3-stage musical audio envelope (4-sample rolling avg -> leaky peak-hold -> 0.085s follower)
        let audioActive = isPlaying || !configuration.pauseWhenIdle
        let effectiveTargetAudio = audioActive ? targetAudio : .zero

        // Stage 1: Frame-rate-independent 4-sample rolling average (~66.7ms window)
        audioSampleAccumulator += dt
        while audioSampleAccumulator + 1e-9 >= Self.audioSampleInterval {
            audioSampleAccumulator -= Self.audioSampleInterval
            recentAudio.removeFirst()
            recentAudio.append(effectiveTargetAudio)
        }
        let avg = averagedRecentAudio()

        // Stage 2: Slow leaky peak-hold envelope (or faster decay while idle-paused)
        if audioActive {
            heldAudio = BackdropAudioEnergy(
                bass: Self.leakyPeakHold(current: heldAudio.bass, input: avg.bass, dt: dt, decayTau: Self.bassDecayTau),
                lowMid: Self.leakyPeakHold(current: heldAudio.lowMid, input: avg.lowMid, dt: dt, decayTau: Self.lowMidDecayTau),
                midHigh: Self.leakyPeakHold(current: heldAudio.midHigh, input: avg.midHigh, dt: dt, decayTau: Self.midHighDecayTau),
                presence: Self.leakyPeakHold(current: heldAudio.presence, input: avg.presence, dt: dt, decayTau: Self.presenceDecayTau)
            )
        } else {
            heldAudio = BackdropAudioEnergy(
                bass: Self.smoothStep(current: heldAudio.bass, target: avg.bass, dt: dt, tau: Self.pauseAudioDecayTau),
                lowMid: Self.smoothStep(current: heldAudio.lowMid, target: avg.lowMid, dt: dt, tau: Self.pauseAudioDecayTau),
                midHigh: Self.smoothStep(current: heldAudio.midHigh, target: avg.midHigh, dt: dt, tau: Self.pauseAudioDecayTau),
                presence: Self.smoothStep(current: heldAudio.presence, target: avg.presence, dt: dt, tau: Self.pauseAudioDecayTau)
            )
            if avg == .zero && heldAudio.peak < Self.settleThreshold {
                heldAudio = .zero
            }
        }

        // Stage 3: Asymmetric follower tracking held peak (fast attack, slow release)
        smoothedAudio = BackdropAudioEnergy(
            bass: Self.follow(current: smoothedAudio.bass, target: heldAudio.bass, dt: dt),
            lowMid: Self.follow(current: smoothedAudio.lowMid, target: heldAudio.lowMid, dt: dt),
            midHigh: Self.follow(current: smoothedAudio.midHigh, target: heldAudio.midHigh, dt: dt),
            presence: Self.follow(current: smoothedAudio.presence, target: heldAudio.presence, dt: dt)
        )
        if heldAudio == .zero && smoothedAudio.peak < Self.settleThreshold {
            smoothedAudio = .zero
        }

        // 4. Advance artwork crossfade
        if isCrossfading {
            if activeCrossfadeDuration > 0.001 {
                crossfadeLinear = min(1.0, crossfadeLinear + dt / activeCrossfadeDuration)
            } else {
                crossfadeLinear = 1.0
            }
        }

        needsVisualRefresh = false

        let settled = isIdleSettled(configuration: configuration)
        if settled {
            hasRenderedSettledFrame = true
            return false
        } else {
            hasRenderedSettledFrame = false
            return true
        }
    }

    /// True when playback is paused (`pauseWhenIdle == true`), crossfade has finished,
    /// held and smoothed audio energies have decayed below `0.001`, and motion velocity has settled to zero.
    func isIdleSettled(configuration: BackdropConfiguration) -> Bool {
        guard !isPlaying && configuration.pauseWhenIdle else { return false }
        guard !isCrossfading else { return false }
        guard heldAudio.peak < Self.settleThreshold else { return false }
        guard smoothedAudio.peak < Self.settleThreshold else { return false }
        guard motionVelocity < Self.settleThreshold else { return false }
        return true
    }

    /// True if the render loop should stay unpaused right now.
    func shouldKeepRendering(configuration: BackdropConfiguration) -> Bool {
        if needsVisualRefresh { return true }
        if !isIdleSettled(configuration: configuration) { return true }
        return !hasRenderedSettledFrame
    }

    // MARK: - Envelope & Shaping Math

    private static func morphCycleIndex(at time: Double) -> Int {
        let phase = time * 0.285 + 0.8
        return Int(floor((phase + .pi * 0.5) / (2.0 * .pi)))
    }

    internal static func pickNextVariant(excluding current: Int) -> Int {
        let count = SilkFoldMeshGenerator.variantCount
        guard count > 1 else { return 0 }
        let choice = Int.random(in: 0..<(count - 1))
        return choice >= current ? choice + 1 : choice
    }

    private func averagedRecentAudio() -> BackdropAudioEnergy {
        let invCount: Float = 0.25
        var b: Float = 0, lm: Float = 0, mh: Float = 0, p: Float = 0
        for s in recentAudio {
            b += s.bass
            lm += s.lowMid
            mh += s.midHigh
            p += s.presence
        }
        return BackdropAudioEnergy(bass: b * invCount, lowMid: lm * invCount, midHigh: mh * invCount, presence: p * invCount)
    }

    internal static func leakyPeakHold(current: Float, input: Float, dt: Double, decayTau: Double) -> Float {
        guard dt > 0 else { return max(current, input) }
        let decayed = current * Float(exp(-dt / max(decayTau, 1e-6)))
        return max(decayed, input)
    }

    internal static func quinticSmootherstep(_ x: Float) -> Float {
        let t = min(max(x, 0), 1)
        return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
    }

    internal static func smoothStep(current: Float, target: Float, dt: Double, tau: Double) -> Float {
        guard dt > 0 else { return current }
        guard tau > 1e-6 else { return target }
        let alpha = Float(1.0 - exp(-dt / tau))
        return current + (target - current) * alpha
    }

    private static func follow(current: Float, target: Float, dt: Double) -> Float {
        smoothStep(current: current, target: target, dt: dt, tau: target > current ? audioAttackTau : audioReleaseTau)
    }
}
