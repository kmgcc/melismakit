import CoreGraphics
import Metal
import XCTest
import MelismaBackground
import MelismaKit
import MelismaStage

final class StageRenderingTests: XCTestCase {
    @MainActor
    func testInstrumentalStageKeepsCompositeTargetUntilDismantled() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal required") }
        let stage = MelismaStageView(frame: CGRect(x: 0, y: 0, width: 160, height: 160))
        stage.lyricsView.automaticDisplayUpdates = false
        stage.lyricsView.frame = stage.bounds
        stage.lyricsView.clear()
        stage.isPlaying = false
        stage.artwork = try cover(red: 1, blue: 0)
        XCTAssertTrue(stage.lyricsView.isComposingIntoExternalSurface)
        XCTAssertFalse(stage.lyricsView.isDisplayUpdateRunning)
        stage.releaseRenderingResources()
        XCTAssertFalse(stage.lyricsView.isComposingIntoExternalSurface)
        XCTAssertFalse(stage.lyricsView.isDisplayUpdateRunning)
    }

    func testPausedCoverWakesAndRendersFinalCrossfadeFrameRegardlessOfStride() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Metal required") }
        let pass = try BackdropRenderPass(device: device)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: melismaLyricsPixelFormat, width: 128, height: 128, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = .renderTarget
        let target = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let queue = try XCTUnwrap(device.makeCommandQueue())
        func draw(_ host: Double) throws -> Float {
            let buffer = try XCTUnwrap(queue.makeCommandBuffer())
            XCTAssertTrue(pass.encode(into: target, commandBuffer: buffer, hostTime: host))
            buffer.commit()
            buffer.waitUntilCompleted()
            XCTAssertEqual(buffer.status, .completed)
            var pixel = SIMD4<UInt16>.zero
            target.getBytes(&pixel, bytesPerRow: 8, from: MTLRegionMake2D(64, 64, 1, 1), mipmapLevel: 0)
            return Float(Float16(bitPattern: pixel.x)) - Float(Float16(bitPattern: pixel.z))
        }
        pass.frameStride = 100
        XCTAssertTrue(pass.needsFrame)
        _ = try draw(0)
        XCTAssertFalse(pass.needsFrame)
        pass.artwork = try cover(red: 1, blue: 0)
        XCTAssertTrue(pass.needsFrame)
        let red = try draw(0.01)
        XCTAssertFalse(pass.needsFrame)
        pass.artwork = try cover(red: 0, blue: 1)
        XCTAssertTrue(pass.needsFrame)
        _ = try draw(0.01)
        XCTAssertTrue(pass.needsFrame)
        for i in 1...10 { _ = try draw(0.01 + Double(i) / 10) }
        XCTAssertFalse(pass.needsFrame)
        XCTAssertLessThan(try draw(1.1), red - 0.05)
        pass.configuration.backdrop.pauseWhenIdle = false
        XCTAssertTrue(pass.needsFrame)
        _ = try draw(1.2)
        XCTAssertTrue(pass.needsFrame)
    }

    private func cover(red: CGFloat, blue: CGFloat) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: red, green: 0, blue: blue, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        return try XCTUnwrap(context.makeImage())
    }
}
