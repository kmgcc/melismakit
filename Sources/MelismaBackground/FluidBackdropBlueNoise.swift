import Foundation

/// Clean-room 64x64 toroidal Void-and-Cluster (Ulichney 1993) blue-noise LUT (4 KB).
/// Uniform histogram (16 samples per 8-bit bin), isotropic spectrum with near-zero low-frequency energy.
internal enum FluidBackdropBlueNoise {
    static let dimension: Int = 64

    static let bytes: [UInt8] = {
        let encoded = [
        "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"
        ].joined()
        guard let data = Data(base64Encoded: encoded), data.count == dimension * dimension else {
            return [UInt8](repeating: 128, count: dimension * dimension)
        }
        return [UInt8](data)
    }()
}
