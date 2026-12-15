import MelismaKit
import XCTest
@testable import KitOnly

final class CueSheetConsumerTests: XCTestCase {
    func testConsumerBuildsAndReadsCueSheetOffTheMainThread() async throws {
        let document = LyricsDocument(groups: [
            LyricGroup(main: .init(range: .init(10, 12), text: "Later")),
            LyricGroup(main: .init(range: .init(2, 4), text: "First"))
        ], mediaDuration: 30)
        var configuration = LyricsConfiguration()
        configuration.behavior.timing.trackOffset = 0.5
        configuration.behavior.timing.seekOffset = -0.25
        let sheet = await prepareCueSheetInBackground(
            document: document,
            configuration: configuration,
            mediaDuration: nil
        )
        XCTAssertEqual(sheet.groups.map(\.main.text), ["First", "Later"])
        XCTAssertEqual(sheet.sourceGroups.map(\.main.text), ["First", "Later"])
        XCTAssertEqual(sheet.mediaDuration, 30)
        XCTAssertEqual(try XCTUnwrap(sheet.seekTime(forGroup: 0)), 1.75, accuracy: 1e-9)
        XCTAssertNil(sheet.seekTime(forGroup: 2))
        XCTAssertTrue(sheet.groups.allSatisfy { $0.main.range.isClosed })
    }

    func testDetachedPreparationAndSendableUseCompileUnderSwift6() async {
        let document = LyricsDocument(groups: [
            LyricGroup(main: .init(range: .init(1, 3), text: "Cue"))
        ])
        let sheet = await Task.detached {
            LyricsCueSheet(document: document)
        }.value
        let _: any Sendable = sheet
        XCTAssertEqual(sheet.groups.count, 1)
        XCTAssertEqual(sheet.seekTime(forGroup: 0), 1)
    }
}
