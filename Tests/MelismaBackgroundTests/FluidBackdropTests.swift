import CoreGraphics
import Foundation
import Metal
import MetalPerformanceShaders
import simd
import XCTest
@testable import MelismaBackground

final class FluidBackdropTests: XCTestCase {

    func testBassDrivenMotion() {
        var response = BackdropConfiguration.standard.audioResponse
        let voice = BackdropAudioEnergy(lowMid: 1, midHigh: 1, presence: 1)
        XCTAssertEqual(response.zoomFraction(for: voice), 0)
        XCTAssertEqual(response.gatedBass(0.08), 0)
        XCTAssertEqual(response.gatedBass(1), 1, accuracy: 0.0001)
        XCTAssertEqual(response.zoomFraction(for: .init(bass: 1)), 0.17, accuracy: 0.0001)
        response.lowMidMix = 0.5
        XCTAssertEqual(response.zoomFraction(for: voice), 0.085, accuracy: 0.0001)
        response.decay = .nan
        response.threshold = .infinity
        XCTAssertTrue(response.decaySeconds.isFinite)
        XCTAssertTrue(response.gatedBass(0.5).isFinite)
    }

    // MARK: - 1. ABI Layout & Silk-Fold Mesh Geometry Tests

    func testUniformAndVertexABILayout() {
        // SilkMeshVertex: 2 x SIMD4<Float> = 32 bytes
        XCTAssertEqual(MemoryLayout<SilkMeshVertex>.stride, 32)
        XCTAssertEqual(MemoryLayout<SilkMeshVertex>.alignment, 16)
        XCTAssertEqual(MemoryLayout<SilkMeshVertex>.stride % 16, 0)
        XCTAssertEqual(MemoryLayout<SilkMeshVertex>.offset(of: \.foldAAndUV), 0)
        XCTAssertEqual(MemoryLayout<SilkMeshVertex>.offset(of: \.foldBAndPad), 16)

        // ArtworkBlendUniforms: 1 x SIMD4<Float> = 16 bytes
        XCTAssertEqual(MemoryLayout<ArtworkBlendUniforms>.stride, 16)
        XCTAssertEqual(MemoryLayout<ArtworkBlendUniforms>.alignment, 16)
        XCTAssertEqual(MemoryLayout<ArtworkBlendUniforms>.stride % 16, 0)
        XCTAssertEqual(MemoryLayout<ArtworkBlendUniforms>.offset(of: \.params), 0)

        // OrbitPassUniforms: 3 x SIMD4<Float> = 48 bytes
        XCTAssertEqual(MemoryLayout<OrbitPassUniforms>.stride, 48)
        XCTAssertEqual(MemoryLayout<OrbitPassUniforms>.alignment, 16)
        XCTAssertEqual(MemoryLayout<OrbitPassUniforms>.stride % 16, 0)
        XCTAssertEqual(MemoryLayout<OrbitPassUniforms>.offset(of: \.timingAndAspect), 0)
        XCTAssertEqual(MemoryLayout<OrbitPassUniforms>.offset(of: \.grading), 16)
        XCTAssertEqual(MemoryLayout<OrbitPassUniforms>.offset(of: \.audioEnergy), 32)

        // GaussianBlurUniforms: 1 x SIMD4<Float> = 16 bytes
        XCTAssertEqual(MemoryLayout<GaussianBlurUniforms>.stride, 16)
        XCTAssertEqual(MemoryLayout<GaussianBlurUniforms>.alignment, 16)
        XCTAssertEqual(MemoryLayout<GaussianBlurUniforms>.offset(of: \.params), 0)

        // SilkMeshUniforms: 2 x SIMD4<Float> = 32 bytes
        XCTAssertEqual(MemoryLayout<SilkMeshUniforms>.stride, 32)
        XCTAssertEqual(MemoryLayout<SilkMeshUniforms>.alignment, 16)
        XCTAssertEqual(MemoryLayout<SilkMeshUniforms>.stride % 16, 0)
        XCTAssertEqual(MemoryLayout<SilkMeshUniforms>.offset(of: \.params), 0)
        XCTAssertEqual(MemoryLayout<SilkMeshUniforms>.offset(of: \.tone), 16)
    }

    func testOverscannedMonotonicPinchWaveMeshGeometryAcrossAllVariants() {
        let divisions = SilkFoldMeshGenerator.gridDivisions
        XCTAssertEqual(divisions, 64)
        XCTAssertEqual(SilkFoldMeshGenerator.variantCount, 6)
        let strideCols = divisions + 1

        for variant in 0..<SilkFoldMeshGenerator.variantCount {
            let mesh = SilkFoldMeshGenerator.buildMesh(variant: variant)
            XCTAssertEqual(mesh.vertices.count, strideCols * strideCols)
            XCTAssertEqual(mesh.indices.count, divisions * divisions * 6)

            // Every perimeter vertex must remain strictly outside [-1, 1] NDC (<= -1.04 / >= 1.04)
            for row in 0...divisions {
                for col in 0...divisions {
                    let v = mesh.vertices[row * strideCols + col]
                    for ndc in [SIMD2<Float>(v.foldAAndUV.x, v.foldAAndUV.y), SIMD2<Float>(v.foldBAndPad.x, v.foldBAndPad.y)] {
                        if col == 0 { XCTAssertLessThanOrEqual(ndc.x, -1.039) }
                        if col == divisions { XCTAssertGreaterThanOrEqual(ndc.x, 1.039) }
                        if row == 0 { XCTAssertGreaterThanOrEqual(ndc.y, 1.039) }
                        if row == divisions { XCTAssertLessThanOrEqual(ndc.y, -1.039) }
                    }
                }
            }

            // Strictly diffeomorphic (positive signed area on EVERY triangle — ZERO self-intersections) across [0, 0.25, 0.50, 0.85, 1.0]
            for morph in [Float(0.0), Float(0.25), Float(0.50), Float(0.85), Float(1.0)] {
                var positiveTriangles = 0
                var minArea: Float = .greatestFiniteMagnitude
                var maxArea: Float = 0

                for i in stride(from: 0, to: mesh.indices.count, by: 3) {
                    let v0 = mesh.vertices[Int(mesh.indices[i])]
                    let v1 = mesh.vertices[Int(mesh.indices[i + 1])]
                    let v2 = mesh.vertices[Int(mesh.indices[i + 2])]

                    let p0 = simd_mix(SIMD2(v0.foldAAndUV.x, v0.foldAAndUV.y), SIMD2(v0.foldBAndPad.x, v0.foldBAndPad.y), SIMD2(repeating: morph))
                    let p1 = simd_mix(SIMD2(v1.foldAAndUV.x, v1.foldAAndUV.y), SIMD2(v1.foldBAndPad.x, v1.foldBAndPad.y), SIMD2(repeating: morph))
                    let p2 = simd_mix(SIMD2(v2.foldAAndUV.x, v2.foldAAndUV.y), SIMD2(v2.foldBAndPad.x, v2.foldBAndPad.y), SIMD2(repeating: morph))

                    let signedArea = (p1.x - p0.x) * (p2.y - p0.y) - (p1.y - p0.y) * (p2.x - p0.x)
                    XCTAssertGreaterThan(signedArea, 1e-6, "Variant \(variant) morph \(morph) must never invert or self-intersect")
                    positiveTriangles += 1
                    minArea = min(minArea, signedArea)
                    maxArea = max(maxArea, signedArea)
                }

                XCTAssertEqual(positiveTriangles, divisions * divisions * 2)
                if morph >= 0.99 {
                    let areaRatio = minArea / max(maxArea, 1e-7)
                    XCTAssertLessThan(areaRatio, 0.08, "Variant \(variant) focal crest should create crisp 虚实结合 contrast (ratio=\(areaRatio))")
                }
            }

            // Verify the tight focal crest has strong geometric curvature (true mod-pi circular arc span >= 24°)
            var crestAngles: [Float] = []
            let cols = divisions
            let stateBSpanNDC = 2.0 * (SilkFoldMeshGenerator.overscanMaxB - SilkFoldMeshGenerator.overscanMinB)
            let baseStepNDC = stateBSpanNDC / Float(divisions)
            let baseCellArea = (2.0 * baseStepNDC) * (2.0 * baseStepNDC)
            for row in 1..<divisions {
                for col in 1..<cols {
                    let idx0 = row * strideCols + col
                    let vL = mesh.vertices[idx0 - 1].foldBAndPad
                    let vR = mesh.vertices[idx0 + 1].foldBAndPad
                    let vU = mesh.vertices[idx0 - strideCols].foldBAndPad
                    let vD = mesh.vertices[idx0 + strideCols].foldBAndPad

                    let dU = SIMD2<Float>(vR.x - vL.x, vR.y - vL.y)
                    let dV = SIMD2<Float>(vD.x - vU.x, vD.y - vU.y)
                    let jacobian = abs(dU.x * dV.y - dU.y * dV.x)
                    if jacobian < baseCellArea * 0.22 {
                        // Major axis (stretching tangent along the crest) is the longer of dU, dV
                        let tangent = simd_length(dU) >= simd_length(dV) ? dU : dV
                        var angle = atan2(tangent.y, tangent.x)
                        while angle < 0 { angle += .pi }
                        while angle >= .pi { angle -= .pi }
                        crestAngles.append(angle)
                    }
                }
            }
            XCTAssertGreaterThan(crestAngles.count, 10, "Variant \(variant) should contain a clear focal crest locus")
            let sortedAngles = crestAngles.sorted()
            if let firstAngle = sortedAngles.first, let lastAngle = sortedAngles.last {
                var maxGap: Float = (firstAngle + .pi) - lastAngle
                for idx in 1..<sortedAngles.count {
                    maxGap = max(maxGap, sortedAngles[idx] - sortedAngles[idx - 1])
                }
                let angularSpanDeg = (.pi - maxGap) * 180.0 / .pi
                XCTAssertGreaterThan(angularSpanDeg, 24.0, "Variant \(variant) focal crest must sweep boldly rather than run straight (span=\(angularSpanDeg)°)")
            }
        }
    }

