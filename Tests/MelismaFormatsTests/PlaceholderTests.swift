import XCTest
import MelismaFormats

final class MelismaFormatsPlaceholderTests: XCTestCase {
    func testExportsModelTypes() {
        let doc = LyricsDocument(groups: [])
        XCTAssertTrue(doc.isEmpty)
    }
}
