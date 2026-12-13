import XCTest
@testable import MelismaKit

final class PlaybackTimelineRegressionTests: XCTestCase {
    func testLargePauseAndResumeJumpsBeatJitterSuppression() {
        var clock = LyricsClock()
        clock.synchronize(time: 10, playing: true, host: 1)
        clock.synchronize(time: 60, playing: false, host: 1.1)
        XCTAssertEqual(clock.time(at: 2), 60)
        clock.synchronize(time: 20, playing: true, host: 2)
        clock.synchronize(time: 3, playing: false, host: 2.1)
        XCTAssertEqual(clock.time(at: 10), 3)
        clock.synchronize(time: 3.1, playing: true, host: 10)
        XCTAssertEqual(clock.time(at: 10), 3)
        clock.synchronize(time: 3.1, playing: false, host: 10, force: true)
        XCTAssertEqual(clock.time(at: 10), 3.1)
    }

    func testInvalidSamplesDoNotPoisonPrediction() {
        var clock = LyricsClock()
        clock.synchronize(time: 8, playing: true, host: 0)
        clock.synchronize(time: .nan, playing: false, host: 2)
        clock.synchronize(time: 11, playing: false, host: .infinity)
        XCTAssertEqual(clock.time(at: .infinity), 8)
        XCTAssertEqual(clock.time(at: 2), 10)
        XCTAssertTrue(clock.isPlaying)
    }

    func testConservativeSeekRespectsSingleLayerHighlight() {
        var timeline = LyricsTimeline(
            bounds: [.init(1, 4), .init(2, 7), .init(8, 10)],
            advanceStrategy: .conservative,
            preserveParallelHighlight: false
        )
        _ = timeline.update(2)
        let normal = timeline.update(5)
        XCTAssertEqual(normal.highlighted, [1])
        XCTAssertEqual(timeline.update(5, seek: true), normal)
        XCTAssertTrue(timeline.update(7.5, seek: true).highlighted.isEmpty)
        XCTAssertEqual(timeline.update(5), normal)
    }
}