    // MARK: - 2. State Machine, Smoothing & Configuration Tests

    func testFrameRateIndependentAttackAndReleaseSmoothing() {
        let totalTime = 0.5
        let config = BackdropConfiguration.standard

        // Attack from 0 -> 1
        var state60 = FluidBackdropState(isPlaying: true)
        var state120 = FluidBackdropState(isPlaying: true)
        let loud = BackdropAudioEnergy(bass: 1.0, lowMid: 0.8, midHigh: 0.6, presence: 0.5)
        state60.setTargetAudio(loud)
        state120.setTargetAudio(loud)

        for _ in 0..<30 {
            state60.step(deltaTime: totalTime / 30.0, configuration: config)
        }
        for _ in 0..<60 {
            state120.step(deltaTime: totalTime / 60.0, configuration: config)
        }

        XCTAssertEqual(state60.smoothedAudio.bass, state120.smoothedAudio.bass, accuracy: 2e-3)
        XCTAssertEqual(state60.smoothedAudio.lowMid, state120.smoothedAudio.lowMid, accuracy: 2e-3)
        XCTAssertEqual(state60.smoothedAudio.midHigh, state120.smoothedAudio.midHigh, accuracy: 2e-3)
        XCTAssertEqual(state60.smoothedAudio.presence, state120.smoothedAudio.presence, accuracy: 2e-3)

        // Release from loud -> 0 over 0.5s
        state60.setTargetAudio(.zero)
        state120.setTargetAudio(.zero)

        for _ in 0..<30 {
            state60.step(deltaTime: totalTime / 30.0, configuration: config)
        }
        for _ in 0..<60 {
            state120.step(deltaTime: totalTime / 60.0, configuration: config)
        }

        XCTAssertEqual(state60.smoothedAudio.bass, state120.smoothedAudio.bass, accuracy: 0.015)
        XCTAssertEqual(state60.smoothedAudio.lowMid, state120.smoothedAudio.lowMid, accuracy: 0.015)
        XCTAssertGreaterThan(state60.smoothedAudio.bass, 0.30)
        XCTAssertLessThan(state60.smoothedAudio.bass, 0.70)
        XCTAssertGreaterThan(state60.heldAudio.midHigh, state60.heldAudio.bass, "midHigh phrase envelope (2.5s) should decay much slower than bass (0.4s)")
    }

    func testModerateBassHitProducesVisibleZoomWithoutLowMids() {
        let config = BackdropConfiguration.standard
        var state = FluidBackdropState()
        state.setTargetAudio(.init(bass: 0.6))
        for _ in 0..<4 { state.step(deltaTime: 1 / 60, configuration: config) }
        let zoom = config.audioReactivity * config.audioResponse.zoomFraction(for: state.shapedAudio)
        XCTAssertGreaterThan(zoom, 0.05)
        XCTAssertLessThan(zoom, 0.10)
    }

    func testHitRespondsWithinOneFrameAndBuildsWithin33ms() {
        for fps in [30, 60, 120] {
            var state = FluidBackdropState(isPlaying: true)
            state.setTargetAudio(BackdropAudioEnergy(bass: 0.9))
            for frame in 1...(fps / 30) {
                state.step(deltaTime: 1 / Double(fps), configuration: .standard)
                if frame == 1 { XCTAssertGreaterThan(state.shapedAudio.bass, 0.025) }
                if frame == fps / 60 { XCTAssertGreaterThan(state.shapedAudio.bass, 0.20) }
            }
            XCTAssertGreaterThan(state.shapedAudio.bass, 0.65)
        }
    }

    func testThreeStageAudioEnvelopeRejectsSpikesAndShapesWithQuinticSmootherstep() {
        let config = BackdropConfiguration.standard

        // 1. Single-frame spike at 60Hz (1 frame of 1.0, then 0.0) should be strongly damped by the input filter
        var spikeState = FluidBackdropState(isPlaying: true)
        spikeState.setTargetAudio(BackdropAudioEnergy(bass: 1.0, lowMid: 1.0, midHigh: 1.0, presence: 1.0))
        spikeState.step(deltaTime: 1.0 / 60.0, configuration: config)
        spikeState.setTargetAudio(.zero)
        for _ in 0..<10 {
            spikeState.step(deltaTime: 1.0 / 60.0, configuration: config)
        }
        XCTAssertLessThan(spikeState.shapedAudio.bass, 0.35, "Single-frame spike must not cause jarring jump")

        // 2. Quiet sustained passage (0.20) stays serene via quintic smootherstep (< 0.08)
        var quietState = FluidBackdropState(isPlaying: true)
        quietState.setTargetAudio(BackdropAudioEnergy(bass: 0.20, lowMid: 0.20, midHigh: 0.20, presence: 0.20))
        for _ in 0..<60 {
            quietState.step(deltaTime: 1.0 / 60.0, configuration: config)
        }
        XCTAssertLessThan(quietState.shapedAudio.bass, 0.08)

        // 3. Strong sustained hit (0.85) blooms smoothly (> 0.85)
        var loudState = FluidBackdropState(isPlaying: true)
        loudState.setTargetAudio(BackdropAudioEnergy(bass: 0.85, lowMid: 0.85, midHigh: 0.85, presence: 0.85))
        for _ in 0..<60 {
            loudState.step(deltaTime: 1.0 / 60.0, configuration: config)
        }
        XCTAssertGreaterThan(loudState.shapedAudio.bass, 0.85)
    }

    func testIdlePauseSettlesAndWakesOnChanges() {
        var config = BackdropConfiguration.standard
        config.pauseWhenIdle = true

        var state = FluidBackdropState(isPlaying: true)
        state.setTargetAudio(BackdropAudioEnergy(bass: 0.9, lowMid: 0.7, midHigh: 0.6, presence: 0.4))
        for _ in 0..<20 {
            XCTAssertTrue(state.step(deltaTime: 1.0 / 60.0, configuration: config))
        }
        XCTAssertGreaterThan(state.smoothedAudio.bass, 0.5)

        // Pause playback; state should decelerate and settle cleanly
        state.setPlaying(false)
        var keepRunning = true
        var frames = 0
        while keepRunning && frames < 600 {
            keepRunning = state.step(deltaTime: 1.0 / 60.0, configuration: config)
            frames += 1
        }

        XCTAssertFalse(keepRunning, "Idle backdrop should settle and signal pause")
        XCTAssertTrue(state.isIdleSettled(configuration: config))
        XCTAssertFalse(state.shouldKeepRendering(configuration: config))
        XCTAssertEqual(state.heldAudio, .zero)
        XCTAssertEqual(state.smoothedAudio, .zero)
        XCTAssertEqual(state.motionVelocity, 0)
        XCTAssertEqual(state.pauseRelax, 1.0, accuracy: 1e-5)

        // Wake on artwork change
        state.beginArtworkTransition(animated: true, duration: 0.8)
        XCTAssertTrue(state.shouldKeepRendering(configuration: config))
        XCTAssertTrue(state.isCrossfading)

        // Crossfade finishes and settles again while still paused
        var crossfadeFrames = 0
        keepRunning = true
        while keepRunning && crossfadeFrames < 120 {
            keepRunning = state.step(deltaTime: 1.0 / 60.0, configuration: config)
            crossfadeFrames += 1
        }
        XCTAssertFalse(keepRunning)
        XCTAssertFalse(state.isCrossfading)
        XCTAssertEqual(state.easedCrossfade, 1.0, accuracy: 1e-5)

        // Wake on config refresh
        state.markNeedsRefresh()
        XCTAssertTrue(state.shouldKeepRendering(configuration: config))
        XCTAssertFalse(state.step(deltaTime: 1.0 / 60.0, configuration: config))

        // Wake on play
        state.setPlaying(true)
        XCTAssertTrue(state.shouldKeepRendering(configuration: config))
        XCTAssertTrue(state.step(deltaTime: 1.0 / 60.0, configuration: config))
    }

