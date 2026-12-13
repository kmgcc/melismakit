import MelismaStage
import XCTest

final class StagePublicAPITests: XCTestCase {
    @MainActor
    func testPlaybackStateRoundTripsThroughStageConfiguration() {
        let stage = MelismaStageView(frame: .zero)
        stage.isPlaying = false
        XCTAssertFalse(stage.stageConfiguration.isPlaying)
        stage.stageConfiguration.isPlaying = true
        XCTAssertTrue(stage.isPlaying)
    }
}
