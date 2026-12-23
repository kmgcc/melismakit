import Foundation
import simd

// MARK: - Metal ABI Structs (Strictly SIMD4<Float>, 16-byte aligned)

internal struct SilkMeshVertex {
    var foldAAndUV: SIMD4<Float>  // xy = tight uniform overscan NDC A [-1.04, 1.04], zw = texCoord UV [0, 1]
    var foldBAndPad: SIMD4<Float> // xy = sculpted calligraphic pinch-wave NDC B, zw = (0, 1)
}

internal struct ArtworkBlendUniforms {
    var params: SIMD4<Float>      // x = crossfadeProgress [0..1], yzw = unused
}

internal struct OrbitPassUniforms {
    var timingAndAspect: SIMD4<Float> // x = time, y = aspect, z = pulseScale, w = dimAmount
    var grading: SIMD4<Float>         // x = saturation, y = bassContrast, z = audioReactivity, w = 0
    var audioEnergy: SIMD4<Float>     // x = bass, y = lowMid, z = midHigh, w = presence
}

internal struct GaussianBlurUniforms {
    var params: SIMD4<Float>      // xy = one texel along the blurred axis in uv, z = tap count, w = unused
}

internal struct SilkMeshUniforms {
    var params: SIMD4<Float>      // x = morphProgress [0..1], y = foldIntensity [0..1], z = mistLift, w = ditherStrength
    var tone: SIMD4<Float>        // x = brightness [0.1..2.0], y = pauseRelax [0..1], z = ditherQuantStep (1 LSB), w = unused
}

// MARK: - Clean-Room Direct 64x64 C∞ Full-Canvas Calligraphic Silk-Wave Generator (6 Variants)

internal enum SilkFoldMeshGenerator {
    static let gridDivisions: Int = 64
    static let variantCount: Int = 6

    // Tight overscan for state A so ~96% of blurredTex's contrasting color clouds stay onscreen
    static let overscanMinA: Float = -0.02
    static let overscanMaxA: Float =  1.02

    // Generous overscan perimeter for state B so bold full-canvas swirls never pull inside [-1.039, 1.039] NDC
    static let overscanMinB: Float = -0.14
    static let overscanMaxB: Float =  1.14

    struct MeshData {
        let vertices: [SilkMeshVertex]
        let indices: [UInt16]
    }

    /// Generates a strictly monotonic (non-self-intersecting) `64×64` bold full-canvas silk-wave mesh
    /// (`4,225` vertices, `24,576` indices) by directly composing `Φ_swirl ∘ Φ_pinch` at every vertex.
    ///
    /// Wide arc envelopes (`focusWidth ≈ 0.72...0.95` or dual-crest sweeps) span 70%–95% of the viewport,
    /// while peak compression (`strength ≈ 0.90...0.91`) and strong area-preserving liquid swirls (`det ≡ 1`)
    /// carve dramatic, lyrical full-screen arcs across 6 distinct orientations.
    static func buildMesh(variant rawVariant: Int = 0) -> MeshData {
        let variant = ((rawVariant % variantCount) + variantCount) % variantCount

        let cols = gridDivisions
        let rows = gridDivisions
        let strideCols = cols + 1

        var vertices: [SilkMeshVertex] = []
        vertices.reserveCapacity((cols + 1) * (rows + 1))

        for row in 0...rows {
            let vNorm = Float(row) / Float(rows) // 0...1 top to bottom
            let gy = 2.0 * vNorm - 1.0           // -1...+1
            let gy2 = gy * gy
            let envY = max(0, 1.0 - gy2)

            for col in 0...cols {
                let uNorm = Float(col) / Float(cols) // 0...1 left to right
                let gx = 2.0 * uNorm - 1.0           // -1...+1
                let gx2 = gx * gx
                let envX = max(0, 1.0 - gx2)

                let posA = SIMD2<Float>(
                    overscanMinA + uNorm * (overscanMaxA - overscanMinA),
                    overscanMinA + vNorm * (overscanMaxA - overscanMinA)
                )

                let baseB = SIMD2<Float>(
                    overscanMinB + uNorm * (overscanMaxB - overscanMinB),
                    overscanMinB + vNorm * (overscanMaxB - overscanMinB)
                )
                let boundaryEnvelope = envX * envY
                let posB = baseB + pinchSwirlDisplacement(at: baseB, variant: variant) * boundaryEnvelope

                let ndcA = screenToNDC(posA)
                let ndcB = screenToNDC(posB)

                vertices.append(
                    SilkMeshVertex(
                        foldAAndUV: SIMD4<Float>(ndcA.x, ndcA.y, uNorm, vNorm),
                        foldBAndPad: SIMD4<Float>(ndcB.x, ndcB.y, 0, 1)
                    )
                )
            }
        }

        var indices: [UInt16] = []
        indices.reserveCapacity(cols * rows * 6)

        // Checkerboard alternating quad diagonals prevent directional triangle stepping along curved crests
        for row in 0..<rows {
            for col in 0..<cols {
                let topLeft = UInt16(row * strideCols + col)
                let topRight = topLeft + 1
                let bottomLeft = UInt16((row + 1) * strideCols + col)
                let bottomRight = bottomLeft + 1

                if (row + col).isMultiple(of: 2) {
                    indices.append(topLeft)
                    indices.append(bottomLeft)
                    indices.append(topRight)

                    indices.append(topRight)
                    indices.append(bottomLeft)
                    indices.append(bottomRight)
                } else {
                    indices.append(topLeft)
                    indices.append(bottomLeft)
                    indices.append(bottomRight)

                    indices.append(topLeft)
                    indices.append(bottomRight)
                    indices.append(topRight)
                }
            }
        }

        return MeshData(vertices: vertices, indices: indices)
    }