    func testVariantCyclingAtTroughAndResumeFromSettledPause() {
        let config = BackdropConfiguration.standard
        var state = FluidBackdropState(isPlaying: true)
        XCTAssertEqual(state.activeMeshVariant, 0)

        // Advance past the first breathing trough (phase crosses 3pi/2 around t ≈ 13.73s)
        var switchedAtFirstTrough = false
        var previousVariant = state.activeMeshVariant
        for _ in 0..<180 {
            state.step(deltaTime: 0.1, configuration: config)
            if state.activeMeshVariant != previousVariant {
                switchedAtFirstTrough = true
                XCTAssertNotEqual(state.activeMeshVariant, previousVariant)
                previousVariant = state.activeMeshVariant
                break
            }
        }
        XCTAssertTrue(switchedAtFirstTrough, "Variant must switch seamlessly when crossing the breathing trough (morphProgress == 0)")

        // Pause playback and let motion settle below 0.02
        state.setPlaying(false)
        for _ in 0..<240 {
            if !state.step(deltaTime: 0.05, configuration: config) {
                break
            }
        }
        XCTAssertLessThan(state.motionVelocity, 0.02)
        let variantAtPause = state.activeMeshVariant

        // Resuming from settled pause should switch to a fresh distinct variant
        state.setPlaying(true)
        XCTAssertNotEqual(state.activeMeshVariant, variantAtPause)
        XCTAssertGreaterThanOrEqual(state.activeMeshVariant, 0)
        XCTAssertLessThan(state.activeMeshVariant, SilkFoldMeshGenerator.variantCount)
    }

    func testCrossfadeProgressionEaseOutCubic() {
        let config = BackdropConfiguration.standard
        var state = FluidBackdropState(isPlaying: true)
        state.beginArtworkTransition(animated: true, duration: 0.8)

        XCTAssertEqual(state.easedCrossfade, 0.0, accuracy: 1e-5)
        XCTAssertTrue(state.isCrossfading)

        // Advance halfway (0.4s in 0.05s steps so dt clamp 0.1s never clips)
        for _ in 0..<8 {
            state.step(deltaTime: 0.05, configuration: config)
        }
        XCTAssertEqual(state.crossfadeLinear, 0.5, accuracy: 1e-4)
        XCTAssertEqual(state.easedCrossfade, 0.875, accuracy: 1e-4)

        // Advance past duration
        for _ in 0..<8 {
            state.step(deltaTime: 0.05, configuration: config)
        }
        XCTAssertEqual(state.crossfadeLinear, 1.0, accuracy: 1e-5)
        XCTAssertEqual(state.easedCrossfade, 1.0, accuracy: 1e-5)
        XCTAssertFalse(state.isCrossfading)
    }

    func testConfigurationDefaultsClampingAndEnergySanitization() {
        let standard = BackdropConfiguration.standard
        XCTAssertEqual(standard, BackdropConfiguration())
        XCTAssertEqual(standard.saturation, 1.80, accuracy: 1e-5)
        XCTAssertEqual(standard.dimAmount, 0.30, accuracy: 1e-5)
        XCTAssertEqual(standard.shadowLift, 0.08, accuracy: 1e-5)
        XCTAssertEqual(standard.brightness, 1.0, accuracy: 1e-5)
        XCTAssertEqual(standard.blurScale, 0.75, accuracy: 1e-5)
        XCTAssertEqual(standard.foldIntensity, 1.0, accuracy: 1e-5)
        XCTAssertEqual(standard.flowSpeed, 1.0, accuracy: 1e-5)
        XCTAssertEqual(standard.audioReactivity, 0.85, accuracy: 1e-5)
        XCTAssertEqual(standard.crossfadeDuration, 0.8, accuracy: 1e-6)
        XCTAssertEqual(standard.preferredFramesPerSecond, 60)
        XCTAssertTrue(standard.pauseWhenIdle)
        XCTAssertEqual(standard.ditherStrength, 1.0, accuracy: 1e-5)

        // Verify morphProgress starts near ~0.86 and breathes across the full [0.0, 1.0] cycle
        var state = FluidBackdropState(isPlaying: true)
        XCTAssertEqual(state.morphProgress, 0.859, accuracy: 0.01)
        var minMorph: Float = 1.0
        var maxMorph: Float = 0.0
        for _ in 0..<260 {
            state.step(deltaTime: 0.09, configuration: standard)
            let m = state.morphProgress
            XCTAssertGreaterThanOrEqual(m, -0.001)
            XCTAssertLessThanOrEqual(m, 1.001)
            minMorph = min(minMorph, m)
            maxMorph = max(maxMorph, m)
        }
        XCTAssertLessThan(minMorph, 0.02)
        XCTAssertGreaterThan(maxMorph, 0.98)

        var config = BackdropConfiguration(preferredFramesPerSecond: 240)
        XCTAssertEqual(config.preferredFramesPerSecond, 120)
        config.preferredFramesPerSecond = 0
        XCTAssertEqual(config.preferredFramesPerSecond, 1)

        let scalar = BackdropAudioEnergy(level: 0.8)
        XCTAssertEqual(scalar.bass, 0.8, accuracy: 1e-5)
        XCTAssertLessThan(scalar.presence, scalar.bass)

        let bad = BackdropAudioEnergy(bass: .nan, lowMid: -2, midHigh: 5, presence: .infinity).sanitized
        XCTAssertEqual(bad.bass, 0)
        XCTAssertEqual(bad.lowMid, 0)
        XCTAssertEqual(bad.midHigh, 1)
        XCTAssertEqual(bad.presence, 0)
    }

    // MARK: - 3. Real GPU Shader Compilation & Offscreen Render Tests

