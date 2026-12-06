#if os(iOS)
import CoreGraphics
import XCTest
@testable import MelismaKit

/// The iOS bake path blurs with vImage while macOS uses `CIGaussianBlur`,
/// whose `inputRadius` measures as the Gaussian standard deviation. The
/// approximation must reproduce that softness: for a Gaussian, the 10–90 %
/// rise of a blurred step edge spans 2.5631 σ.
final class BlurApproximationTests: XCTestCase {
    func testBoxApproximationMatchesGaussianSigma() throws {
        let width = 400, height = 8
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 200, y: 0, width: 200, height: height))
        let edge = try XCTUnwrap(context.makeImage())
        for sigma in [2.0, 3.4, 6.75, 12.0] {
            let blurred = try XCTUnwrap(GroupLayers.gaussianApproximation(edge, sigma: sigma))
            XCTAssertEqual(blurred.width, width)
            let row = (0..<width).map { pixelComponents(of: blurred, x: $0, y: height / 2)?.alpha ?? 0 }
            func crossing(_ level: Double) -> Double {
                for x in 1..<width where row[x] >= level && row[x - 1] < level {
                    return Double(x - 1) + (level - row[x - 1]) / (row[x] - row[x - 1])
                }
                return .nan
            }
            let measured = (crossing(0.9) - crossing(0.1)) / 2.5631
            XCTAssertEqual(measured, sigma, accuracy: max(0.25, sigma * 0.06), "sigma \(sigma)")
        }
    }
}

#endif