    private static func screenToNDC(_ screen: SIMD2<Float>) -> SIMD2<Float> {
        // Screen [0, 1] top-left -> Metal NDC [-1, 1] with +Y up
        SIMD2<Float>(screen.x * 2.0 - 1.0, 1.0 - screen.y * 2.0)
    }

    // MARK: - Area-Preserving Liquid Swirl (det ≡ 1)

    private static func applyLiquidSwirl(
        _ q: SIMD2<Float>,
        pivot: SIMD2<Float>,
        angle: Float,
        radius: Float
    ) -> SIMD2<Float> {
        let dp = q - pivot
        let r2 = dp.x * dp.x + dp.y * dp.y
        let theta = angle * exp(-r2 / (radius * radius))
        let c = cos(theta)
        let s = sin(theta)
        return pivot + SIMD2<Float>(dp.x * c - dp.y * s, dp.x * s + dp.y * c)
    }

    // MARK: - 6 Bold Full-Canvas Calligraphic Diffeomorphisms

    private static func pinchSwirlDisplacement(at p: SIMD2<Float>, variant: Int) -> SIMD2<Float> {
        switch variant {
        case 1:
            // Variant 1: Bold descending upper-left -> lower-right S-plume spanning ~85% with CCW curl
            let invSqrt2: Float = 0.70710678
            let s = (p.x - p.y) * invSqrt2
            let t = (p.x + p.y - 1.0) * invSqrt2
            let tRel = t + 0.08
            let curve: Float = -0.13 + 0.32 * cos(tRel * 1.9) - 0.13 * sin(tRel * 1.15)
            let d = s - curve
            let focus = exp(-(tRel * tRel) / (0.82 * 0.82))
            let strength: Float = 0.16 + 0.77 * focus
            let width: Float = 0.29
            let s1 = s - strength * d * exp(-(d * d) / (width * width))
            let t1 = t - 0.20 * tRel * focus * exp(-(d * d) / (0.45 * 0.45))
            let t2 = t1 - 0.16 * tanh(s1 / 0.30)
            let q1 = SIMD2<Float>(0.5 + (s1 + t2) * invSqrt2, 0.5 + (-s1 + t2) * invSqrt2)
            let swirled = applyLiquidSwirl(q1, pivot: SIMD2<Float>(0.58, 0.46), angle: -0.70, radius: 0.65)
            return swirled - p

        case 2:
            // Variant 2: Sweeping lower-bowl C-arc (mid-left -> bottom-center -> soaring upper-right)
            let xFocus: Float = 0.46
            let xRel = p.x - xFocus
            let waveY: Float = 0.32 + 0.36 * cos(xRel * 2.05) - 0.15 * (p.x - 0.50)
            let d = p.y - waveY
            let focus = exp(-(xRel * xRel) / (0.76 * 0.76))
            let strength: Float = 0.16 + 0.77 * focus
            let width: Float = 0.29
            let y1 = p.y - strength * d * exp(-(d * d) / (width * width))
            let x1 = p.x - 0.20 * xRel * focus * exp(-(d * d) / (0.45 * 0.45))
            let x2 = x1 + 0.15 * tanh((y1 - 0.50) / 0.30)
            let swirled = applyLiquidSwirl(SIMD2<Float>(x2, y1), pivot: SIMD2<Float>(0.48, 0.56), angle: 0.66, radius: 0.66)
            return swirled - p

        case 3:
            // Variant 3: Sweeping upper-dome C-arc (bottom-left -> upper-center dome -> mid-right)
            let xFocus: Float = 0.52
            let xRel = p.x - xFocus
            let waveY: Float = 0.68 - 0.36 * cos(xRel * 2.05) + 0.16 * (0.50 - p.x)
            let d = p.y - waveY
            let focus = exp(-(xRel * xRel) / (0.76 * 0.76))
            let strength: Float = 0.16 + 0.77 * focus
            let width: Float = 0.29
            let y1 = p.y - strength * d * exp(-(d * d) / (width * width))
            let x1 = p.x - 0.20 * xRel * focus * exp(-(d * d) / (0.45 * 0.45))
            let x2 = x1 - 0.15 * tanh((y1 - 0.46) / 0.30)
            let swirled = applyLiquidSwirl(SIMD2<Float>(x2, y1), pivot: SIMD2<Float>(0.50, 0.44), angle: -0.66, radius: 0.66)
            return swirled - p

        case 4:
            // Variant 4: Bold dual-crest diagonal S-wave (two offset focal lobes from bottom-left -> top-right)
            let invSqrt2: Float = 0.70710678
            let s = (p.x + p.y - 1.0) * invSqrt2
            let t = (p.x - p.y) * invSqrt2
            let sCurve: Float = 0.32 * sin(t * 2.15 + 0.25) - 0.06 * cos(t * 1.2)
            let d = s - sCurve
            let lobeA = exp(-((t + 0.44) * (t + 0.44)) / (0.48 * 0.48))
            let lobeB = exp(-((t - 0.42) * (t - 0.42)) / (0.48 * 0.48))
            let focus = min(1.0, lobeA + lobeB)
            let strength: Float = 0.18 + 0.75 * focus
            let width: Float = 0.29
            let s1 = s - strength * d * exp(-(d * d) / (width * width))
            let t1 = t - 0.16 * sin(t * 2.1) * focus * exp(-(d * d) / (0.45 * 0.45))
            let t2 = t1 + 0.15 * tanh(s1 / 0.30)
            let q1 = SIMD2<Float>(0.5 + (s1 + t2) * invSqrt2, 0.5 + (s1 - t2) * invSqrt2)
            let swirled = applyLiquidSwirl(q1, pivot: SIMD2<Float>(0.44, 0.52), angle: 0.66, radius: 0.68)
            return swirled - p

        case 5:
            // Variant 5: Bold oblique vertical-sweeping ocean current (upper-left -> mid-right -> hooking lower-left)
            let yFocus: Float = 0.48
            let yRel = p.y - yFocus
            let waveX: Float = 0.36 + 0.34 * cos(yRel * 2.15) - 0.13 * sin(yRel * 1.35)
            let d = p.x - waveX
            let focus = exp(-(yRel * yRel) / (0.82 * 0.82))
            let strength: Float = 0.16 + 0.77 * focus
            let width: Float = 0.29
            let x1 = p.x - strength * d * exp(-(d * d) / (width * width))
            let y1 = p.y - 0.20 * yRel * focus * exp(-(d * d) / (0.45 * 0.45))
            let y2 = y1 - 0.16 * tanh((x1 - 0.48) / 0.30)
            let swirled = applyLiquidSwirl(SIMD2<Float>(x1, y2), pivot: SIMD2<Float>(0.54, 0.52), angle: 0.74, radius: 0.65)
            return swirled - p

        default:
            // Variant 0 (Default): Bold rising lower-left -> upper-right crescent S-ribbon with strong CW liquid curl
            let invSqrt2: Float = 0.70710678
            let s = (p.x + p.y - 1.0) * invSqrt2
            let t = (p.x - p.y) * invSqrt2
            let tRel = t + 0.10
            let sCurve: Float = -0.15 + 0.33 * cos(tRel * 1.95) + 0.12 * sin(tRel * 1.15)
            let d = s - sCurve
            let focus = exp(-(tRel * tRel) / (0.84 * 0.84))
            let strength: Float = 0.16 + 0.77 * focus
            let width: Float = 0.29
            let s1 = s - strength * d * exp(-(d * d) / (width * width))
            let t1 = t - 0.20 * tRel * focus * exp(-(d * d) / (0.45 * 0.45))
            let t2 = t1 + 0.16 * tanh(s1 / 0.30)
            let q1 = SIMD2<Float>(0.5 + (s1 + t2) * invSqrt2, 0.5 + (s1 - t2) * invSqrt2)
            let swirled = applyLiquidSwirl(q1, pivot: SIMD2<Float>(0.38, 0.54), angle: 0.70, radius: 0.65)
            return swirled - p
        }
    }
}