    func testSharedPassCrossfadeAndConcurrentInputs() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Metal device required") }
        let pass = try BackdropRenderPass(device: device)
        pass.frameStride = 1
        let red = try XCTUnwrap(makeSolidImage(r: 250, g: 12, b: 18, size: 32))
        let blue = try XCTUnwrap(makeSolidImage(r: 15, g: 32, b: 250, size: 32))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: 128, height: 128, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let target = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let queue = try XCTUnwrap(device.makeCommandQueue())
        func render(_ time: Double) throws -> Float {
            let buffer = try XCTUnwrap(queue.makeCommandBuffer())
            XCTAssertTrue(pass.encode(into: target, commandBuffer: buffer, hostTime: time))
            buffer.commit()
            buffer.waitUntilCompleted()
            XCTAssertEqual(buffer.status, .completed)
            var pixel = SIMD4<UInt16>.zero
            target.getBytes(&pixel, bytesPerRow: 8, from: MTLRegionMake2D(64, 64, 1, 1), mipmapLevel: 0)
            return Float(Float16(bitPattern: pixel.x)) - Float(Float16(bitPattern: pixel.z))
        }
        pass.artwork = red
        let initial = try render(0)
        pass.artwork = blue
        XCTAssertEqual(try render(0), initial, accuracy: 0.01)
        for i in 1...10 { _ = try render(Double(i) / 10) }
        XCTAssertLessThan(try render(1.1), initial - 0.05)
        let group = DispatchGroup()
        DispatchQueue.global().async(group: group) {
            for i in 0..<500 {
                pass.isPlaying = i.isMultiple(of: 2)
                pass.artwork = i.isMultiple(of: 3) ? red : blue
                pass.frameStride = i % 4
                if i.isMultiple(of: 50) { pass.releaseResources() }
            }
        }
        for i in 0..<8 { _ = try render(2 + Double(i) / 60) }
        group.wait()
        XCTAssertGreaterThanOrEqual(pass.frameStride, 1)
    }

    func testShaderLibraryLoadsAndPipelinesCompile() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let library = try FluidBackdropShaderLibrary.shared.library(for: device)
        for name in [
            "fullscreen_vertex",
            "artwork_blend_fragment",
            "orbit_vertex",
            "orbit_fragment",
            "silk_mesh_vertex",
            "silk_mesh_fragment"
        ] {
            XCTAssertNotNil(library.makeFunction(name: name), "Missing Metal function '\(name)'")
        }

        _ = try FluidBackdropRenderer(device: device)
    }

    func testOffscreenRenderFourQuadrantArtworkProducesLuminousColorVariance() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let renderer = try FluidBackdropRenderer(device: device)
        let fourQuad = try XCTUnwrap(makeFourQuadrantImage(size: 256))
        renderer.updateArtwork(fourQuad, animated: false)

        let output = try XCTUnwrap(
            renderer.renderOffscreen(
                size: CGSize(width: 320, height: 240),
                time: 4.5,
                crossfadeProgress: 1.0,
                audioEnergy: .zero,
                configuration: .standard
            )
        )

        let rgba = readRGBA8(from: output)
        XCTAssertEqual(rgba.count, 320 * 240 * 4)

        var sumR: Double = 0, sumG: Double = 0, sumB: Double = 0
        var sumSqR: Double = 0, sumSqG: Double = 0, sumSqB: Double = 0
        var sumChroma: Double = 0
        let count = Double(320 * 240)

        for i in stride(from: 0, to: rgba.count, by: 4) {
            let r = Double(rgba[i]) / 255.0
            let g = Double(rgba[i + 1]) / 255.0
            let b = Double(rgba[i + 2]) / 255.0
            XCTAssertEqual(rgba[i + 3], 255)
            XCTAssertTrue(r.isFinite && g.isFinite && b.isFinite)
            sumR += r; sumG += g; sumB += b
            sumSqR += r * r; sumSqG += g * g; sumSqB += b * b
            sumChroma += max(r, max(g, b)) - min(r, min(g, b))
        }

        let meanR = sumR / count
        let meanG = sumG / count
        let meanB = sumB / count
        let meanLuma = 0.2126 * meanR + 0.7152 * meanG + 0.0722 * meanB
        let meanChroma = sumChroma / count
        let varR = max(0, sumSqR / count - meanR * meanR)
        let varG = max(0, sumSqG / count - meanG * meanG)
        let varB = max(0, sumSqB / count - meanB * meanB)
        let totalVariance = varR + varG + varB

        XCTAssertGreaterThan(meanLuma, 0.20, "Backdrop must stay luminous rather than dark mud (luma=\(meanLuma))")
        XCTAssertLessThan(meanLuma, 0.70)
        XCTAssertGreaterThan(meanChroma, 0.12, "High-saturation grading should produce rich chromatic clouds")
        XCTAssertGreaterThan(totalVariance, 0.0025, "Four-quadrant cover must produce broad chromatic variance")

        // Verify float32 output contains zero NaN/Inf under strong audio
        let floatOutput = try XCTUnwrap(
            renderer.renderOffscreen(
                size: CGSize(width: 96, height: 96),
                time: 4.5,
                crossfadeProgress: 1.0,
                audioEnergy: BackdropAudioEnergy(bass: 0.9, lowMid: 0.7, midHigh: 0.6, presence: 0.5),
                configuration: .standard,
                pixelFormat: .rgba32Float
            )
        )
        for value in readRGBA32Float(from: floatOutput) {
            XCTAssertTrue(value.isFinite, "Rendered pixel contained NaN or Inf")
        }
    }

    func testWideGaussianBlurObliteratesHighFrequencyCheckerboardDetails() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let renderer = try FluidBackdropRenderer(device: device)
        let checker = try XCTUnwrap(makeCheckerboardImage(size: 256, cellSize: 16))
        renderer.updateArtwork(checker, animated: false)

        // Render with foldIntensity = 0 so we directly measure Pass 1 wide Gaussian blur smoothness
        var config = BackdropConfiguration.standard
        config.foldIntensity = 0.0
        config.ditherStrength = 0.0

        let output = try XCTUnwrap(
            renderer.renderOffscreen(
                size: CGSize(width: 640, height: 480),
                time: 0.0,
                crossfadeProgress: 1.0,
                audioEnergy: .zero,
                configuration: config
            )
        )

        let rgba = readRGBA8(from: output)
        let width = 640
        let height = 480
        var maxStep: Double = 0
        for y in 0..<height {
            for x in 0..<(width - 1) {
                let idx0 = (y * width + x) * 4
                let idx1 = idx0 + 4
                let dr = abs(Double(rgba[idx0]) - Double(rgba[idx1])) / 255.0
                let dg = abs(Double(rgba[idx0 + 1]) - Double(rgba[idx1 + 1])) / 255.0
                let db = abs(Double(rgba[idx0 + 2]) - Double(rgba[idx1 + 2])) / 255.0
                maxStep = max(maxStep, max(dr, max(dg, db)))
            }
        }

        XCTAssertLessThan(maxStep, 0.025, "Wide Gaussian blur must completely melt sharp checkerboard edges (maxStep=\(maxStep))")
    }

    func testGaussianTapsAreNormalizedAndFitInlineBytes() {
        for sigma in [Float(4), 6, 18, 27.84, 43.2, 88, 130] {
            let taps = FluidBackdropRenderer.gaussianTaps(sigma: sigma)
            XCTAssertEqual(taps[0].x, 0)
            XCTAssertEqual(taps[0].y + 2 * taps.dropFirst().reduce(0) { $0 + $1.y }, 1, accuracy: 1e-5)
            XCTAssertGreaterThanOrEqual(taps[taps.count - 1].x, 3 * sigma - 2)
            // `setFragmentBytes` takes at most 4 KB.
            XCTAssertLessThanOrEqual(taps.count * MemoryLayout<SIMD2<Float>>.stride, 4096)
            // The variance survives merging two texels into one sample.
            let variance = 2 * taps.reduce(Float(0)) { $0 + $1.x * $1.x * $1.y }
            XCTAssertEqual(variance.squareRoot() / sigma, 1, accuracy: 0.03, "sigma \(sigma)")
        }
    }

    /// Hard edges, fine patterns and signed extended-range colors, blurred by
    /// the drawn passes and by MPS, compared as the mesh pass reads them.
    func testDrawnGaussianBlurMatchesMPS() throws {
        guard let device = MTLCreateSystemDefaultDevice(), MPSSupportsMTLDevice(device) else {
            throw XCTSkip("MPS device unavailable on this host")
        }
        let renderer = try FluidBackdropRenderer(device: device)
        let queue = try XCTUnwrap(device.makeCommandQueue())
        for (width, height) in [(256, 160), (64, 256), (161, 64)] {
            func makeTexture() throws -> MTLTexture {
                let desc = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
                desc.usage = [.renderTarget, .shaderRead, .shaderWrite]
                desc.storageMode = .shared
                return try XCTUnwrap(device.makeTexture(descriptor: desc))
            }
            var pixels: [SIMD4<Float16>] = []
            for y in 0..<height {
                for x in 0..<width {
                    let u = Float(x) / Float(width), v = Float(y) / Float(height)
                    var color = SIMD4<Float16>(0.1, 0.1, 0.15, 1)
                    if simd_length(SIMD2(u - 0.3, v - 0.4)) < 0.22 { color = SIMD4(1.6, -0.4, 0.2, 1) }
                    if u > 0.6 { color = (x / 3 + y / 3) % 2 == 0 ? SIMD4(0, 0.2, 1.4, 1) : SIMD4(1, 1, 0.1, 1) }
                    if v > 0.8 { color = y % 2 == 0 ? SIMD4(1, 1, 1, 1) : SIMD4(0, 0, 0, 1) }
                    pixels.append(color)
                }
            }
            func read(_ texture: MTLTexture) -> [SIMD3<Float>] {
                var raw = [SIMD4<Float16>](repeating: .zero, count: width * height)
                texture.getBytes(&raw, bytesPerRow: width * 8, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
                return raw.map { SIMD3(Float($0.x), Float($0.y), Float($0.z)) / max(Float($0.w), 1e-3) }
            }
            for sigma in [Float(4), 6, 18, 27.84, 43.2, 88, 130] {
                let drawn = try makeTexture(), scratch = try makeTexture(), expected = try makeTexture()
                drawn.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                              withBytes: pixels, bytesPerRow: width * 8)
                let buffer = try XCTUnwrap(queue.makeCommandBuffer())
                let reference = MPSImageGaussianBlur(device: device, sigma: sigma)
                reference.edgeMode = .zero
                reference.encode(commandBuffer: buffer, sourceTexture: drawn, destinationTexture: expected)
                XCTAssertTrue(renderer.encodeGaussianBlur(of: drawn, scratch: scratch, sigma: sigma, into: buffer))
                buffer.commit()
                buffer.waitUntilCompleted()
                XCTAssertEqual(buffer.status, .completed)
                var worst: Float = 0, sum: Float = 0
                for (a, b) in zip(read(drawn), read(expected)) {
                    let difference = simd_reduce_max(simd_abs(a - b)) * 255
                    worst = max(worst, difference)
                    sum += difference
                }
                let mean = sum / Float(width * height)
                print("GaussianBlur: \(width)x\(height) sigma \(sigma), worst \(worst), mean \(mean) of 255")
                // MPS itself is up to 1.2 steps away from an exact Gaussian here.
                XCTAssertLessThan(worst, 2.5, "\(width)x\(height) sigma \(sigma)")
                XCTAssertLessThan(mean, 0.6, "\(width)x\(height) sigma \(sigma)")
            }
        }
    }

    func testPastelBlushCoverStaysLuminousRoseInsteadOfMuddyGrey() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let renderer = try FluidBackdropRenderer(device: device)
        let blush = try XCTUnwrap(makeSolidImage(r: 244, g: 198, b: 210, size: 128))
        renderer.updateArtwork(blush, animated: false)

        let output = try XCTUnwrap(
            renderer.renderOffscreen(
                size: CGSize(width: 256, height: 256),
                time: 1.5,
                crossfadeProgress: 1.0,
                audioEnergy: .zero,
                configuration: .standard
            )
        )

        let mean = meanRGB(of: readRGBA8(from: output))
        let luma = 0.2126 * mean.r + 0.7152 * mean.g + 0.0722 * mean.b
        XCTAssertGreaterThan(luma, 0.44, "Pastel blush cover must remain luminous rather than dark olive mud (luma=\(luma))")
        XCTAssertGreaterThan(mean.r, mean.g + 0.14, "Pastel blush cover must retain vivid warm rose hue (\(mean))")
    }

    func testHyperSaturatedRedAndBlueTamedWithoutGarishNeonClipping() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let renderer = try FluidBackdropRenderer(device: device)

        let pureRed = try XCTUnwrap(makeSolidImage(r: 255, g: 0, b: 0, size: 64))
        renderer.updateArtwork(pureRed, animated: false)
        let redTex = try XCTUnwrap(
            renderer.renderOffscreen(size: CGSize(width: 128, height: 128), time: 1.0, configuration: .standard)
        )
        let redMean = meanRGB(of: readRGBA8(from: redTex))
        XCTAssertLessThan(redMean.r, 0.76, "Fiery pure red should tame into velvety smoky terracotta without neon tomato clipping")
        XCTAssertGreaterThan(redMean.r, 0.42)
        XCTAssertGreaterThan(redMean.g, 0.025)

        let pureBlue = try XCTUnwrap(makeSolidImage(r: 0, g: 0, b: 255, size: 64))
        renderer.updateArtwork(pureBlue, animated: false)
        let blueTex = try XCTUnwrap(
            renderer.renderOffscreen(size: CGSize(width: 128, height: 128), time: 1.0, configuration: .standard)
        )
        let blueMean = meanRGB(of: readRGBA8(from: blueTex))
        XCTAssertLessThan(blueMean.b, 0.86, "Extreme neon blue peak should roll off cleanly without clipping #0000FF")
        XCTAssertGreaterThan(blueMean.b, 0.62)

        // Signed extended-gamut preservation: dark saturated violet must stay electric jewel purple (zero grey washout!)
        let darkViolet = try XCTUnwrap(makeSolidImage(r: 76, g: 5, b: 140, size: 64))
        renderer.updateArtwork(darkViolet, animated: false)
        let violetTex = try XCTUnwrap(
            renderer.renderOffscreen(size: CGSize(width: 128, height: 128), time: 1.0, configuration: .standard)
        )
        let violetMean = meanRGB(of: readRGBA8(from: violetTex))
        XCTAssertGreaterThan(violetMean.b, violetMean.g * 2.5, "Dark violet blue channel must dwarf green without grey wash (\(violetMean))")
        XCTAssertGreaterThan(violetMean.r, violetMean.g * 1.8, "Dark violet red channel must stay richly jewel-toned (\(violetMean))")

        let darkCover = try XCTUnwrap(makeSolidImage(r: 12, g: 14, b: 22, size: 64))
        renderer.updateArtwork(darkCover, animated: false)
        let darkTex = try XCTUnwrap(
            renderer.renderOffscreen(size: CGSize(width: 128, height: 128), time: 1.0, configuration: .standard)
        )
        let darkMean = meanRGB(of: readRGBA8(from: darkTex))
        let darkLuma = 0.2126 * darkMean.r + 0.7152 * darkMean.g + 0.0722 * darkMean.b
        XCTAssertGreaterThan(darkLuma, 0.075, "Mist lift should keep dark covers velvety rather than crushed black")
        XCTAssertLessThan(darkLuma, 0.25)
    }

    func testPureWhiteArtworkRemainsAirySilverPearlAndLegible() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let renderer = try FluidBackdropRenderer(device: device)
        let whiteCover = try XCTUnwrap(makeSolidImage(r: 255, g: 255, b: 255, size: 64))
        renderer.updateArtwork(whiteCover, animated: false)

        let output = try XCTUnwrap(
            renderer.renderOffscreen(
                size: CGSize(width: 128, height: 128),
                time: 2.0,
                crossfadeProgress: 1.0,
                audioEnergy: BackdropAudioEnergy(bass: 0.9, lowMid: 0.8, midHigh: 0.7, presence: 0.6),
                configuration: .standard
            )
        )

        let rgba = readRGBA8(from: output)
        var maxLuma: Double = 0
        var minLuma: Double = 1
        for i in stride(from: 0, to: rgba.count, by: 4) {
            let r = Double(rgba[i]) / 255.0
            let g = Double(rgba[i + 1]) / 255.0
            let b = Double(rgba[i + 2]) / 255.0
            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            maxLuma = max(maxLuma, luma)
            minLuma = min(minLuma, luma)
        }

        XCTAssertLessThanOrEqual(maxLuma, 0.75, "Pure-white cover exceeded soft-knee ceiling: \(maxLuma)")
        XCTAssertGreaterThan(minLuma, 0.55, "Pure-white cover should remain airy silver-pearl rather than muddy grey: \(minLuma)")
    }

    func testNilArtworkRendersDeepSlateFallbackCleanly() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let renderer = try FluidBackdropRenderer(device: device)
        renderer.updateArtwork(nil, animated: false)

        let output = try XCTUnwrap(
            renderer.renderOffscreen(
                size: CGSize(width: 160, height: 120),
                time: 1.2,
                crossfadeProgress: 1.0,
                audioEnergy: .zero,
                configuration: .standard
            )
        )

        let mean = meanRGB(of: readRGBA8(from: output))
        let meanLuma = 0.2126 * mean.r + 0.7152 * mean.g + 0.0722 * mean.b
        XCTAssertGreaterThan(meanLuma, 0.065, "Nil artwork fallback should render subtle deep-slate glow")
        XCTAssertLessThan(meanLuma, 0.28, "Nil artwork fallback should remain calm and deep-slate")
    }

    func testMidCrossfadeBlendsRedAndBlueArtworks() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let renderer = try FluidBackdropRenderer(device: device)
        let red = try XCTUnwrap(makeSolidImage(r: 235, g: 45, b: 55, size: 64))
        let blue = try XCTUnwrap(makeSolidImage(r: 45, g: 70, b: 235, size: 64))

        renderer.updateArtwork(red, animated: false)
        renderer.updateArtwork(blue, animated: true)

        let redFrame = try XCTUnwrap(
            renderer.renderOffscreen(size: CGSize(width: 128, height: 128), time: 1.0, crossfadeProgress: 0.0, configuration: .standard)
        )
        let midFrame = try XCTUnwrap(
            renderer.renderOffscreen(size: CGSize(width: 128, height: 128), time: 1.0, crossfadeProgress: 0.5, configuration: .standard)
        )
        let blueFrame = try XCTUnwrap(
            renderer.renderOffscreen(size: CGSize(width: 128, height: 128), time: 1.0, crossfadeProgress: 1.0, configuration: .standard)
        )

        let meanRed = meanRGB(of: readRGBA8(from: redFrame))
        let meanMid = meanRGB(of: readRGBA8(from: midFrame))
        let meanBlue = meanRGB(of: readRGBA8(from: blueFrame))

        XCTAssertGreaterThan(meanRed.r, meanRed.b + 0.25)
        XCTAssertGreaterThan(meanBlue.b, meanBlue.r + 0.25)

        // Mid-crossfade blends red + blue into a balanced magenta/violet with both R and B strongly present
        XCTAssertGreaterThan(meanMid.r, 0.35)
        XCTAssertGreaterThan(meanMid.b, 0.35)
        XCTAssertGreaterThan(meanMid.r, meanBlue.r + 0.15)
        XCTAssertGreaterThan(meanMid.b, meanRed.b + 0.15)
    }

    func testAudioEnergyProducesMeasurableVisualResponse() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let renderer = try FluidBackdropRenderer(device: device)
        let artwork = try XCTUnwrap(makeFourQuadrantImage(size: 256))
        renderer.updateArtwork(artwork, animated: false)

        var config = BackdropConfiguration.standard
        config.ditherStrength = 0

        let quietTex = try XCTUnwrap(
            renderer.renderOffscreen(
                size: CGSize(width: 256, height: 256),
                time: 4.2,
                crossfadeProgress: 1.0,
                audioEnergy: .zero,
                configuration: config
            )
        )
        let bassHitTex = try XCTUnwrap(
            renderer.renderOffscreen(
                size: CGSize(width: 256, height: 256),
                time: 4.2,
                crossfadeProgress: 1.0,
                audioEnergy: BackdropAudioEnergy(bass: 1.0, lowMid: 0.85, midHigh: 0.75, presence: 0.65),
                configuration: config
            )
        )

        let quietBytes = readRGBA8(from: quietTex)
        let loudBytes = readRGBA8(from: bassHitTex)
        XCTAssertEqual(quietBytes.count, loudBytes.count)

        var absDiffSum: Double = 0
        var pixelChannels = 0
        for i in stride(from: 0, to: quietBytes.count, by: 4) {
            absDiffSum += abs(Double(quietBytes[i]) - Double(loudBytes[i])) / 255.0
            absDiffSum += abs(Double(quietBytes[i + 1]) - Double(loudBytes[i + 1])) / 255.0
            absDiffSum += abs(Double(quietBytes[i + 2]) - Double(loudBytes[i + 2])) / 255.0
            pixelChannels += 3
        }
        let meanAbsDelta = absDiffSum / Double(pixelChannels)
        XCTAssertGreaterThan(meanAbsDelta, 0.015, "High audio energy should visibly modulate the fluid backdrop (delta=\(meanAbsDelta))")
    }

    func testBrightnessAndBlurScaleNoticeablyAffectOutput() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let renderer = try FluidBackdropRenderer(device: device)
        let checker = try XCTUnwrap(makeCheckerboardImage(size: 256, cellSize: 32))
        renderer.updateArtwork(checker, animated: false)

        // 1. Verify brightness scales output luminance smoothly
        var dimConfig = BackdropConfiguration.standard
        dimConfig.brightness = 0.5
        dimConfig.ditherStrength = 0
        var brightConfig = BackdropConfiguration.standard
        brightConfig.brightness = 1.2
        brightConfig.ditherStrength = 0

        let dimTex = try XCTUnwrap(renderer.renderOffscreen(size: CGSize(width: 128, height: 128), time: 1.0, configuration: dimConfig))
        let brightTex = try XCTUnwrap(renderer.renderOffscreen(size: CGSize(width: 128, height: 128), time: 1.0, configuration: brightConfig))
        let dimMean = meanRGB(of: readRGBA8(from: dimTex))
        let brightMean = meanRGB(of: readRGBA8(from: brightTex))
        let dimLuma = 0.2126 * dimMean.r + 0.7152 * dimMean.g + 0.0722 * dimMean.b
        let brightLuma = 0.2126 * brightMean.r + 0.7152 * brightMean.g + 0.0722 * brightMean.b
        XCTAssertGreaterThan(brightLuma, dimLuma * 1.8, "Higher brightness should clearly elevate output luminance")

        // 2. Verify blurScale modulates softness (0.5 retains markedly higher spatial variance than 1.5)
        var sharpBlurConfig = BackdropConfiguration.standard
        sharpBlurConfig.blurScale = 0.5
        sharpBlurConfig.foldIntensity = 0
        sharpBlurConfig.ditherStrength = 0
        var wideBlurConfig = BackdropConfiguration.standard
        wideBlurConfig.blurScale = 1.5
        wideBlurConfig.foldIntensity = 0
        wideBlurConfig.ditherStrength = 0

        let sharpBlurTex = try XCTUnwrap(renderer.renderOffscreen(size: CGSize(width: 512, height: 384), time: 0.0, configuration: sharpBlurConfig))
        let wideBlurTex = try XCTUnwrap(renderer.renderOffscreen(size: CGSize(width: 512, height: 384), time: 0.0, configuration: wideBlurConfig))

        func channelVariance(_ rgba: [UInt8]) -> Double {
            let mean = meanRGB(of: rgba)
            var sumSq = 0.0
            let n = Double(rgba.count / 4)
            for i in stride(from: 0, to: rgba.count, by: 4) {
                let dr = Double(rgba[i]) / 255.0 - mean.r
                let dg = Double(rgba[i + 1]) / 255.0 - mean.g
                let db = Double(rgba[i + 2]) / 255.0 - mean.b
                sumSq += dr * dr + dg * dg + db * db
            }
            return sumSq / n
        }

        let sharpVar = channelVariance(readRGBA8(from: sharpBlurTex))
        let wideVar = channelVariance(readRGBA8(from: wideBlurTex))
        XCTAssertGreaterThan(sharpVar, wideVar * 1.5, "Smaller blurScale (0.5) should preserve noticeably more contrast than wide blurScale (1.5)")
    }

    func testPauseRelaxExpandsAndSoftensOutput() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let renderer = try FluidBackdropRenderer(device: device)
        let artwork = try XCTUnwrap(makeFourQuadrantImage(size: 256))
        renderer.updateArtwork(artwork, animated: false)

        var config = BackdropConfiguration.standard
        config.ditherStrength = 0

        let playingTex = try XCTUnwrap(
            renderer.renderOffscreen(
                size: CGSize(width: 256, height: 256),
                time: 2.0,
                morphProgress: 0.9,
                pauseRelax: 0.0,
                configuration: config
            )
        )
        let pausedTex = try XCTUnwrap(
            renderer.renderOffscreen(
                size: CGSize(width: 256, height: 256),
                time: 2.0,
                morphProgress: 0.9,
                pauseRelax: 1.0,
                configuration: config
            )
        )

        let playingBytes = readRGBA8(from: playingTex)
        let pausedBytes = readRGBA8(from: pausedTex)

        func channelVariance(_ rgba: [UInt8]) -> Double {
            let mean = meanRGB(of: rgba)
            var sumSq = 0.0
            let n = Double(rgba.count / 4)
            for i in stride(from: 0, to: rgba.count, by: 4) {
                let dr = Double(rgba[i]) / 255.0 - mean.r
                let dg = Double(rgba[i + 1]) / 255.0 - mean.g
                let db = Double(rgba[i + 2]) / 255.0 - mean.b
                sumSq += dr * dr + dg * dg + db * db
            }
            return sumSq / n
        }

        let playingVar = channelVariance(playingBytes)
        let pausedVar = channelVariance(pausedBytes)
        XCTAssertLessThan(pausedVar, playingVar * 0.85, "Pause relax should unfold and widen blur softly")

        var absDiffSum: Double = 0
        var pixelChannels = 0
        for i in stride(from: 0, to: playingBytes.count, by: 4) {
            absDiffSum += abs(Double(playingBytes[i]) - Double(pausedBytes[i])) / 255.0
            absDiffSum += abs(Double(playingBytes[i + 1]) - Double(pausedBytes[i + 1])) / 255.0
            absDiffSum += abs(Double(playingBytes[i + 2]) - Double(pausedBytes[i + 2])) / 255.0
            pixelChannels += 3
        }
        let meanAbsDelta = absDiffSum / Double(pixelChannels)
        XCTAssertGreaterThan(meanAbsDelta, 0.015, "Pause relax should visibly unfold/expand the backdrop (delta=\(meanAbsDelta))")
    }

    @MainActor
    func testFluidBackdropViewRenderSnapshot() throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let view = FluidBackdropView(frame: CGRect(x: 0, y: 0, width: 128, height: 96))
        view.setArtwork(makeFourQuadrantImage(size: 128), animated: false)

        let snapshot = try XCTUnwrap(view.renderSnapshot(size: CGSize(width: 128, height: 96)))
        XCTAssertEqual(snapshot.width, 128)
        XCTAssertEqual(snapshot.height, 96)
    }

    func testDitherQuantizationStepMatchesTargetFormat() {
        XCTAssertEqual(FluidBackdropBlueNoise.bytes.count, FluidBackdropBlueNoise.dimension * FluidBackdropBlueNoise.dimension)
        var histogram = [Int](repeating: 0, count: 256)
        for b in FluidBackdropBlueNoise.bytes { histogram[Int(b)] += 1 }
        XCTAssertEqual(histogram.min(), 16, "Blue-noise LUT must have a strictly uniform 8-bit histogram")
        XCTAssertEqual(histogram.max(), 16, "Blue-noise LUT must have a strictly uniform 8-bit histogram")

        XCTAssertEqual(FluidBackdropRenderer.ditherQuantizationStep(for: .bgra8Unorm), 1.0 / 255.0, accuracy: 1e-7)
        XCTAssertEqual(FluidBackdropRenderer.ditherQuantizationStep(for: .rgba8Unorm), 1.0 / 255.0, accuracy: 1e-7)
        XCTAssertEqual(FluidBackdropRenderer.ditherQuantizationStep(for: .rgb10a2Unorm), 1.0 / 1023.0, accuracy: 1e-7)
        XCTAssertEqual(FluidBackdropRenderer.ditherQuantizationStep(for: .bgr10a2Unorm), 1.0 / 1023.0, accuracy: 1e-7)
        XCTAssertEqual(FluidBackdropRenderer.ditherQuantizationStep(for: .rgba16Unorm), 1.0 / 65535.0, accuracy: 1e-8)
        XCTAssertEqual(FluidBackdropRenderer.ditherQuantizationStep(for: .rgba16Float), 0.0, accuracy: 1e-8)
        XCTAssertEqual(FluidBackdropRenderer.ditherQuantizationStep(for: .rgba32Float), 0.0, accuracy: 1e-8)
    }

    func testDarkLowContrastCoverAvoidsBandingInStageAnd8BitPaths() throws {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal device unavailable on this host")
        }

        let cover = try XCTUnwrap(makeDarkMonochromeCover(size: 256))
        let width = 640
        let height = 360
        let size = CGSize(width: width, height: height)

        // 1. BackdropRenderPass -> rgba16Float (MelismaStage path) must preserve 10-bit tonal continuity
        let pass = try BackdropRenderPass(device: device)
        pass.frameStride = 1
        pass.artwork = cover
        let stageDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
            width: width,
            height: height,
            mipmapped: false
        )
        stageDesc.usage = [.renderTarget, .shaderRead]
        stageDesc.storageMode = .shared
        let stageTarget = try XCTUnwrap(device.makeTexture(descriptor: stageDesc))
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let cb = try XCTUnwrap(queue.makeCommandBuffer())
        XCTAssertTrue(pass.encode(into: stageTarget, commandBuffer: cb, hostTime: 1.0))
        cb.commit()
        cb.waitUntilCompleted()
        XCTAssertEqual(cb.status, .completed)

        var fp16Pixels = [UInt16](repeating: 0, count: width * height * 4)
        stageTarget.getBytes(&fp16Pixels, bytesPerRow: width * 8, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)

        var uniqueFP16 = Set<UInt16>()
        var stageLuma = [Float](repeating: 0, count: width * height)
        for i in 0..<(width * height) {
            let bits = fp16Pixels[i * 4]
            uniqueFP16.insert(bits)
            let lr = max(0, Float(Float16(bitPattern: bits)))
            stageLuma[i] = lr <= 0.0031308 ? lr * 12.92 : 1.055 * pow(lr, 1.0 / 2.4) - 0.055
        }
        var lapSqSum = 0.0
        var lapCount = 0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let c = Double(stageLuma[y * width + x])
                let lap = 4.0 * c
                    - Double(stageLuma[y * width + x - 1])
                    - Double(stageLuma[y * width + x + 1])
                    - Double(stageLuma[(y - 1) * width + x])
                    - Double(stageLuma[(y + 1) * width + x])
                lapSqSum += lap * lap
                lapCount += 1
            }
        }
        let stageLapRMS = sqrt(lapSqSum / Double(lapCount))
        XCTAssertGreaterThan(uniqueFP16.count, 200, "FP16 stage cache should preserve continuous floating-point tones (levels=\(uniqueFP16.count))")
        XCTAssertLessThan(stageLapRMS, 0.001, "FP16 stage cache must be smooth with zero dither noise (lapRMS=\(stageLapRMS))")

        // 2. FluidBackdropRenderer -> rgba8Unorm (8-bit path) must break flat bands without biasing local luminance
        let renderer = try FluidBackdropRenderer(device: device)
        renderer.updateArtwork(cover, animated: false)
        let out8 = try XCTUnwrap(renderer.renderOffscreen(size: size, time: 2.0, configuration: .standard, pixelFormat: .rgba8Unorm))
        let out32 = try XCTUnwrap(renderer.renderOffscreen(size: size, time: 2.0, configuration: .standard, pixelFormat: .rgba32Float))

        let bytes8 = readRGBA8(from: out8)
        let floats32 = readRGBA32Float(from: out32)

        var flat8Pixels = 0
        for y in 0..<height {
            var runLen = 1
            var prev = -1
            for x in 0..<width {
                let val = Int(bytes8[(y * width + x) * 4])
                if val == prev {
                    runLen += 1
                } else {
                    if runLen >= 16 { flat8Pixels += runLen }
                    runLen = 1
                    prev = val
                }
            }
            if runLen >= 16 { flat8Pixels += runLen }
        }
        let flat8Ratio = Double(flat8Pixels) / Double(width * height)
        var errSq = 0.0
        for i in 0..<(width * height) {
            let d = Double(bytes8[i * 4]) / 255.0 - Double(floats32[i * 4])
            errSq += d * d
        }
        let rmse8 = sqrt(errSq / Double(width * height))
        XCTAssertLessThan(flat8Ratio, 0.15, "±0.5 LSB blue-noise dithering must strongly suppress 8-bit contour bands (ratio=\(flat8Ratio))")
        XCTAssertLessThan(rmse8, 0.002, "±0.5 LSB blue-noise dithering must avoid coarse grain (rmse=\(rmse8))")

        var maxBlockErr: Double = 0
        for by in stride(from: 0, to: height, by: 8) {
            for bx in stride(from: 0, to: width, by: 8) {
                var sum8 = 0.0
                var sum32 = 0.0
                for dy in 0..<8 {
                    for dx in 0..<8 {
                        let idx = ((by + dy) * width + (bx + dx)) * 4
                        sum8 += Double(bytes8[idx]) / 255.0
                        sum32 += Double(floats32[idx])
                    }
                }
                maxBlockErr = max(maxBlockErr, abs(sum8 - sum32) / 64.0)
            }
        }
        XCTAssertLessThan(maxBlockErr, 0.001, "TPDF dithering must remain zero-mean against float32 reference (maxBlockErr=\(maxBlockErr))")

        // 3. 10-bit presentation path renders cleanly
        let out10 = try XCTUnwrap(renderer.renderOffscreen(size: size, time: 2.0, configuration: .standard, pixelFormat: .bgr10a2Unorm))
        XCTAssertEqual(out10.pixelFormat, .bgr10a2Unorm)
    }

    private func makeDarkMonochromeCover(size: Int) -> CGImage? {
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        for y in 0..<size {
            let fy = Float(y) / Float(size - 1)
            for x in 0..<size {
                let fx = Float(x) / Float(size - 1)
                let d1 = hypot(fx - 0.35, fy - 0.42)
                let d2 = hypot(fx - 0.72, fy - 0.65)
                let glow1 = exp(-(d1 * d1) / 0.12)
                let glow2 = exp(-(d2 * d2) / 0.18)
                let r = min(max(0.03 + 0.24 * glow1 + 0.10 * glow2, 0), 1)
                let g = min(max(0.03 + 0.22 * glow1 + 0.095 * glow2, 0), 1)
                let b = min(max(0.035 + 0.21 * glow1 + 0.09 * glow2, 0), 1)
                let offset = (y * size + x) * 4
                pixels[offset + 0] = UInt8((r * 255).rounded())
                pixels[offset + 1] = UInt8((g * 255).rounded())
                pixels[offset + 2] = UInt8((b * 255).rounded())
                pixels[offset + 3] = 255
            }
        }
        return makeCGImage(from: pixels, width: size, height: size)
    }

    // MARK: - Test Image & Readback Helpers

    private func makeSolidImage(r: UInt8, g: UInt8, b: UInt8, size: Int) -> CGImage? {
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            pixels[i] = r
            pixels[i + 1] = g
            pixels[i + 2] = b
            pixels[i + 3] = 255
        }
        return makeCGImage(from: pixels, width: size, height: size)
    }

    private func makeFourQuadrantImage(size: Int) -> CGImage? {
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let half = size / 2
        for y in 0..<size {
            for x in 0..<size {
                let offset = (y * size + x) * 4
                switch (x < half, y < half) {
                case (true, true):   // Top-left: coral-red
                    pixels[offset] = 235; pixels[offset + 1] = 85; pixels[offset + 2] = 95
                case (false, true):  // Top-right: electric cyan
                    pixels[offset] = 65; pixels[offset + 1] = 205; pixels[offset + 2] = 225
                case (true, false):  // Bottom-left: warm amber-gold
                    pixels[offset] = 240; pixels[offset + 1] = 185; pixels[offset + 2] = 70
                case (false, false): // Bottom-right: violet
                    pixels[offset] = 135; pixels[offset + 1] = 85; pixels[offset + 2] = 225
                }
                pixels[offset + 3] = 255
            }
        }
        return makeCGImage(from: pixels, width: size, height: size)
    }

    private func makeCheckerboardImage(size: Int, cellSize: Int) -> CGImage? {
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let offset = (y * size + x) * 4
                let even = ((x / cellSize) + (y / cellSize)).isMultiple(of: 2)
                if even {
                    pixels[offset] = 240; pixels[offset + 1] = 70; pixels[offset + 2] = 90
                } else {
                    pixels[offset] = 50; pixels[offset + 1] = 180; pixels[offset + 2] = 235
                }
                pixels[offset + 3] = 255
            }
        }
        return makeCGImage(from: pixels, width: size, height: size)
    }

    private func makeCGImage(from pixels: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    private func readRGBA8(from texture: MTLTexture) -> [UInt8] {
        let width = texture.width
        let height = texture.height
        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
        texture.getBytes(
            &bytes,
            bytesPerRow: bytesPerRow,
            from: MTLRegionMake2D(0, 0, width, height),
            mipmapLevel: 0
        )
        return bytes
    }

    private func readRGBA32Float(from texture: MTLTexture) -> [Float] {
        let width = texture.width
        let height = texture.height
        let bytesPerRow = width * 4 * MemoryLayout<Float>.stride
        var floats = [Float](repeating: 0, count: width * height * 4)
        floats.withUnsafeMutableBytes { raw in
            guard let ptr = raw.baseAddress else { return }
            texture.getBytes(
                ptr,
                bytesPerRow: bytesPerRow,
                from: MTLRegionMake2D(0, 0, width, height),
                mipmapLevel: 0
            )
        }
        return floats
    }

    private func meanRGB(of rgba: [UInt8]) -> (r: Double, g: Double, b: Double) {
        let pixelCount = Double(rgba.count / 4)
        var r = 0.0, g = 0.0, b = 0.0
        for i in stride(from: 0, to: rgba.count, by: 4) {
            r += Double(rgba[i]) / 255.0
            g += Double(rgba[i + 1]) / 255.0
            b += Double(rgba[i + 2]) / 255.0
        }
        return (r / pixelCount, g / pixelCount, b / pixelCount)
    }

    // MARK: - Reduce Motion

    func testStaticBackdropDoesNotWakeForPushedAudioOrTransportChanges() {
        let config = BackdropConfiguration.standard
        var state = FluidBackdropState(isPlaying: true)
        XCTAssertFalse(state.step(deltaTime: 0.016, configuration: config, reduceMotion: true))
        let originalMesh = state.activeMeshVariant
        for i in 1...120 {
            state.setTargetAudio(.init(level: Float(i) / 120), reduceMotion: true)
            state.setPlaying(!i.isMultiple(of: 2), reduceMotion: true)
            XCTAssertFalse(state.shouldKeepRendering(configuration: config, reduceMotion: true))
        }
        XCTAssertEqual(state.activeMeshVariant, originalMesh)
        XCTAssertEqual(state.targetAudio.bass, 1)
        state.setPlaying(true)
        XCTAssertTrue(state.step(deltaTime: 0.05, configuration: config))
        XCTAssertGreaterThan(state.shapedAudio.peak, 0)
    }

    func testReduceMotionFreezesFlowAndAudioWhilePreservingCrossfade() {
        var config = BackdropConfiguration.standard
        config.pauseWhenIdle = false
        var state = FluidBackdropState(isPlaying: true)
        state.setTargetAudio(BackdropAudioEnergy(level: 0.9))

        // Normal playback advances time and audio.
        let runningNormal = state.step(deltaTime: 0.05, configuration: config, reduceMotion: false)
        XCTAssertTrue(runningNormal)
        XCTAssertGreaterThan(state.simulationTime, 0)
        XCTAssertGreaterThan(state.shapedAudio.peak, 0)

        let frozenTime = state.simulationTime
        // Under Reduce Motion, flow freezes, audio zeroes out, and loop settles immediately once not crossfading.
        let keepRunning = state.step(deltaTime: 0.05, configuration: config, reduceMotion: true)
        XCTAssertFalse(keepRunning)
        XCTAssertEqual(state.simulationTime, frozenTime, accuracy: 0.0001)
        XCTAssertEqual(state.motionVelocity, 0, accuracy: 0.0001)
        XCTAssertEqual(state.pauseRelax, 1.0, accuracy: 0.0001)
        XCTAssertEqual(state.shapedAudio, .zero)

        // Artwork crossfade still animates smoothly under Reduce Motion, then settles again.
        state.beginArtworkTransition(animated: true, duration: 0.2)
        XCTAssertTrue(state.shouldKeepRendering(configuration: config, reduceMotion: true))
        let midFade = state.step(deltaTime: 0.1, configuration: config, reduceMotion: true)
        XCTAssertTrue(midFade)
        XCTAssertEqual(state.simulationTime, frozenTime, accuracy: 0.0001)
        XCTAssertGreaterThan(state.easedCrossfade, 0)
        XCTAssertLessThan(state.easedCrossfade, 1)

        let endFade = state.step(deltaTime: 0.1, configuration: config, reduceMotion: true)
        XCTAssertFalse(endFade)
        XCTAssertEqual(state.easedCrossfade, 1, accuracy: 0.0001)
    }

    @MainActor
    func testBackdropReduceMotionBehaviorModes() {
        let view = FluidBackdropView(frame: CGRect(x: 0, y: 0, width: 120, height: 120))
        defer { view.releaseRenderingResources() }

        view.configuration.reduceMotionBehavior = .system
        view.reduceMotionOverride = false
        XCTAssertFalse(view.effectiveReduceMotion)
        view.reduceMotionOverride = true
        XCTAssertTrue(view.effectiveReduceMotion)

        view.configuration.reduceMotionBehavior = .forceReduced
        view.reduceMotionOverride = false
        XCTAssertTrue(view.effectiveReduceMotion)

        view.configuration.reduceMotionBehavior = .ignore
        view.reduceMotionOverride = true
        XCTAssertFalse(view.effectiveReduceMotion)
    }

    func testBackdropRenderPassHonorsReduceMotionAndBehavior() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            throw XCTSkip("Metal device unavailable")
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
            width: 64,
            height: 64,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let target = device.makeTexture(descriptor: descriptor) else {
            XCTFail("Failed to create render target")
            return
        }

        let pass = try BackdropRenderPass(device: device)
        pass.isPlaying = true
        pass.isReduceMotionEnabled = true

        // `.system` with Reduce Motion active settles after encoding the static wash frame.
        if let cb = queue.makeCommandBuffer() {
            XCTAssertTrue(pass.encode(into: target, commandBuffer: cb, hostTime: 1.0))
            cb.commit()
            cb.waitUntilCompleted()
        }
        XCTAssertFalse(pass.needsFrame)

        // `.ignore` keeps animating even while system Reduce Motion is active.
        pass.configuration = .init(
            frameStride: 1,
            backdrop: BackdropConfiguration(reduceMotionBehavior: .ignore)
        )
        if let cb = queue.makeCommandBuffer() {
            XCTAssertTrue(pass.encode(into: target, commandBuffer: cb, hostTime: 1.05))
            cb.commit()
            cb.waitUntilCompleted()
        }
        XCTAssertTrue(pass.needsFrame)
    }
}
